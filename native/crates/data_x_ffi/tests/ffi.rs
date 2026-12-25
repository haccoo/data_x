#![allow(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::undocumented_unsafe_blocks
)]

use std::ffi::{CStr, CString};
use std::path::PathBuf;
use std::sync::Mutex;
use std::sync::mpsc::{Sender, channel};

use data_x::*;

struct Tmp(PathBuf);
impl Tmp {
    fn new(name: &str) -> Self {
        let p = std::env::temp_dir().join(format!("dx-ffi-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&p);
        std::fs::create_dir_all(&p).unwrap();
        Self(p)
    }
    fn db(&self) -> CString {
        CString::new(self.0.join("t.dx").to_str().unwrap()).unwrap()
    }
}
impl Drop for Tmp {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn opts() -> DxOpenOptions {
    DxOpenOptions {
        create: 1,
        durability: 0,
        key_kind: DX_KEY_NONE,
        cache_pages: 0,
        checkpoint_frames: 0,
        key: std::ptr::null(),
        key_len: 0,
    }
}

fn open(path: &CString, o: &DxOpenOptions) -> Result<*mut DxDatabase, (i32, String)> {
    let mut db = std::ptr::null_mut();
    let rc = unsafe { dx_open(path.as_ptr(), o, &mut db) };
    if rc == DX_OK {
        Ok(db)
    } else {
        Err((rc, last_error()))
    }
}

fn last_error() -> String {
    let p = dx_last_error();
    if p.is_null() {
        String::new()
    } else {
        unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()
    }
}

fn name(b: &mut Vec<u8>, n: &str) {
    b.extend_from_slice(&(n.len() as u16).to_le_bytes());
    b.extend_from_slice(n.as_bytes());
}

fn op_open(b: &mut Vec<u8>, coll: &str, kind: u8) {
    b.push(DX_OP_OPEN_COLLECTION);
    name(b, coll);
    b.push(kind);
}

fn op_index(b: &mut Vec<u8>, coll: &str, id: u8, unique: bool) {
    b.push(DX_OP_CREATE_INDEX);
    name(b, coll);
    b.push(id);
    b.push(u8::from(unique));
}

fn op_put(b: &mut Vec<u8>, coll: &str, key: &[u8], value: &[u8], idx: &[(u8, &[u8])]) {
    b.push(DX_OP_PUT);
    name(b, coll);
    b.extend_from_slice(&(key.len() as u32).to_le_bytes());
    b.extend_from_slice(key);
    b.extend_from_slice(&(value.len() as u32).to_le_bytes());
    b.extend_from_slice(value);
    b.extend_from_slice(&(idx.len() as u16).to_le_bytes());
    for (id, k) in idx {
        b.push(*id);
        b.extend_from_slice(&(k.len() as u16).to_le_bytes());
        b.extend_from_slice(k);
    }
}

fn op_put_auto(b: &mut Vec<u8>, coll: &str, value: &[u8]) {
    b.push(DX_OP_PUT_AUTO);
    name(b, coll);
    b.extend_from_slice(&(value.len() as u32).to_le_bytes());
    b.extend_from_slice(value);
    b.extend_from_slice(&0u16.to_le_bytes());
}

fn results(ptr: *const u8, len: usize) -> Vec<u64> {
    let s = unsafe { std::slice::from_raw_parts(ptr, len) };
    s.as_chunks::<8>()
        .0
        .iter()
        .map(|c| u64::from_le_bytes(*c))
        .collect()
}

fn write_sync(db: *mut DxDatabase, ops: &[u8]) -> Result<Vec<u64>, (i32, String)> {
    unsafe {
        let mut txn = std::ptr::null_mut();
        assert_eq!(dx_txn_begin(db, 1, &mut txn), DX_OK);
        let (mut p, mut l) = (std::ptr::null(), 0usize);
        let rc = dx_write(txn, ops.as_ptr(), ops.len(), &mut p, &mut l);
        if rc != DX_OK {
            let e = (rc, last_error());
            dx_txn_abort(txn);
            return Err(e);
        }
        let r = results(p, l);
        assert_eq!(
            dx_txn_commit(txn, -1, std::ptr::null_mut()),
            DX_OK,
            "{}",
            last_error()
        );
        Ok(r)
    }
}

fn get(db: *mut DxDatabase, coll: &str, key: &[u8]) -> Option<Vec<u8>> {
    unsafe {
        let mut txn = std::ptr::null_mut();
        assert_eq!(dx_txn_begin(db, 0, &mut txn), DX_OK);
        let (mut p, mut l) = (std::ptr::null(), 0usize);
        let rc = dx_get(
            txn,
            coll.as_ptr(),
            coll.len(),
            key.as_ptr(),
            key.len(),
            &mut p,
            &mut l,
        );
        let r = match rc {
            DX_OK => Some(if l == 0 {
                Vec::new()
            } else {
                std::slice::from_raw_parts(p, l).to_vec()
            }),
            DX_NOT_FOUND => None,
            e => panic!("dx_get failed {e}: {}", last_error()),
        };
        dx_txn_abort(txn);
        r
    }
}

fn parse_scan(p: *const u8, l: usize) -> Vec<(Vec<u8>, Vec<u8>)> {
    let mut s = unsafe { std::slice::from_raw_parts(p, l) };
    let take = |s: &mut &[u8], n: usize| {
        let (a, b) = s.split_at(n);
        *s = b;
        a.to_vec()
    };
    let count = u32::from_le_bytes(take(&mut s, 4).try_into().unwrap());
    (0..count)
        .map(|_| {
            let kl = u32::from_le_bytes(take(&mut s, 4).try_into().unwrap()) as usize;
            let k = take(&mut s, kl);
            let vl = u32::from_le_bytes(take(&mut s, 4).try_into().unwrap()) as usize;
            (k, take(&mut s, vl))
        })
        .collect()
}

#[test]
fn sync_roundtrip_scan_and_errors() {
    let tmp = Tmp::new("sync");
    let db = open(&tmp.db(), &opts()).unwrap();

    let mut ops = Vec::new();
    op_open(&mut ops, "users", 1);
    op_index(&mut ops, "users", 1, true);
    for i in 0..100u32 {
        let email = format!("u{i:03}@x");
        op_put(
            &mut ops,
            "users",
            &u64::from(i).to_be_bytes(),
            format!("user {i}").as_bytes(),
            &[(1, email.as_bytes())],
        );
    }
    let r = write_sync(db, &ops).unwrap();
    assert_eq!(r.len(), 102);

    assert_eq!(get(db, "users", &7u64.to_be_bytes()).unwrap(), b"user 7");
    assert!(get(db, "users", &1000u64.to_be_bytes()).is_none());

    // Unique violation keeps the database unchanged and reports the code.
    let mut dup = Vec::new();
    op_put(
        &mut dup,
        "users",
        &500u64.to_be_bytes(),
        b"dup",
        &[(1, b"u001@x")],
    );
    let (code, msg) = write_sync(db, &dup).unwrap_err();
    assert_eq!(code, -16, "{msg}");
    assert!(get(db, "users", &500u64.to_be_bytes()).is_none());

    // Malformed batches are rejected, not trusted.
    let (code, _) = write_sync(db, &[DX_OP_PUT, 5, 0, b'u']).unwrap_err();
    assert_eq!(code, DX_ERR_FORMAT);

    unsafe {
        let mut txn = std::ptr::null_mut();
        assert_eq!(dx_txn_begin(db, 0, &mut txn), DX_OK);
        let lo = 10u64.to_be_bytes();
        let lower = DxBound {
            key: lo.as_ptr(),
            len: 8,
            kind: DX_BOUND_EXCLUDED,
        };
        let (mut p, mut l) = (std::ptr::null(), 0usize);
        let coll = "users";
        assert_eq!(
            dx_scan(
                txn,
                coll.as_ptr(),
                coll.len(),
                &lower,
                std::ptr::null(),
                0,
                2,
                3,
                &mut p,
                &mut l
            ),
            DX_OK
        );
        let rows = parse_scan(p, l);
        let ids: Vec<u64> = rows
            .iter()
            .map(|(k, _)| u64::from_be_bytes(k[..].try_into().unwrap()))
            .collect();
        assert_eq!(ids, vec![13, 14, 15]);

        let from = b"u050@x";
        let lower = DxBound {
            key: from.as_ptr(),
            len: from.len(),
            kind: DX_BOUND_INCLUDED,
        };
        assert_eq!(
            dx_index_scan(
                txn,
                coll.as_ptr(),
                coll.len(),
                1,
                std::ptr::null(),
                &lower,
                1,
                0,
                2,
                &mut p,
                &mut l
            ),
            DX_OK
        );
        let rows = parse_scan(p, l);
        assert_eq!(rows[0].0, b"u050@x");
        assert_eq!(rows[1].0, b"u049@x");
        assert_eq!(rows[0].1, 50u64.to_be_bytes());

        // Counting a range returns no entries, only how many there are.
        let mut n = 0u64;
        let count = |index: i32, lower: *const DxBound, upper: *const DxBound, n: &mut u64| {
            dx_count(txn, coll.as_ptr(), coll.len(), index, lower, upper, 0, n)
        };
        assert_eq!(count(-1, std::ptr::null(), std::ptr::null(), &mut n), DX_OK);
        assert_eq!(n, 100);
        let lo = 10u64.to_be_bytes();
        let after_10 = DxBound {
            key: lo.as_ptr(),
            len: 8,
            kind: DX_BOUND_EXCLUDED,
        };
        assert_eq!(count(-1, &after_10, std::ptr::null(), &mut n), DX_OK);
        assert_eq!(n, 89);
        assert_eq!(count(1, std::ptr::null(), &lower, &mut n), DX_OK);
        assert_eq!(n, 51, "u000@x ..= u050@x");
        assert_eq!(count(300, std::ptr::null(), std::ptr::null(), &mut n), -17);

        // Writes through a read transaction are refused.
        assert_eq!(
            dx_write(txn, ops.as_ptr(), ops.len(), &mut p, &mut l),
            DX_ERR_READ_ONLY
        );

        let mut info = DxCollectionInfo::default();
        let (mut ip, mut il) = (std::ptr::null(), 0usize);
        assert_eq!(
            dx_collection_info(txn, coll.as_ptr(), coll.len(), &mut info, &mut ip, &mut il),
            DX_OK
        );
        assert_eq!((info.kind, info.count, info.index_count), (1, 100, 1));
        assert_eq!(std::slice::from_raw_parts(ip, il), &[1, 1]);
        dx_txn_abort(txn);

        let mut rep = DxIntegrity::default();
        assert_eq!(dx_check_integrity(db, &mut rep), DX_OK, "{}", last_error());
        assert_eq!(rep.records, 100);
        dx_close(db);
    }
}

#[test]
fn same_path_shares_one_engine_and_checks_the_key() {
    let tmp = Tmp::new("registry");
    let key = [5u8; 32];
    let o = DxOpenOptions {
        key_kind: DX_KEY_RAW,
        key: key.as_ptr(),
        key_len: 32,
        ..opts()
    };
    let a = open(&tmp.db(), &o).unwrap();
    let b = open(&tmp.db(), &o).unwrap();

    let mut ops = Vec::new();
    op_open(&mut ops, "kv", 2);
    op_put(&mut ops, "kv", b"k", b"v", &[]);
    write_sync(a, &ops).unwrap();
    assert_eq!(get(b, "kv", b"k").unwrap(), b"v");

    let wrong = [6u8; 32];
    let bad = DxOpenOptions {
        key: wrong.as_ptr(),
        ..o
    };
    let (code, _) = open(&tmp.db(), &bad).unwrap_err();
    assert_eq!(code, data_x_engine::DxError::WrongKey.code());
    let (code, _) = open(&tmp.db(), &opts()).unwrap_err();
    assert_eq!(code, data_x_engine::DxError::WrongKey.code());

    unsafe {
        dx_close(a);
        dx_close(b);
    }
    // Fully closed now: reopening goes through the engine again (and its key check).
    let (code, _) = open(&tmp.db(), &bad).unwrap_err();
    assert_eq!(code, data_x_engine::DxError::WrongKey.code());
    let c = open(&tmp.db(), &o).unwrap();
    assert_eq!(get(c, "kv", b"k").unwrap(), b"v");
    unsafe { dx_close(c) };
}

type Done = (i64, i32, Vec<u8>);
static SINK: Mutex<Option<Sender<Done>>> = Mutex::new(None);

extern "C" fn on_done(id: i64, status: i32, ptr: *mut u8, len: usize, _base: u64, _txn: u64) {
    let data = if len == 0 {
        Vec::new()
    } else {
        unsafe { std::slice::from_raw_parts(ptr, len) }.to_vec()
    };
    unsafe { dx_free(ptr, len) };
    if let Some(tx) = SINK.lock().unwrap().as_ref() {
        tx.send((id, status, data)).unwrap();
    }
}

#[test]
fn async_writes_group_commit() {
    let tmp = Tmp::new("async");
    let (tx, rx) = channel();
    *SINK.lock().unwrap() = Some(tx);
    let db = open(&tmp.db(), &opts()).unwrap();

    let mut setup = Vec::new();
    op_open(&mut setup, "items", 1);
    write_sync(db, &setup).unwrap();

    const N: i64 = 500;
    for i in 0..N {
        let mut ops = Vec::new();
        op_put_auto(&mut ops, "items", format!("item {i}").as_bytes());
        assert_eq!(
            unsafe { dx_write_async(db, ops.as_ptr(), ops.len(), 0, i, Some(on_done)) },
            DX_OK
        );
    }
    // One failing batch among them must not affect the others.
    let mut bad = Vec::new();
    op_put_auto(&mut bad, "missing", b"x");
    assert_eq!(
        unsafe { dx_write_async(db, bad.as_ptr(), bad.len(), 0, -1, Some(on_done)) },
        DX_OK
    );

    let mut ids = Vec::new();
    let mut failed = 0;
    for _ in 0..=N {
        let (id, status, data) = rx.recv().unwrap();
        if id == -1 {
            assert_ne!(status, DX_OK);
            assert!(String::from_utf8(data).unwrap().contains("missing"));
            failed += 1;
        } else {
            assert_eq!(status, DX_OK);
            ids.push(results(data.as_ptr(), data.len())[0]);
        }
    }
    assert_eq!(failed, 1);
    ids.sort_unstable();
    assert_eq!(ids, (1..=N as u64).collect::<Vec<_>>());

    let mut stats = DxStats::default();
    unsafe { assert_eq!(dx_stats(db, &mut stats), DX_OK) };
    assert!(stats.txn_id >= N as u64);
    // Batches run in submission order, so id N belongs to the last batch.
    assert_eq!(
        get(db, "items", &(N as u64).to_be_bytes()).unwrap(),
        format!("item {}", N - 1).into_bytes()
    );
    unsafe { dx_close(db) };
}

static SYNC_SINK: Mutex<Option<Sender<i32>>> = Mutex::new(None);

extern "C" fn on_sync_done(_id: i64, status: i32, ptr: *mut u8, len: usize, _base: u64, _txn: u64) {
    unsafe { dx_free(ptr, len) };
    if let Some(tx) = SYNC_SINK.lock().unwrap().as_ref() {
        tx.send(status).unwrap();
    }
}

#[test]
fn a_batch_can_ask_for_an_fsync() {
    let (tx, rx) = channel();
    *SYNC_SINK.lock().unwrap() = Some(tx);
    // (database durability, fsyncs of a batch without and with `sync`)
    for (durability, plain) in [(0, 0), (1, 1)] {
        let tmp = Tmp::new(&format!("batch_sync_{durability}"));
        let mut o = opts();
        o.durability = durability;
        let db = open(&tmp.db(), &o).unwrap();
        let mut setup = Vec::new();
        op_open(&mut setup, "items", 1);
        write_sync(db, &setup).unwrap();

        let syncs = || {
            let mut n = 0;
            assert_eq!(unsafe { dx_wal_syncs(db, &mut n) }, DX_OK);
            n
        };
        let run = |ops: &[u8], sync: u8| {
            let before = syncs();
            let rc =
                unsafe { dx_write_async(db, ops.as_ptr(), ops.len(), sync, 0, Some(on_sync_done)) };
            assert_eq!(rc, DX_OK);
            let status = rx.recv().unwrap();
            (status, syncs() - before)
        };
        let mut put = Vec::new();
        op_put_auto(&mut put, "items", b"x");
        assert_eq!(run(&put, 0), (DX_OK, plain));
        assert_eq!(run(&put, 1), (DX_OK, 1));
        assert_eq!(run(&[], 1), (DX_OK, 1), "only the fsync");
        let mut bad = Vec::new();
        op_put_auto(&mut bad, "missing", b"x");
        let (status, n) = run(&bad, 1);
        assert_ne!(status, DX_OK);
        assert_eq!(n, 0, "nothing was committed");
        unsafe { dx_close(db) };
    }
}

#[test]
fn null_and_invalid_arguments() {
    unsafe {
        let mut db = std::ptr::null_mut();
        assert_eq!(dx_open(std::ptr::null(), &opts(), &mut db), DX_ERR_NULL);
        let mut txn = std::ptr::null_mut();
        assert_eq!(dx_txn_begin(std::ptr::null_mut(), 0, &mut txn), DX_ERR_NULL);
        assert!(!last_error().is_empty());
        dx_close(std::ptr::null_mut());
        dx_txn_abort(std::ptr::null_mut());
        dx_free(std::ptr::null_mut(), 0);
    }
    assert!(
        !unsafe { CStr::from_ptr(dx_version()) }
            .to_bytes()
            .is_empty()
    );
}

static ORDER_DONE: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

extern "C" fn on_order_done(
    _id: i64,
    status: i32,
    ptr: *mut u8,
    len: usize,
    _base: u64,
    _txn: u64,
) {
    assert_eq!(status, DX_OK);
    unsafe { dx_free(ptr, len) };
    ORDER_DONE.fetch_add(1, std::sync::atomic::Ordering::SeqCst);
}

#[test]
fn sync_write_waits_for_earlier_async_batches() {
    let tmp = Tmp::new("order");
    let db = open(&tmp.db(), &opts()).unwrap();
    let mut setup = Vec::new();
    op_open(&mut setup, "kv", 2);
    write_sync(db, &setup).unwrap();

    const N: usize = 200;
    for i in 0..N {
        let mut ops = Vec::new();
        op_put(&mut ops, "kv", b"k", format!("async {i}").as_bytes(), &[]);
        assert_eq!(
            unsafe {
                dx_write_async(
                    db,
                    ops.as_ptr(),
                    ops.len(),
                    0,
                    i as i64,
                    Some(on_order_done),
                )
            },
            DX_OK
        );
    }
    // Issued after every async batch: must commit last.
    let mut ops = Vec::new();
    op_put(&mut ops, "kv", b"k", b"sync", &[]);
    write_sync(db, &ops).unwrap();
    assert_eq!(get(db, "kv", b"k").unwrap(), b"sync");
    while ORDER_DONE.load(std::sync::atomic::Ordering::SeqCst) < N {
        std::thread::yield_now();
    }
    assert_eq!(get(db, "kv", b"k").unwrap(), b"sync");
    unsafe { dx_close(db) };
}

#[test]
fn backup_replace_set_aside_and_repair() {
    let tmp = Tmp::new("backup");
    let path = |n: &str| CString::new(tmp.0.join(n).to_str().unwrap()).unwrap();
    let (main, copy, new, kept) = (tmp.db(), path("copy.dx"), path("new.dx"), path("kept.dx"));
    let o = opts();
    let db = open(&main, &o).unwrap();
    let mut ops = Vec::new();
    op_open(&mut ops, "items", 1);
    op_put_auto(&mut ops, "items", b"one");
    op_put_auto(&mut ops, "items", b"two");
    write_sync(db, &ops).unwrap();
    unsafe {
        // A second handle keeps the engine alive after the first one is closed.
        let mut other = std::ptr::null_mut();
        assert_eq!(dx_clone(db, &mut other), DX_OK);
        dx_close(db);
        assert_eq!(dx_backup(other, copy.as_ptr()), DX_OK);
        assert_eq!(dx_backup(other, main.as_ptr()), -5, "itself");
        assert_eq!(
            dx_replace(main.as_ptr(), copy.as_ptr(), &o, std::ptr::null()),
            -5,
            "still open"
        );
        assert_eq!(dx_set_aside(main.as_ptr(), kept.as_ptr()), -5);
        dx_close(other);

        let (mut out, mut len) = (std::ptr::null_mut(), 0);
        assert_eq!(
            dx_repair(main.as_ptr(), new.as_ptr(), &o, &mut out, &mut len),
            DX_OK
        );
        let mut expected = vec![0u8, 1, 0, 0, 0, 1];
        expected.extend_from_slice(&2u64.to_le_bytes());
        expected.extend_from_slice(&0u64.to_le_bytes());
        expected.extend_from_slice(&5u32.to_le_bytes());
        expected.extend_from_slice(b"items");
        assert_eq!(std::slice::from_raw_parts(out, len), expected);
        dx_free(out, len);

        assert_eq!(
            dx_replace(main.as_ptr(), new.as_ptr(), &o, kept.as_ptr()),
            DX_OK
        );
        for file in [&main, &kept, &copy] {
            let db = open(file, &o).unwrap();
            assert_eq!(get(db, "items", &2u64.to_be_bytes()).unwrap(), b"two");
            dx_close(db);
        }
        assert_ne!(dx_set_aside(main.as_ptr(), kept.as_ptr()), DX_OK, "taken");
        assert_eq!(dx_set_aside(main.as_ptr(), new.as_ptr()), DX_OK);
        assert!(!tmp.0.join("t.dx").exists() && tmp.0.join("new.dx").exists());

        let null = std::ptr::null();
        assert_eq!(dx_backup(std::ptr::null_mut(), copy.as_ptr()), DX_ERR_NULL);
        assert_eq!(dx_replace(null, copy.as_ptr(), &o, null), DX_ERR_NULL);
        assert_eq!(dx_set_aside(main.as_ptr(), null), DX_ERR_NULL);
        assert_eq!(
            dx_repair(
                main.as_ptr(),
                new.as_ptr(),
                &o,
                std::ptr::null_mut(),
                &mut len
            ),
            DX_ERR_NULL
        );
    }
}
