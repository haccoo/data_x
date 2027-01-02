//! Database handle: file ownership, page reads through WAL + cache, checkpoints.

use std::collections::BTreeMap;
use std::fs::{self, File, OpenOptions, TryLockError};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{
    Arc, Condvar, Mutex, MutexGuard, PoisonError, RwLock, RwLockReadGuard, RwLockWriteGuard, Weak,
};
use std::thread::JoinHandle;
use std::time::Duration;

use crate::backup;
use crate::cache::{MAIN_FILE, PageCache, SharedPage};
use crate::catalog;
use crate::cipher::PageCipher;
use crate::compact::Compaction;
use crate::crypto::{self, EncryptionKey};
use crate::error::{DxError, Result};
use crate::header::{FileHeader, Meta};
use crate::node;
use crate::page::{CATALOG_ROOT_INITIAL, META_PAGE, PAGE_SIZE, PageId, kind, new_page};
use crate::pio;
use crate::txn::{PageReader, ReadTxn, WriteTxn};
use crate::wal::{FRAME_SIZE, Recovered, WAL_HEADER, WalIndex, WalWriter};

/// When the WAL fsyncs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum Durability {
    /// Default. fsync only at checkpoints (and close). An OS crash or power loss
    /// may drop the newest commits; the database is never corrupted. App crashes
    /// lose nothing.
    #[default]
    Normal,
    /// fsync the WAL on every commit: committed data survives power loss.
    /// Much slower for small commits (F_FULLFSYNC on Apple flushes the drive
    /// cache, ~4 ms per commit); concurrent commits share one fsync.
    Full,
}

#[derive(Clone)]
pub struct Options {
    /// Create the database when the file does not exist.
    pub create: bool,
    pub durability: Durability,
    /// Page cache capacity in pages (16 KiB each).
    pub cache_pages: usize,
    /// Checkpoint automatically once the WAL holds this many frames (16 KiB
    /// each). A checkpoint costs a few fsyncs whatever its size, so a larger
    /// value means cheaper commits on average and a larger WAL file.
    pub checkpoint_frames: u64,
    /// Encryption key; required for encrypted databases, enables encryption on create.
    pub key: Option<EncryptionKey>,
}

impl Default for Options {
    fn default() -> Self {
        Self {
            create: true,
            durability: Durability::Normal,
            cache_pages: 1024,
            checkpoint_frames: 2000,
            key: None,
        }
    }
}

pub(crate) struct Committed {
    pub meta: Meta,
    /// Global number of the last committed WAL frame.
    pub max_frame: u64,
    /// Global frame number preceding the first frame of the current WAL file.
    pub base: u64,
    pub index: WalIndex,
}

/// Active read snapshots, by the last WAL frame they see.
#[derive(Default)]
struct Gate {
    readers: BTreeMap<u64, usize>,
    /// An explicit `checkpoint(wait: true)` holds new readers back until the
    /// current ones finish.
    draining: bool,
}

/// Outcome of a WAL reset attempt.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Reset {
    /// A new generation started; its header still needs an fsync.
    Started,
    /// The WAL holds no frames: nothing to do.
    Empty,
    /// Readers still need the WAL.
    Busy,
}

/// Checkpoint progress, guarded by one mutex so copies and resets never overlap.
struct Ckpt {
    /// Global frame number up to which every page is in the (synced) main file.
    backfilled: u64,
}

/// The slot of the single writer.
#[derive(Default)]
struct WriterSlot {
    busy: bool,
    /// The checkpoint thread takes the slot next: under a stream of commits it
    /// would otherwise never find it free, and the WAL would grow without bound.
    reserved: bool,
}

/// How long the checkpoint thread keeps the slot reserved for itself.
const RESERVE: Duration = Duration::from_millis(100);

/// Wakes the checkpoint thread.
#[derive(Default)]
pub(crate) struct Wake {
    state: Mutex<(bool, bool)>, // (requested, shutdown)
    cv: Condvar,
}

impl Wake {
    fn request(&self) {
        let mut s = self.state.lock().unwrap_or_else(PoisonError::into_inner);
        if !s.0 {
            s.0 = true;
            self.cv.notify_one();
        }
    }

    /// Waits for a request; false once shut down.
    fn wait(&self) -> bool {
        let mut s = self.state.lock().unwrap_or_else(PoisonError::into_inner);
        while !s.0 && !s.1 {
            s = self.cv.wait(s).unwrap_or_else(PoisonError::into_inner);
        }
        s.0 = false;
        !s.1
    }

    fn shutdown(&self) {
        self.state.lock().unwrap_or_else(PoisonError::into_inner).1 = true;
        self.cv.notify_all();
    }
}

/// The engine-owned checkpoint thread; joined when the last [`Database`] handle
/// goes away (transactions still alive keep the files open, not the thread).
struct Checkpointer {
    wake: Arc<Wake>,
    thread: Option<JoinHandle<()>>,
}

impl Drop for Checkpointer {
    fn drop(&mut self) {
        self.wake.shutdown();
        if let Some(t) = self.thread.take() {
            let _ = t.join();
        }
    }
}

fn run_checkpointer(shared: Weak<Shared>, wake: Arc<Wake>) {
    while wake.wait() {
        let Some(s) = shared.upgrade() else { return };
        // Best effort: an error poisons the database where durability is at
        // stake; otherwise the next request retries.
        let _ = s.checkpoint_background();
    }
}

pub(crate) struct Shared {
    pub path: PathBuf,
    pub file: File,
    pub wal_file: File,
    pub cipher: Box<dyn PageCipher>,
    pub options: Options,
    pub state: RwLock<Committed>,
    pub cache: Mutex<PageCache>,
    pub wal: Mutex<WalWriter>,
    writer: Mutex<WriterSlot>,
    writer_cv: Condvar,
    gate: Mutex<Gate>,
    gate_cv: Condvar,
    ckpt: Mutex<Ckpt>,
    wake: Arc<Wake>,
    /// `max_frame` of the last checkpoint request (requests are spaced out).
    requested_at: AtomicU64,
    /// A background checkpoint could not reset the WAL (a reader or writer was
    /// active): retried when the last reader leaves or the writer finishes.
    ckpt_pending: AtomicBool,
    /// An explicit checkpoint had to be left to the checkpoint thread, which then
    /// cuts the WAL file too.
    trim_wanted: AtomicBool,
    /// Set after a failed fsync: durability can no longer be promised.
    pub poisoned: AtomicBool,
    /// Successful WAL fsyncs since opening (diagnostics, tests).
    pub wal_syncs: AtomicU64,
    /// Global number of the last frame known to be on stable storage.
    wal_synced: AtomicU64,
    /// What opening had to do about the WAL, until someone takes it.
    recovery: Mutex<Option<WalRecovery>>,
    /// Set once opening succeeded: until then closing changes nothing.
    ready: AtomicBool,
}

/// A handle to an open database. Cheap to clone; the files close when the last
/// handle and the last transaction are dropped.
#[derive(Clone)]
pub struct Database {
    // Declared first so the checkpoint thread is joined before `shared` drops.
    _checkpointer: Arc<Checkpointer>,
    pub(crate) shared: Arc<Shared>,
}

pub(crate) fn lock<T>(m: &Mutex<T>) -> Result<MutexGuard<'_, T>> {
    m.lock()
        .map_err(|_| DxError::corrupt("internal lock poisoned by an earlier panic"))
}

pub(crate) fn read<T>(m: &RwLock<T>) -> Result<RwLockReadGuard<'_, T>> {
    m.read()
        .map_err(|_| DxError::corrupt("internal lock poisoned by an earlier panic"))
}

pub(crate) fn write<T>(m: &RwLock<T>) -> Result<RwLockWriteGuard<'_, T>> {
    m.write()
        .map_err(|_| DxError::corrupt("internal lock poisoned by an earlier panic"))
}

pub(crate) fn wal_path(path: &Path) -> PathBuf {
    let mut p = path.as_os_str().to_owned();
    p.push("-wal");
    PathBuf::from(p)
}

impl Database {
    pub fn open(path: impl AsRef<Path>, options: Options) -> Result<Database> {
        let path = path.as_ref().to_path_buf();
        if !path.exists() {
            if !options.create {
                return Err(DxError::Io(std::io::ErrorKind::NotFound.into()));
            }
            create_new(&path, options.key.as_ref())?;
        }

        let file = OpenOptions::new().read(true).write(true).open(&path)?;
        match file.try_lock() {
            Ok(()) => {}
            Err(TryLockError::WouldBlock) => return Err(DxError::Locked),
            Err(TryLockError::Error(e)) => return Err(e.into()),
        }

        let mut hp = new_page();
        pio::read_exact_at(&file, &mut hp[..], 0).map_err(|e| match e.kind() {
            std::io::ErrorKind::UnexpectedEof => DxError::NotADatabase,
            // The disk could not be read: that says nothing about the file.
            _ => DxError::Io(e),
        })?;
        let header = FileHeader::decode(&mut hp)?;
        let cipher = crypto::cipher_for(&header, options.key.as_ref())?;

        let wal_file = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(wal_path(&path))?;
        let recovered = WalWriter::recover(&wal_file, header.db_id)?;
        let recovered_base = recovered.writer.base();
        let plan = Plan::of(&file, &*cipher, &recovered)?;

        let shared = Shared {
            path,
            file,
            wal_file,
            cipher,
            state: RwLock::new(Committed {
                meta: Meta {
                    page_count: 0,
                    catalog_root: 0,
                    freelist_head: 0,
                    freelist_count: 0,
                    txn_id: 0,
                },
                max_frame: recovered.max_frame,
                base: recovered.writer.base(),
                index: recovered.index,
            }),
            cache: Mutex::new(PageCache::new(options.cache_pages)),
            wal: Mutex::new(recovered.writer),
            writer: Mutex::new(WriterSlot::default()),
            writer_cv: Condvar::new(),
            gate: Mutex::new(Gate::default()),
            gate_cv: Condvar::new(),
            ckpt: Mutex::new(Ckpt {
                backfilled: recovered_base,
            }),
            wake: Arc::new(Wake::default()),
            requested_at: AtomicU64::new(0),
            ckpt_pending: AtomicBool::new(false),
            trim_wanted: AtomicBool::new(false),
            poisoned: AtomicBool::new(false),
            wal_syncs: AtomicU64::new(0),
            wal_synced: AtomicU64::new(0),
            recovery: Mutex::new(None),
            ready: AtomicBool::new(false),
            options,
        };

        let shared = Arc::new(shared);
        plan.carry_out(&shared)?;
        shared.ready.store(true, Ordering::Release);

        let wake = Arc::clone(&shared.wake);
        let weak = Arc::downgrade(&shared);
        let thread = std::thread::Builder::new()
            .name("data_x-checkpoint".into())
            .spawn(move || run_checkpointer(weak, wake))?;
        Ok(Database {
            _checkpointer: Arc::new(Checkpointer {
                wake: Arc::clone(&shared.wake),
                thread: Some(thread),
            }),
            shared,
        })
    }

    pub fn path(&self) -> &Path {
        &self.shared.path
    }

    pub fn is_encrypted(&self) -> bool {
        self.shared.cipher.is_encrypted()
    }

    pub fn durability(&self) -> Durability {
        self.shared.options.durability
    }

    /// Starts a snapshot read transaction. Never blocks on the writer.
    pub fn begin_read(&self) -> Result<ReadTxn> {
        self.shared.reader()
    }

    /// Starts the write transaction, waiting until the current writer finishes.
    pub fn begin_write(&self) -> Result<WriteTxn> {
        if self.shared.poisoned.load(Ordering::Acquire) {
            return Err(DxError::SyncFailed);
        }
        self.shared.acquire_writer()?;
        self.writer_txn()
    }

    /// Starts the write transaction only if the writer slot is free right now
    /// (never blocks the caller); `None` when another writer holds it.
    pub fn try_begin_write(&self) -> Result<Option<WriteTxn>> {
        if self.shared.poisoned.load(Ordering::Acquire) {
            return Err(DxError::SyncFailed);
        }
        if !self.shared.try_acquire_writer()? {
            return Ok(None);
        }
        self.writer_txn().map(Some)
    }

    /// Builds the write transaction for a caller that owns the writer slot.
    fn writer_txn(&self) -> Result<WriteTxn> {
        let (meta, max_frame) = match read(&self.shared.state) {
            Ok(st) => (st.meta, st.max_frame),
            Err(e) => {
                self.shared.release_writer();
                return Err(e);
            }
        };
        Ok(WriteTxn::new(Arc::clone(&self.shared), meta, max_frame))
    }

    /// Copies committed WAL frames into the main file and starts a new WAL
    /// generation, whose file is cut to its header; automatic checkpoints on the
    /// engine's checkpoint thread keep its size, since the next commits would only
    /// have to grow it again.
    ///
    /// Readers may still need frames, and a writer may be at work: with `wait` this
    /// waits for them (new readers are held back meanwhile). Without it returns
    /// `false` and the checkpoint thread does the same once they are done.
    pub fn checkpoint(&self, wait: bool) -> Result<bool> {
        if wait {
            self.shared.acquire_writer()?;
        } else {
            // First: whoever is in the way now wakes the thread when done.
            self.shared.trim_wanted.store(true, Ordering::Release);
            if self.shared.ckpt.try_lock().is_err() || !self.shared.try_acquire_writer()? {
                self.shared.wake.request();
                return Ok(false);
            }
        }
        let r = self.shared.checkpoint(wait);
        self.shared.release_writer();
        r
    }

    /// Shrinks the file to the pages in use: pages are moved to the front in one
    /// write transaction (atomic through the WAL like any commit), then a
    /// checkpoint that waits for active readers copies them into the main file
    /// and truncates it. Waits for the writer slot like [`Self::begin_write`].
    pub fn compact(&self) -> Result<Compaction> {
        let mut w = self.begin_write()?;
        let stats = crate::compact::relocate(&mut w)?;
        w.commit()?;
        self.shared.acquire_writer()?;
        let r = self.shared.checkpoint_with(true, true);
        self.shared.release_writer();
        r?;
        Ok(stats)
    }

    /// Forces committed WAL frames to stable storage (group commit / `Normal` mode).
    pub fn sync(&self) -> Result<()> {
        self.shared.sync_wal()
    }

    /// How often the WAL was fsynced since opening (diagnostics, tests).
    pub fn wal_syncs(&self) -> u64 {
        self.shared.wal_syncs.load(Ordering::Relaxed)
    }

    /// What opening had to do about a WAL that was not intact, if anything. Only the
    /// first call gets it, so that it is reported once.
    pub fn take_wal_recovery(&self) -> Result<Option<WalRecovery>> {
        Ok(lock(&self.shared.recovery)?.take())
    }

    /// Drops every cached page (OS memory warning).
    pub fn release_memory(&self) -> Result<()> {
        lock(&self.shared.cache)?.clear();
        Ok(())
    }

    pub fn stats(&self) -> Result<Stats> {
        let st = read(&self.shared.state)?;
        let wal_frames = st.max_frame - st.base;
        Ok(Stats {
            page_count: st.meta.page_count,
            free_pages: st.meta.freelist_count,
            wal_frames,
            cached_pages: lock(&self.shared.cache)?.len(),
            txn_id: st.meta.txn_id,
        })
    }
}

/// Opening found commits behind damage in the WAL (or a WAL that had lost its end)
/// and dealt with it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WalRecovery {
    /// At least this many of the newest commits are gone; 0 when nothing is.
    pub lost_commits: u64,
    /// The copy of the files from before, when commits are gone.
    pub original: Option<PathBuf>,
}

/// A state the files may hold.
struct Candidate {
    /// The WAL frames that belong to it; every other page is in the main file.
    index: WalIndex,
    /// Its last transaction, when the WAL holds it.
    txn: Option<u64>,
    /// Whether every structure has to be verified before it is used.
    verify: bool,
    /// Whether commits are lost with it, so the files are copied first.
    lossy: bool,
}

/// What opening does with the files it found.
enum Plan {
    /// The WAL is intact up to its last commit (this is the normal case).
    Use { txn: Option<u64> },
    /// It is not: take the first state that holds, and leave the WAL behind.
    Choose {
        candidates: Vec<Candidate>,
        /// The last frame of the WAL that matters.
        max_frame: u64,
        /// The last transaction known to have been committed.
        newest: u64,
    },
}

impl Plan {
    fn of(file: &File, cipher: &dyn PageCipher, wal: &Recovered) -> Result<Plan> {
        let beyond = wal.beyond.as_ref();
        if wal.last_txn.is_none() && beyond.is_none() {
            return Ok(Plan::Use { txn: None });
        }
        // The WAL is synced before a checkpoint copies from it, so the main file is
        // never ahead of it. When it is, the WAL lost frames that were copied: with
        // the older ones left in it, pages of two states would be mixed.
        let main_txn = main_file_txn(file, cipher)?;
        let ahead = main_txn.is_some_and(|m| match (wal.last_txn, beyond) {
            (Some(last), _) => m > last,
            (None, Some(b)) => m >= b.first_txn,
            (None, None) => false,
        });
        if beyond.is_none() && !ahead {
            return Ok(Plan::Use { txn: wal.last_txn });
        }
        let newest = beyond.map(|b| b.last_txn).or(wal.last_txn);
        let mut candidates = Vec::new();
        if let Some(b) = beyond
            && b.missing.as_ref().is_some_and(Vec::is_empty)
            && main_txn <= newest
        {
            candidates.push(Candidate {
                index: b.index.clone(),
                txn: newest,
                verify: true,
                lossy: false,
            });
        }
        if ahead && main_txn >= newest {
            // Everything was copied. Also after a power loss while a new generation
            // began: old frames may then lie behind a half-written new one.
            candidates.push(Candidate {
                index: WalIndex::default(),
                txn: None,
                verify: true,
                lossy: false,
            });
        }
        if !ahead {
            candidates.push(Candidate {
                index: wal.index.clone(),
                txn: wal.last_txn,
                verify: false,
                lossy: true,
            });
        }
        Ok(Plan::Choose {
            candidates,
            max_frame: beyond.map_or(wal.max_frame, |b| b.max_frame),
            newest: newest.unwrap_or(0),
        })
    }

    fn carry_out(self, shared: &Arc<Shared>) -> Result<()> {
        let (candidates, max_frame, newest) = match self {
            Plan::Use { txn } => {
                shared.load_meta(txn)?;
                return shared.reader()?.check_length();
            }
            Plan::Choose {
                candidates,
                max_frame,
                newest,
            } => (candidates, max_frame, newest),
        };
        let mut original = None;
        let mut result = Err(DxError::corrupt(
            "the WAL lost commits that were partly copied into the main file",
        ));
        for c in candidates {
            {
                let mut st = write(&shared.state)?;
                st.index = c.index;
                st.max_frame = max_frame;
            }
            result = shared.load_meta(c.txn).and_then(|()| {
                let r = shared.reader()?;
                r.check_length()?;
                if c.verify {
                    r.check_integrity()?;
                }
                Ok(())
            });
            if let Err(DxError::Io(_)) = result {
                return result; // says nothing about the files
            }
            if result.is_ok() {
                if c.lossy {
                    original = Some(backup::keep_damaged(&shared.path, &shared.file)?);
                }
                break;
            }
        }
        result?;
        // No commit may ever follow frames that were given up.
        lock(&shared.wal)?.skip_to(max_frame);
        shared.checkpoint(true)?;
        let now = read(&shared.state)?.meta.txn_id;
        *lock(&shared.recovery)? = Some(WalRecovery {
            lost_commits: newest.saturating_sub(now),
            original,
        });
        Ok(())
    }
}

/// The last transaction in the main file, when its meta page is intact.
fn main_file_txn(file: &File, cipher: &dyn PageCipher) -> Result<Option<u64>> {
    let mut page = new_page();
    match pio::read_exact_at(file, &mut page[..], META_PAGE as u64 * PAGE_SIZE as u64) {
        Ok(()) => {}
        Err(e) if e.kind() == std::io::ErrorKind::UnexpectedEof => return Ok(None),
        Err(e) => return Err(e.into()),
    }
    Ok(cipher
        .open(META_PAGE, &mut page)
        .and_then(|()| Meta::decode(&page))
        .ok()
        .map(|m| m.txn_id))
}

#[derive(Debug, Clone, Copy)]
pub struct Stats {
    pub page_count: u32,
    pub free_pages: u32,
    pub wal_frames: u64,
    pub cached_pages: usize,
    pub txn_id: u64,
}

/// Writes a new, empty database atomically (temp file + rename).
pub(crate) fn create_new(path: &Path, key: Option<&EncryptionKey>) -> Result<()> {
    let (header, cipher) = crypto::new_header(key)?;
    let mut tmp = path.as_os_str().to_owned();
    tmp.push(".dx-tmp");
    let tmp = PathBuf::from(tmp);

    let file = OpenOptions::new()
        .read(true)
        .write(true)
        .create(true)
        .truncate(true)
        .open(&tmp)?;
    let mut buf = vec![0u8; 3 * PAGE_SIZE];

    let hp = header.encode()?;
    buf[..PAGE_SIZE].copy_from_slice(&hp[..]);

    let mut mp = new_page();
    Meta {
        page_count: 3,
        catalog_root: CATALOG_ROOT_INITIAL,
        freelist_head: 0,
        freelist_count: 0,
        txn_id: 0,
    }
    .encode_into(&mut mp);
    let mut cp = new_page();
    node::init(&mut cp[..], kind::LEAF, node::CATALOG_TAG);
    catalog::write_copy(&mut mp, &cp);
    cipher.seal(META_PAGE, &mut mp)?;
    buf[PAGE_SIZE..2 * PAGE_SIZE].copy_from_slice(&mp[..]);

    cipher.seal(CATALOG_ROOT_INITIAL, &mut cp)?;
    buf[2 * PAGE_SIZE..].copy_from_slice(&cp[..]);

    pio::write_all_at(&file, &buf, 0)?;
    file.sync_all()?;
    drop(file);

    // A WAL left by a deleted database would be rejected by db_id anyway; remove it.
    let _ = fs::remove_file(wal_path(path));
    fs::rename(&tmp, path)?;
    sync_dir(path);
    Ok(())
}

/// Makes renames in the directory of `path` durable (Windows needs nothing).
pub(crate) fn sync_dir(path: &Path) {
    #[cfg(unix)]
    if let Some(dir) = path.parent() {
        let dir = if dir.as_os_str().is_empty() {
            Path::new(".")
        } else {
            dir
        };
        if let Ok(d) = File::open(dir) {
            let _ = d.sync_all();
        }
    }
    #[cfg(not(unix))]
    let _ = path;
}

impl ReadTxn {
    /// Fails when pages are neither in the file nor in the WAL. Free pages may be:
    /// one that was freed by the transaction that added it was never written.
    fn check_length(&self) -> Result<()> {
        let count = self.meta().page_count;
        let have = self.shared().file.metadata()?.len() / PAGE_SIZE as u64;
        if have >= u64::from(count) {
            return Ok(());
        }
        let missing: Vec<PageId> = {
            let st = read(&self.shared().state)?;
            (have as PageId..count)
                .filter(|&id| st.index.lookup(id, self.max_frame()).is_none())
                .collect()
        };
        if missing.is_empty() {
            return Ok(());
        }
        let free = backup::free_pages(self)?;
        match missing.iter().find(|id| !free.contains(id)) {
            Some(id) => Err(DxError::corrupt(format!(
                "the file ends after {have} of {count} pages, page {id} is missing"
            ))),
            None => Ok(()),
        }
    }
}

impl Shared {
    /// Takes the meta page of the current state, whose last transaction is `txn`
    /// when the WAL holds it.
    fn load_meta(&self, txn: Option<u64>) -> Result<()> {
        let max_frame = read(&self.state)?.max_frame;
        let meta = Meta::decode(&*self.read_page(META_PAGE, max_frame)?)?;
        if meta.page_count < 3 || meta.catalog_root == 0 || meta.catalog_root >= meta.page_count {
            return Err(DxError::corrupt("meta page is inconsistent"));
        }
        // The last commit frame and the meta page it carries must agree.
        if let Some(txn) = txn
            && txn != meta.txn_id
        {
            return Err(DxError::corrupt(format!(
                "WAL ends at transaction {txn} but the meta page says {}",
                meta.txn_id
            )));
        }
        write(&self.state)?.meta = meta;
        Ok(())
    }

    fn reader(self: &Arc<Self>) -> Result<ReadTxn> {
        let (meta, max_frame) = self.enter_reader()?;
        Ok(ReadTxn::new(Arc::clone(self), meta, max_frame))
    }

    /// Reads the version of page `id` visible at `max_frame`, through the cache.
    pub fn read_page(&self, id: PageId, max_frame: u64) -> Result<SharedPage> {
        let (version, base) = self.locate(id, max_frame)?;
        if let Some(p) = lock(&self.cache)?.get(id, version) {
            return Ok(p);
        }
        let mut buf = new_page();
        self.load(id, version, base, &mut buf)?;
        let shared: SharedPage = Arc::from(buf);
        lock(&self.cache)?.insert(id, version, Arc::clone(&shared));
        Ok(shared)
    }

    /// [`Self::read_page`] into `buf`, past the cache (which a scan of the whole
    /// file would empty).
    pub fn load_page(&self, id: PageId, max_frame: u64, buf: &mut [u8; PAGE_SIZE]) -> Result<()> {
        let (version, base) = self.locate(id, max_frame)?;
        self.load(id, version, base, buf)
    }

    /// Where the version of page `id` visible at `max_frame` is: its WAL frame or
    /// `MAIN_FILE`, and the base of the WAL generation.
    fn locate(&self, id: PageId, max_frame: u64) -> Result<(u64, u64)> {
        let st = read(&self.state)?;
        let version = st.index.lookup(id, max_frame).unwrap_or(MAIN_FILE);
        Ok((version, st.base))
    }

    fn load(&self, id: PageId, version: u64, base: u64, buf: &mut [u8; PAGE_SIZE]) -> Result<()> {
        if version == MAIN_FILE {
            pio::read_exact_at(&self.file, &mut buf[..], id as u64 * PAGE_SIZE as u64).map_err(
                |e| match e.kind() {
                    std::io::ErrorKind::UnexpectedEof => {
                        DxError::corrupt(format!("page {id} is past the end of the file"))
                    }
                    _ => DxError::Io(e),
                },
            )?;
        } else {
            pio::read_exact_at(
                &self.wal_file,
                &mut buf[..],
                WalWriter::payload_offset(base, version),
            )?;
        }
        self.cipher.open(id, buf)
    }

    /// Registers a reader and returns its snapshot (meta, last visible frame).
    fn enter_reader(&self) -> Result<(Meta, u64)> {
        let mut g = lock(&self.gate)?;
        while g.draining {
            g = self
                .gate_cv
                .wait(g)
                .map_err(|_| DxError::corrupt("internal lock poisoned"))?;
        }
        let snapshot = {
            let st = read(&self.state)?;
            (st.meta, st.max_frame)
        };
        *g.readers.entry(snapshot.1).or_insert(0) += 1;
        Ok(snapshot)
    }

    pub(crate) fn leave_reader(&self, snapshot: u64) {
        if let Ok(mut g) = self.gate.lock() {
            if let Some(n) = g.readers.get_mut(&snapshot) {
                *n -= 1;
                if *n == 0 {
                    g.readers.remove(&snapshot);
                }
            }
            if g.readers.is_empty() {
                self.gate_cv.notify_all();
                self.retry_checkpoint();
            }
        }
    }

    /// Wakes the checkpoint thread again if its last run had to skip the reset.
    fn retry_checkpoint(&self) {
        if self.ckpt_pending.swap(false, Ordering::AcqRel) {
            self.wake.request();
        }
    }

    fn acquire_writer(&self) -> Result<()> {
        let mut slot = lock(&self.writer)?;
        while slot.busy || slot.reserved {
            slot = self
                .writer_cv
                .wait(slot)
                .map_err(|_| DxError::corrupt("internal lock poisoned"))?;
        }
        slot.busy = true;
        Ok(())
    }

    /// Takes the writer slot before any other waiter, giving up after
    /// [`RESERVE`] (a transaction may stay open for long). For the checkpoint
    /// thread, which must not hold `ckpt` meanwhile: an explicit checkpoint
    /// takes the slot first and `ckpt` second.
    fn acquire_writer_next(&self) -> Result<bool> {
        let mut slot = lock(&self.writer)?;
        slot.reserved = true;
        let (mut slot, _) = self
            .writer_cv
            .wait_timeout_while(slot, RESERVE, |s| s.busy)
            .map_err(|_| DxError::corrupt("internal lock poisoned"))?;
        slot.reserved = false;
        if slot.busy {
            return Ok(false); // whoever holds it wakes the next one
        }
        slot.busy = true;
        Ok(true)
    }

    fn try_acquire_writer(&self) -> Result<bool> {
        let mut slot = lock(&self.writer)?;
        if slot.busy || slot.reserved {
            return Ok(false);
        }
        slot.busy = true;
        Ok(true)
    }

    pub(crate) fn release_writer(&self) {
        self.free_writer_slot();
        self.retry_checkpoint();
    }

    fn free_writer_slot(&self) {
        if let Ok(mut slot) = self.writer.lock() {
            slot.busy = false;
            if slot.reserved {
                self.writer_cv.notify_all(); // the checkpoint thread is one of them
            } else {
                self.writer_cv.notify_one();
            }
        }
    }

    pub(crate) fn sync_wal(&self) -> Result<()> {
        // Committed frames are written before the state names them.
        let written = read(&self.state)?.max_frame;
        if let Err(e) = self.wal_file.sync_data() {
            self.poisoned.store(true, Ordering::Release);
            return Err(e.into());
        }
        self.wal_syncs.fetch_add(1, Ordering::Relaxed);
        self.wal_synced.fetch_max(written, Ordering::Relaxed);
        Ok(())
    }

    /// Called after each commit: wakes the checkpoint thread once the WAL holds
    /// `checkpoint_frames` frames, then again every quarter of that while the
    /// WAL cannot be reset (a long-lived reader).
    pub(crate) fn maybe_request_checkpoint(&self, max_frame: u64) -> Result<()> {
        let limit = self.options.checkpoint_frames;
        let base = read(&self.state)?.base;
        if max_frame - base < limit {
            return Ok(());
        }
        let last = self.requested_at.load(Ordering::Relaxed);
        if last > base && max_frame - last < (limit / 4).max(1) {
            return Ok(());
        }
        self.requested_at.store(max_frame, Ordering::Relaxed);
        self.wake.request();
        Ok(())
    }

    /// Automatic checkpoint on the checkpoint thread. Neither copying nor the
    /// main-file fsync holds the writer slot or blocks readers; the WAL reset
    /// takes the writer slot only if it is free and blocks readers only for an
    /// in-memory switch. Only when the WAL has grown to twice its limit does the
    /// next commit wait for the reset.
    fn checkpoint_background(&self) -> Result<bool> {
        let mut ck = lock(&self.ckpt)?;
        self.backfill(&mut ck)?;
        if !self.try_acquire_writer()? {
            // Set before the writer can finish: its release retries.
            self.ckpt_pending.store(true, Ordering::Release);
            let mut taken = self.try_acquire_writer()?;
            if !taken && self.wal_must_shrink()? {
                drop(ck);
                taken = self.acquire_writer_next()?;
                if !taken {
                    return Ok(false);
                }
                ck = match lock(&self.ckpt) {
                    Ok(ck) => ck,
                    Err(e) => {
                        self.free_writer_slot();
                        return Err(e);
                    }
                };
            }
            if !taken {
                return Ok(false);
            }
            self.ckpt_pending.store(false, Ordering::Release);
        }
        let reset = self.reset_wal(&mut ck).and_then(|reset| {
            if reset != Reset::Busy && self.trim_wanted.load(Ordering::Acquire) {
                self.trim_wal()?;
            }
            Ok(reset)
        });
        // Release without retrying on our own behalf (a pending retry belongs
        // to the reader that leaves last).
        self.free_writer_slot();
        match reset? {
            Reset::Started => self.sync_wal().map(|()| true),
            Reset::Empty => Ok(true),
            Reset::Busy => Ok(false),
        }
    }

    /// Whether the WAL is far beyond its limit and no reader stands in the way.
    fn wal_must_shrink(&self) -> Result<bool> {
        let frames = {
            let st = read(&self.state)?;
            st.max_frame - st.base
        };
        Ok(frames >= self.options.checkpoint_frames.saturating_mul(2)
            && lock(&self.gate)?.readers.is_empty())
    }

    /// Checkpoint; the caller must own the writer slot.
    pub(crate) fn checkpoint(&self, wait: bool) -> Result<bool> {
        self.checkpoint_with(wait, false)
    }

    /// Checkpoint; with `truncate` (requires `wait`) the main file is then cut
    /// to the committed page count while readers are still held back, so no
    /// snapshot can need a page beyond it. The caller owns the writer slot.
    pub(crate) fn checkpoint_with(&self, wait: bool, truncate: bool) -> Result<bool> {
        let mut ck = lock(&self.ckpt)?;
        if wait {
            let mut g = lock(&self.gate)?;
            g.draining = true;
            while !g.readers.is_empty() {
                g = self
                    .gate_cv
                    .wait(g)
                    .map_err(|_| DxError::corrupt("internal lock poisoned"))?;
            }
        }
        let reset = self
            .backfill(&mut ck)
            .and_then(|()| self.reset_wal(&mut ck))
            .and_then(|reset| {
                if reset != Reset::Busy {
                    if truncate && wait {
                        self.truncate_main_file()?;
                    }
                    self.trim_wal()?;
                }
                Ok(reset)
            });
        if wait {
            if let Ok(mut g) = self.gate.lock() {
                g.draining = false;
            }
            self.gate_cv.notify_all();
        }
        match reset? {
            Reset::Started => self.sync_wal().map(|()| true),
            Reset::Empty => Ok(true),
            Reset::Busy => Ok(false),
        }
    }

    /// Cuts the WAL file to its header when the current generation holds no
    /// frame: a reset only overwrites old frames, so the file would otherwise
    /// keep its largest size. The caller owns the writer slot (or is the last
    /// owner of the engine), so no frame is appended meanwhile.
    fn trim_wal(&self) -> Result<()> {
        self.trim_wanted.store(false, Ordering::Release);
        let _wal = lock(&self.wal)?;
        let st = read(&self.state)?;
        if st.max_frame == st.base && self.wal_file.metadata()?.len() > WAL_HEADER as u64 {
            self.wal_file.set_len(WAL_HEADER as u64)?;
        }
        Ok(())
    }

    /// Cuts the main file to the committed page count (every frame is in it and
    /// no reader is active) and forgets cached pages beyond it.
    fn truncate_main_file(&self) -> Result<()> {
        let pages = read(&self.state)?.meta.page_count;
        let len = pages as u64 * PAGE_SIZE as u64;
        if self.file.metadata()?.len() > len {
            self.file.set_len(len)?;
            self.file.sync_all()?;
        }
        lock(&self.cache)?.drop_from(pages);
        Ok(())
    }

    /// Copies into the main file, and syncs it, every page version that all
    /// active snapshots see: for each page its latest frame up to the oldest
    /// reader's snapshot. A reader never reads such a page from the main file
    /// (it has a WAL frame for it at or before its snapshot), so readers and
    /// the writer carry on meanwhile; frames themselves never change.
    fn backfill(&self, ck: &mut Ckpt) -> Result<()> {
        let limit = {
            let g = lock(&self.gate)?;
            let st = read(&self.state)?;
            g.readers
                .keys()
                .next()
                .map_or(st.max_frame, |&oldest| oldest.min(st.max_frame))
        };
        if limit <= ck.backfilled {
            return Ok(());
        }
        let (mut pages, base) = {
            let st = read(&self.state)?;
            (st.index.backfill_set(ck.backfilled, limit), st.base)
        };
        pages.sort_unstable_by_key(|&(id, _)| id);

        // First the WAL: after a power loss in the middle of the copying it has to
        // hold every commit the main file has parts of.
        if self.wal_synced.load(Ordering::Relaxed) < limit {
            self.sync_wal()?;
        }

        // Sealed images are location independent: copy them byte for byte.
        let mut buf = vec![0u8; PAGE_SIZE];
        for &(id, frame) in &pages {
            pio::read_exact_at(
                &self.wal_file,
                &mut buf,
                WalWriter::payload_offset(base, frame),
            )?;
            pio::write_all_at(&self.file, &buf, id as u64 * PAGE_SIZE as u64)?;
        }
        if let Err(e) = self.file.sync_data() {
            self.poisoned.store(true, Ordering::Release);
            return Err(e.into());
        }
        ck.backfilled = limit;
        Ok(())
    }

    /// Starts a new WAL generation when every frame is in the main file and no
    /// reader holds a snapshot (the next frames overwrite the old ones). The
    /// caller owns the writer slot (so no frame is added meanwhile) and fsyncs
    /// the WAL afterwards when this returns `true`. When readers prevent the
    /// reset, the last one to leave wakes the checkpoint thread again.
    fn reset_wal(&self, ck: &mut Ckpt) -> Result<Reset> {
        let mut wal = lock(&self.wal)?;
        let (max_frame, base) = {
            let st = read(&self.state)?;
            (st.max_frame, st.base)
        };
        if max_frame == base {
            return Ok(Reset::Empty);
        }
        loop {
            if ck.backfilled < max_frame {
                // Commits landed after the copy: copy the tail too.
                self.backfill(ck)?;
            }
            let g = lock(&self.gate)?;
            if !g.readers.is_empty() {
                // Under the gate lock, so the last reader to leave sees it.
                self.ckpt_pending.store(true, Ordering::Release);
                return Ok(Reset::Busy);
            }
            if ck.backfilled < max_frame {
                continue; // a reader limited the copy and has left since
            }
            break;
        }
        let next = wal.next_generation();
        {
            let g = lock(&self.gate)?;
            if !g.readers.is_empty() {
                self.ckpt_pending.store(true, Ordering::Release);
                return Ok(Reset::Busy);
            }
            // Readers starting after this block read every page from the main
            // file, which holds all of it.
            let mut st = write(&self.state)?;
            let latest = st.index.latest().collect::<Vec<_>>();
            st.index.clear();
            st.base = next.base();
            st.max_frame = next.base();
            drop(st);
            // The main-file copy of these pages changed: re-key the newest cached version.
            let mut cache = lock(&self.cache)?;
            for &(id, frame) in &latest {
                cache.remove(id, MAIN_FILE);
                if let Some(p) = cache.get(id, frame) {
                    cache.remove(id, frame);
                    cache.insert(id, MAIN_FILE, p);
                }
            }
            drop(g);
        }
        ck.backfilled = next.base();
        let max_len = self
            .options
            .checkpoint_frames
            .max(64)
            .saturating_mul(2)
            .saturating_mul(FRAME_SIZE as u64);
        if let Err(e) = next.start(&self.wal_file, max_len) {
            // Memory already points at the new generation: stop all writes.
            self.poisoned.store(true, Ordering::Release);
            return Err(e);
        }
        *wal = next;
        Ok(Reset::Started)
    }
}

impl Drop for Shared {
    fn drop(&mut self) {
        // Every transaction holds an Arc<Shared>, so nobody can be reading or
        // writing here.
        if *self.ready.get_mut() {
            let _ = self.checkpoint(false);
        }
    }
}
