//! Engine-owned writer thread with group commit.
//!
//! Each submitted batch runs in its own write transaction (so batches stay
//! independent: one failing batch never affects another), committed without fsync.
//! After draining whatever is queued, the thread issues a single fsync for the whole
//! group, then completes every callback. Callbacks therefore fire only once the
//! data is durable according to the database's durability mode, or on disk when
//! the batch asked for that itself (`sync`).

use std::sync::mpsc::{Receiver, Sender, channel};
use std::sync::{Arc, Condvar, Mutex, PoisonError};
use std::thread::JoinHandle;

use data_x_engine::{Database, Durability};

use crate::{DX_ERR_PANIC, DX_OK, DxWriteCallback, FfiError, FfiResult, ops};

const MAX_GROUP: usize = 256;

struct Job {
    ops: Vec<u8>,
    /// Fsync before the callback even when the database is `Normal`.
    sync: bool,
    request_id: i64,
    callback: DxWriteCallback,
}

/// Batches submitted but not yet committed. Synchronous write transactions wait
/// for zero first, so writes commit in the order the caller issued them.
#[derive(Default)]
pub(crate) struct Inflight {
    count: Mutex<usize>,
    idle: Condvar,
}

impl Inflight {
    fn add(&self) {
        *self.count.lock().unwrap_or_else(PoisonError::into_inner) += 1;
    }

    fn done(&self) {
        let mut c = self.count.lock().unwrap_or_else(PoisonError::into_inner);
        *c = c.saturating_sub(1);
        if *c == 0 {
            self.idle.notify_all();
        }
    }

    /// Whether every submitted batch has committed (or failed).
    pub fn is_idle(&self) -> bool {
        *self.count.lock().unwrap_or_else(PoisonError::into_inner) == 0
    }

    /// Blocks until every submitted batch has committed (or failed).
    pub fn wait_idle(&self) {
        let mut c = self.count.lock().unwrap_or_else(PoisonError::into_inner);
        while *c > 0 {
            c = self.idle.wait(c).unwrap_or_else(PoisonError::into_inner);
        }
    }
}

pub(crate) struct AsyncWriter {
    tx: Option<Sender<Job>>,
    thread: Option<JoinHandle<()>>,
    inflight: Arc<Inflight>,
}

impl AsyncWriter {
    pub fn start(db: Database) -> FfiResult<Self> {
        let (tx, rx) = channel::<Job>();
        let inflight = Arc::new(Inflight::default());
        let counter = Arc::clone(&inflight);
        let thread = std::thread::Builder::new()
            .name("data_x-writer".into())
            .spawn(move || run(db, rx, &counter))
            .map_err(|e| FfiError::new(-1, format!("cannot start writer thread: {e}")))?;
        Ok(Self {
            tx: Some(tx),
            thread: Some(thread),
            inflight,
        })
    }

    pub fn submit(
        &self,
        ops: Vec<u8>,
        sync: bool,
        request_id: i64,
        callback: DxWriteCallback,
    ) -> FfiResult<()> {
        let tx = self
            .tx
            .as_ref()
            .ok_or_else(|| FfiError::new(-19, "database is closing"))?;
        self.inflight.add();
        tx.send(Job {
            ops,
            sync,
            request_id,
            callback,
        })
        .map_err(|_| {
            self.inflight.done();
            FfiError::new(-19, "writer thread stopped")
        })
    }

    pub fn inflight(&self) -> Arc<Inflight> {
        Arc::clone(&self.inflight)
    }

    /// Stops accepting work, lets queued batches finish, joins the thread.
    pub fn shutdown(mut self) {
        self.tx.take();
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

struct Outcome {
    status: i32,
    payload: Vec<u8>,
    base_txn: u64,
    txn_id: u64,
}

impl Outcome {
    fn failed(status: i32, payload: Vec<u8>) -> Self {
        Self {
            status,
            payload,
            base_txn: 0,
            txn_id: 0,
        }
    }
}

fn deliver(job: &Job, o: Outcome) {
    let len = o.payload.len();
    let ptr = if len == 0 {
        std::ptr::null_mut()
    } else {
        Box::into_raw(o.payload.into_boxed_slice()).cast::<u8>()
    };
    (job.callback)(job.request_id, o.status, ptr, len, o.base_txn, o.txn_id);
}

fn run(db: Database, rx: Receiver<Job>, inflight: &Inflight) {
    while let Ok(first) = rx.recv() {
        let mut group = vec![first];
        while group.len() < MAX_GROUP {
            match rx.try_recv() {
                Ok(job) => group.push(job),
                Err(_) => break,
            }
        }

        let mut outcomes: Vec<Outcome> = Vec::with_capacity(group.len());
        for job in &group {
            let r =
                std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| -> FfiResult<Outcome> {
                    let mut txn = db.begin_write()?;
                    let base_txn = txn.txn_id();
                    let mut out = Vec::new();
                    ops::apply(&mut txn, &job.ops, &mut out)?;
                    let txn_id = txn.commit_with(false)?;
                    Ok(Outcome {
                        status: DX_OK,
                        payload: out,
                        base_txn,
                        txn_id,
                    })
                }));
            match r {
                Ok(Ok(o)) => outcomes.push(o),
                Ok(Err(e)) => outcomes.push(Outcome::failed(e.code, e.msg.into_bytes())),
                Err(_) => outcomes.push(Outcome::failed(
                    DX_ERR_PANIC,
                    b"internal panic in writer".to_vec(),
                )),
            }
            inflight.done();
        }

        let full = db.durability() == Durability::Full;
        let must_sync = |job: &Job, o: &Outcome| o.status == DX_OK && (full || job.sync);
        if group.iter().zip(&outcomes).any(|(j, o)| must_sync(j, o))
            && let Err(e) = db.sync()
        {
            // Unknown whether these are on disk: report them as failed.
            let msg = format!("fsync failed, outcome unknown: {e}");
            for (job, o) in group.iter().zip(outcomes.iter_mut()) {
                if must_sync(job, o) {
                    // Committed all the same: the transaction ids stay.
                    o.status = e.code();
                    o.payload = msg.clone().into_bytes();
                }
            }
        }

        for (job, o) in group.iter().zip(outcomes) {
            deliver(job, o);
        }
    }
}
