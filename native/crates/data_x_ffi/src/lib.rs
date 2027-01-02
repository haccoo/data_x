//! C ABI for the data_x engine. See `native/include/data_x.h` (generated) for the
//! contract; Dart binds to it with ffigen.
//!
//! Conventions
//! * Every function returns an `int32_t` status: `DX_OK` (0), `DX_NOT_FOUND` (1) or a
//!   negative error code. `dx_last_error()` returns the message of the last failure
//!   on the calling thread; read it right after the failing call.
//! * Pointers written to `out_ptr`/`out_len` by read functions are **borrowed** from
//!   the transaction and stay valid until the next call on that transaction.
//! * Buffers passed to a `DxWriteCallback` are **owned** by the caller of the callback
//!   and must be released with `dx_free`.
//! * No function panics across the boundary: panics become `DX_ERR_PANIC`.
//!
//! Packed formats (all integers little-endian):
//! * index keys:   repeated `id u8 | len u16 | key`
//! * scan result:  `count u32` then repeated `klen u32 | key | vlen u32 | value`
//! * get_many in:  repeated `klen u32 | key`;  out: `count u32` then repeated
//!   `vlen u32 | value` with `vlen == u32::MAX` for a missing key
//! * write ops:    see [`ops`]; the result holds one `u64` per op.

#![allow(clippy::missing_safety_doc)]

mod ops;
mod writer;

use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::ffi::{CStr, CString, c_char};
use std::ops::Bound;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::path::{Path, PathBuf};
use std::sync::{Arc, LazyLock, Mutex, Weak};

use data_x_engine::{
    CollectionInfo, CollectionKind, Database, Durability, DxError, EncryptionKey, Options, ReadOps,
    ReadTxn, WriteTxn,
};

pub use ops::*;
use writer::AsyncWriter;

// ---------------------------------------------------------------------------------
// Status codes (engine errors keep their `DxError::code()`, -1 ..= -20)
// ---------------------------------------------------------------------------------

pub const DX_OK: i32 = 0;
pub const DX_NOT_FOUND: i32 = 1;
/// `dx_write_now` did nothing: running the batch here could have blocked.
pub const DX_BUSY: i32 = 2;
pub const DX_ERR_PANIC: i32 = -100;
pub const DX_ERR_NULL: i32 = -101;
pub const DX_ERR_UTF8: i32 = -102;
pub const DX_ERR_READ_ONLY: i32 = -103;
pub const DX_ERR_FORMAT: i32 = -104;

pub const DX_KEY_NONE: u8 = 0;
pub const DX_KEY_RAW: u8 = 1;
pub const DX_KEY_PASSPHRASE: u8 = 2;

pub const DX_BOUND_UNBOUNDED: u8 = 0;
pub const DX_BOUND_INCLUDED: u8 = 1;
pub const DX_BOUND_EXCLUDED: u8 = 2;

pub(crate) struct FfiError {
    pub code: i32,
    pub msg: String,
}

impl FfiError {
    pub fn new(code: i32, msg: impl Into<String>) -> Self {
        Self {
            code,
            msg: msg.into(),
        }
    }
}

impl From<DxError> for FfiError {
    fn from(e: DxError) -> Self {
        Self {
            code: e.code(),
            msg: e.to_string(),
        }
    }
}

pub(crate) type FfiResult<T> = Result<T, FfiError>;

thread_local! {
    static LAST_ERROR: RefCell<Option<CString>> = const { RefCell::new(None) };
}

fn set_error(msg: &str) {
    let c = CString::new(msg.replace('\0', " ")).unwrap_or_default();
    LAST_ERROR.with(|e| *e.borrow_mut() = Some(c));
}

fn guard(f: impl FnOnce() -> FfiResult<i32>) -> i32 {
    match catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(code)) => code,
        Ok(Err(e)) => {
            set_error(&e.msg);
            e.code
        }
        Err(payload) => {
            let msg = payload
                .downcast_ref::<&str>()
                .map(|s| (*s).to_string())
                .or_else(|| payload.downcast_ref::<String>().cloned())
                .unwrap_or_else(|| "unknown panic".into());
            set_error(&format!("internal panic: {msg}"));
            DX_ERR_PANIC
        }
    }
}

/// Message of the last failed call on this thread, or NULL. Valid until the next
/// failing call on the same thread.
#[unsafe(no_mangle)]
pub extern "C" fn dx_last_error() -> *const c_char {
    LAST_ERROR.with(|e| e.borrow().as_ref().map_or(std::ptr::null(), |c| c.as_ptr()))
}

/// Engine version as a NUL-terminated string.
#[unsafe(no_mangle)]
pub extern "C" fn dx_version() -> *const c_char {
    static VERSION: &str = concat!(env!("CARGO_PKG_VERSION"), "\0");
    VERSION.as_ptr().cast()
}

// ---------------------------------------------------------------------------------
// Raw pointer helpers
// ---------------------------------------------------------------------------------

/// SAFETY: caller guarantees `ptr` points to `len` readable bytes (or `len == 0`).
pub(crate) unsafe fn bytes<'a>(ptr: *const u8, len: usize) -> FfiResult<&'a [u8]> {
    if len == 0 {
        return Ok(&[]);
    }
    if ptr.is_null() {
        return Err(FfiError::new(
            DX_ERR_NULL,
            "null pointer with non-zero length",
        ));
    }
    // SAFETY: checked non-null; length guaranteed by the caller.
    Ok(unsafe { std::slice::from_raw_parts(ptr, len) })
}

pub(crate) unsafe fn utf8<'a>(ptr: *const u8, len: usize) -> FfiResult<&'a str> {
    // SAFETY: forwarded caller guarantee.
    let b = unsafe { bytes(ptr, len) }?;
    std::str::from_utf8(b).map_err(|_| FfiError::new(DX_ERR_UTF8, "string is not valid UTF-8"))
}

unsafe fn handle<'a, T>(ptr: *mut T) -> FfiResult<&'a mut T> {
    // SAFETY: handles are created by Box::into_raw in this crate; the caller passes
    // back a live handle and never uses it from two threads at once.
    unsafe { ptr.as_mut() }.ok_or_else(|| FfiError::new(DX_ERR_NULL, "null handle"))
}

fn write_out(out_ptr: *mut *const u8, out_len: *mut usize, data: &[u8]) -> FfiResult<()> {
    if out_ptr.is_null() || out_len.is_null() {
        return Err(FfiError::new(DX_ERR_NULL, "null output pointer"));
    }
    // SAFETY: checked non-null; the caller provides writable out-params.
    unsafe {
        *out_ptr = if data.is_empty() {
            std::ptr::null()
        } else {
            data.as_ptr()
        };
        *out_len = data.len();
    }
    Ok(())
}

fn write_val<T>(out: *mut T, v: T) -> FfiResult<()> {
    if out.is_null() {
        return Err(FfiError::new(DX_ERR_NULL, "null output pointer"));
    }
    // SAFETY: checked non-null; the caller provides a writable out-param.
    unsafe { out.write(v) };
    Ok(())
}

// ---------------------------------------------------------------------------------
// Database
// ---------------------------------------------------------------------------------

#[repr(C)]
pub struct DxOpenOptions {
    /// Create the file when missing (0/1).
    pub create: u8,
    /// 0 = normal (fsync at checkpoints, default), 1 = full (fsync every commit, slow).
    pub durability: u8,
    /// One of `DX_KEY_*`.
    pub key_kind: u8,
    /// Page cache size in pages (16 KiB each); 0 = default (1024).
    pub cache_pages: u32,
    /// WAL frames before an automatic checkpoint; 0 = default (2000).
    pub checkpoint_frames: u64,
    /// Raw key (exactly 32 bytes) or passphrase bytes.
    pub key: *const u8,
    pub key_len: usize,
}

pub(crate) struct DbHandle {
    pub db: Database,
    key_material: Option<Vec<u8>>,
    writer: Mutex<Option<AsyncWriter>>,
}

impl Drop for DbHandle {
    fn drop(&mut self) {
        if let Some(k) = self.key_material.as_mut() {
            k.fill(0);
        }
        if let Ok(mut w) = self.writer.lock()
            && let Some(writer) = w.take()
        {
            writer.shutdown();
        }
    }
}

/// One per `dx_open` call; several may share a [`DbHandle`] (e.g. one per isolate).
pub struct DxDatabase {
    handle: Arc<DbHandle>,
    /// Borrowed result of the last `dx_write_now`.
    out: Vec<u8>,
}

static REGISTRY: LazyLock<Mutex<HashMap<PathBuf, Weak<DbHandle>>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

fn canonical(path: &Path) -> PathBuf {
    if let Ok(p) = std::fs::canonicalize(path) {
        return p;
    }
    match (path.parent(), path.file_name()) {
        (Some(dir), Some(name)) => {
            let dir = if dir.as_os_str().is_empty() {
                Path::new(".")
            } else {
                dir
            };
            std::fs::canonicalize(dir)
                .map(|d| d.join(name))
                .unwrap_or_else(|_| path.to_path_buf())
        }
        _ => path.to_path_buf(),
    }
}

/// SAFETY: `path` is null or a NUL-terminated string.
unsafe fn path_of(path: *const c_char) -> FfiResult<PathBuf> {
    if path.is_null() {
        return Err(FfiError::new(DX_ERR_NULL, "null path"));
    }
    // SAFETY: checked non-null; NUL-terminated by the caller.
    let path = unsafe { CStr::from_ptr(path) };
    path.to_str()
        .map(PathBuf::from)
        .map_err(|_| FfiError::new(DX_ERR_UTF8, "path is not UTF-8"))
}

/// The key in `o`. SAFETY: key/key_len describe readable memory.
unsafe fn key_of(o: &DxOpenOptions) -> FfiResult<Option<EncryptionKey>> {
    // SAFETY: forwarded caller guarantee.
    let key = unsafe { bytes(o.key, o.key_len) }?;
    Ok(match o.key_kind {
        DX_KEY_NONE => None,
        DX_KEY_RAW => {
            let raw: [u8; 32] = key.try_into().map_err(|_| {
                FfiError::from(DxError::InvalidArgument("raw keys must be 32 bytes".into()))
            })?;
            Some(EncryptionKey::Raw(raw))
        }
        DX_KEY_PASSPHRASE => Some(EncryptionKey::Passphrase(key.to_vec())),
        k => return Err(DxError::InvalidArgument(format!("unknown key kind {k}")).into()),
    })
}

/// Opens (or creates) a database. Opening the same path again in this process
/// returns another handle to the same engine instance; the key must match.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_open(
    path: *const c_char,
    options: *const DxOpenOptions,
    out: *mut *mut DxDatabase,
) -> i32 {
    guard(|| {
        if path.is_null() || options.is_null() || out.is_null() {
            return Err(FfiError::new(DX_ERR_NULL, "null argument"));
        }
        // SAFETY: checked non-null; caller passes a NUL-terminated string and options.
        let (path, o) = unsafe { (path_of(path)?, &*options) };
        // SAFETY: forwarded caller guarantee.
        let key = unsafe { key_of(o) }?;
        // SAFETY: caller guarantees key/key_len describe readable memory.
        let key_bytes = unsafe { bytes(o.key, o.key_len) }?;
        let mut material = key.as_ref().map(|_| {
            let mut m = vec![o.key_kind];
            m.extend_from_slice(key_bytes);
            m
        });

        let canon = canonical(&path);
        let mut registry = REGISTRY
            .lock()
            .map_err(|_| FfiError::new(DX_ERR_PANIC, "registry poisoned"))?;
        registry.retain(|_, w| w.strong_count() > 0);
        if let Some(existing) = registry.get(&canon).and_then(Weak::upgrade) {
            if existing.key_material != material {
                if let Some(m) = material.as_mut() {
                    m.fill(0);
                }
                return Err(DxError::WrongKey.into());
            }
            write_val(
                out,
                Box::into_raw(Box::new(DxDatabase {
                    handle: existing,
                    out: Vec::new(),
                })),
            )?;
            return Ok(DX_OK);
        }

        let options = Options {
            create: o.create != 0,
            durability: if o.durability == 1 {
                Durability::Full
            } else {
                Durability::Normal
            },
            cache_pages: if o.cache_pages == 0 {
                1024
            } else {
                o.cache_pages as usize
            },
            checkpoint_frames: if o.checkpoint_frames == 0 {
                Options::default().checkpoint_frames
            } else {
                o.checkpoint_frames
            },
            key,
        };
        let db = Database::open(&path, options)?;
        let handle = Arc::new(DbHandle {
            db,
            key_material: material,
            writer: Mutex::new(None),
        });
        registry.insert(canonical(&path), Arc::downgrade(&handle));
        write_val(
            out,
            Box::into_raw(Box::new(DxDatabase {
                handle,
                out: Vec::new(),
            })),
        )?;
        Ok(DX_OK)
    })
}

/// Releases a handle. The engine closes (checkpointing the WAL) when the last
/// handle and the last transaction are gone. Pending async writes finish first.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_close(db: *mut DxDatabase) {
    let _ = guard(|| {
        if !db.is_null() {
            // SAFETY: the handle came from dx_open and is not used after this call.
            drop(unsafe { Box::from_raw(db) });
        }
        Ok(DX_OK)
    });
}

#[repr(C)]
#[derive(Default)]
pub struct DxStats {
    pub page_count: u32,
    pub free_pages: u32,
    pub wal_frames: u64,
    pub cached_pages: u64,
    pub txn_id: u64,
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_stats(db: *mut DxDatabase, out: *mut DxStats) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_open.
        let db = unsafe { handle(db) }?;
        let s = db.handle.db.stats()?;
        write_val(
            out,
            DxStats {
                page_count: s.page_count,
                free_pages: s.free_pages,
                wal_frames: s.wal_frames,
                cached_pages: s.cached_pages as u64,
                txn_id: s.txn_id,
            },
        )?;
        Ok(DX_OK)
    })
}

/// Copies the WAL into the main file and cuts the WAL to its header. With `wait == 0` it never waits for
/// readers or a writer: `out_done` is then 0 and the engine does it once they are done.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_checkpoint(db: *mut DxDatabase, wait: u8, out_done: *mut u8) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_open.
        let db = unsafe { handle(db) }?;
        let done = db.handle.db.checkpoint(wait != 0)?;
        if !out_done.is_null() {
            write_val(out_done, u8::from(done))?;
        }
        Ok(DX_OK)
    })
}

/// What opening had to do about a WAL with damage in it, for the first caller only. `*out` (release with
/// `dx_free`) holds `u64 commits lost at least | path of the copy of the files from before (UTF-8, empty when
/// nothing was lost)`; `*out_len` is 0 when there is nothing to tell.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_take_wal_recovery(
    db: *mut DxDatabase,
    out: *mut *mut u8,
    out_len: *mut usize,
) -> i32 {
    guard(|| {
        if out.is_null() || out_len.is_null() {
            return Err(FfiError::new(DX_ERR_NULL, "null output pointer"));
        }
        // SAFETY: live handle from dx_open.
        let db = unsafe { handle(db) }?;
        write_val(out, std::ptr::null_mut())?;
        write_val(out_len, 0)?;
        if let Some(r) = db.handle.db.take_wal_recovery()? {
            let mut b = r.lost_commits.to_le_bytes().to_vec();
            if let Some(path) = &r.original {
                b.extend_from_slice(path.to_string_lossy().as_bytes());
            }
            write_val(out_len, b.len())?;
            write_val(out, Box::into_raw(b.into_boxed_slice()).cast::<u8>())?;
        }
        Ok(DX_OK)
    })
}

/// Forces committed data to stable storage.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_sync(db: *mut DxDatabase) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_open.
        unsafe { handle(db) }?.handle.db.sync()?;
        Ok(DX_OK)
    })
}

/// Reports how often the WAL was fsynced since the database was opened
/// (diagnostics: tests check that durable writes really reach the disk).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_wal_syncs(db: *mut DxDatabase, out: *mut u64) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_open; `out` is null or valid for a write.
        let (db, out) = unsafe { (handle(db)?, out.as_mut()) };
        *out.ok_or_else(|| FfiError::new(DX_ERR_NULL, "null out"))? = db.handle.db.wal_syncs();
        Ok(DX_OK)
    })
}

/// Drops cached pages (call on OS memory warnings).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_release_memory(db: *mut DxDatabase) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_open.
        unsafe { handle(db) }?.handle.db.release_memory()?;
        Ok(DX_OK)
    })
}

#[repr(C)]
#[derive(Default)]
pub struct DxCompaction {
    pub pages_before: u32,
    pub pages_after: u32,
}

/// Shrinks the file to the pages in use. Blocks: first until async batches
/// already queued on this handle have committed, then for the writer slot, and
/// at the end until active readers (of any handle) have finished.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_compact(db: *mut DxDatabase, out: *mut DxCompaction) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_open.
        let db = unsafe { handle(db) }?;
        let inflight = db
            .handle
            .writer
            .lock()
            .map_err(|_| FfiError::new(DX_ERR_PANIC, "writer lock poisoned"))?
            .as_ref()
            .map(AsyncWriter::inflight);
        if let Some(i) = inflight {
            i.wait_idle();
        }
        let c = db.handle.db.compact()?;
        if !out.is_null() {
            write_val(
                out,
                DxCompaction {
                    pages_before: c.pages_before,
                    pages_after: c.pages_after,
                },
            )?;
        }
        Ok(DX_OK)
    })
}

/// Returns another handle to the engine of `db`, for use on another thread; close
/// it like any other. The engine stays open until every handle is closed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_clone(db: *mut DxDatabase, out: *mut *mut DxDatabase) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_open.
        let db = unsafe { handle(db) }?;
        if out.is_null() {
            return Err(FfiError::new(DX_ERR_NULL, "null output pointer"));
        }
        let clone = DxDatabase {
            handle: Arc::clone(&db.handle),
            out: Vec::new(),
        };
        write_val(out, Box::into_raw(Box::new(clone)))?;
        Ok(DX_OK)
    })
}

/// Writes everything committed (including async batches already queued) to `target`
/// as one database file, encrypted with the same key. Blocks this thread only:
/// readers and writers carry on.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_backup(db: *mut DxDatabase, target: *const c_char) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_open and a NUL-terminated string.
        let (db, target) = unsafe { (handle(db)?, path_of(target)?) };
        let inflight = db
            .handle
            .writer
            .lock()
            .map_err(|_| FfiError::new(DX_ERR_PANIC, "writer lock poisoned"))?
            .as_ref()
            .map(AsyncWriter::inflight);
        if let Some(i) = inflight {
            i.wait_idle();
        }
        db.handle.db.backup(target)?;
        Ok(DX_OK)
    })
}

/// Puts the closed database file `source` in the place of the closed database
/// `path` in one step; `source` is gone afterwards. Only the key of `options` is
/// used: the one `source` is encrypted with. With `keep` (may be NULL) the old
/// files stay under that name. Fails with -5 while `path` is open anywhere.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_replace(
    path: *const c_char,
    source: *const c_char,
    options: *const DxOpenOptions,
    keep: *const c_char,
) -> i32 {
    guard(|| {
        // SAFETY: the caller passes NUL-terminated strings and valid options.
        let (path, source, o) = unsafe { (path_of(path)?, path_of(source)?, options.as_ref()) };
        let o = o.ok_or_else(|| FfiError::new(DX_ERR_NULL, "null options"))?;
        // SAFETY: forwarded caller guarantees.
        let key = unsafe { key_of(o) }?;
        let keep = if keep.is_null() {
            None
        } else {
            // SAFETY: checked non-null; NUL-terminated by the caller.
            Some(unsafe { path_of(keep) }?)
        };
        let _registry = no_opening()?;
        data_x_engine::replace(path, source, key.as_ref(), keep.as_deref())?;
        Ok(DX_OK)
    })
}

/// Renames the closed database `path` and its WAL to `target`, which must not
/// exist. Works for damaged files. Fails with -5 while `path` is open anywhere.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_set_aside(path: *const c_char, target: *const c_char) -> i32 {
    guard(|| {
        // SAFETY: the caller passes NUL-terminated strings.
        let (path, target) = unsafe { (path_of(path)?, path_of(target)?) };
        let _registry = no_opening()?;
        data_x_engine::set_aside(path, target)?;
        Ok(DX_OK)
    })
}

/// Holds the registry, so that no database is opened in this process while files
/// are swapped (an open in between would keep serving the old file).
fn no_opening() -> FfiResult<std::sync::MutexGuard<'static, HashMap<PathBuf, Weak<DbHandle>>>> {
    REGISTRY
        .lock()
        .map_err(|_| FfiError::new(DX_ERR_PANIC, "registry poisoned"))
}

/// Writes every readable record of the closed, damaged database `path` into a new
/// database `target`, encrypted with the same key (from `options`). Collections get
/// no indexes: create and backfill them. The damaged files are only read. `*out`
/// (release with `dx_free`) holds
/// `u8 collections missing | u32 n | n * (u8 kind | u64 recovered | u64 lost | u32 len | name)`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_repair(
    path: *const c_char,
    target: *const c_char,
    options: *const DxOpenOptions,
    out: *mut *mut u8,
    out_len: *mut usize,
) -> i32 {
    guard(|| {
        if out.is_null() || out_len.is_null() {
            return Err(FfiError::new(DX_ERR_NULL, "null output pointer"));
        }
        // SAFETY: the caller passes NUL-terminated strings and valid options.
        let (path, target, o) = unsafe { (path_of(path)?, path_of(target)?, options.as_ref()) };
        let o = o.ok_or_else(|| FfiError::new(DX_ERR_NULL, "null options"))?;
        // SAFETY: forwarded caller guarantees.
        let key = unsafe { key_of(o) }?;
        let report = data_x_engine::repair(path, target, key.as_ref())?;
        let mut b = vec![u8::from(report.collections_missing)];
        b.extend_from_slice(&(report.collections.len() as u32).to_le_bytes());
        for c in &report.collections {
            b.push(c.kind as u8);
            b.extend_from_slice(&c.recovered.to_le_bytes());
            b.extend_from_slice(&c.lost.to_le_bytes());
            b.extend_from_slice(&(c.name.len() as u32).to_le_bytes());
            b.extend_from_slice(c.name.as_bytes());
        }
        write_val(out_len, b.len())?;
        write_val(out, Box::into_raw(b.into_boxed_slice()).cast::<u8>())?;
        Ok(DX_OK)
    })
}

#[repr(C)]
#[derive(Default)]
pub struct DxIntegrity {
    pub pages: u32,
    pub tree_pages: u32,
    pub overflow_pages: u32,
    pub free_pages: u32,
    pub collections: u64,
    pub records: u64,
}

/// Verifies every page of the current snapshot (expensive).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_check_integrity(db: *mut DxDatabase, out: *mut DxIntegrity) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_open.
        let db = unsafe { handle(db) }?;
        let r = db.handle.db.begin_read()?.check_integrity()?;
        write_val(
            out,
            DxIntegrity {
                pages: r.pages,
                tree_pages: r.tree_pages,
                overflow_pages: r.overflow_pages,
                free_pages: r.free_pages,
                collections: r.collections as u64,
                records: r.records,
            },
        )?;
        Ok(DX_OK)
    })
}

// ---------------------------------------------------------------------------------
// Transactions
// ---------------------------------------------------------------------------------

pub(crate) enum TxnKind {
    Read(ReadTxn),
    // Boxed: a write transaction is much larger than a read one.
    Write(Box<WriteTxn>),
}

pub struct DxTxn {
    kind: TxnKind,
    /// Borrowed results handed to the caller.
    out: Vec<u8>,
    scratch: Vec<u8>,
}

impl DxTxn {
    fn reader(&self) -> &dyn ReadOpsDyn {
        match &self.kind {
            TxnKind::Read(r) => r,
            TxnKind::Write(w) => w.as_ref(),
        }
    }

    fn writer(&mut self) -> FfiResult<&mut WriteTxn> {
        match &mut self.kind {
            TxnKind::Write(w) => Ok(w.as_mut()),
            TxnKind::Read(_) => Err(FfiError::new(
                DX_ERR_READ_ONLY,
                "operation requires a write transaction",
            )),
        }
    }
}

/// Scan visitor: `(key, value) -> keep going`.
pub(crate) type Visit<'a> = dyn FnMut(&[u8], &[u8]) -> data_x_engine::Result<bool> + 'a;

/// Object-safe subset of [`ReadOps`] used by the FFI layer.
pub(crate) trait ReadOpsDyn {
    fn get_dyn(&self, coll: &str, key: &[u8], out: &mut Vec<u8>) -> data_x_engine::Result<bool>;
    fn info_dyn(&self, coll: &str) -> data_x_engine::Result<Option<CollectionInfo>>;
    fn infos_dyn(&self) -> data_x_engine::Result<Vec<CollectionInfo>>;
    fn scan_dyn(
        &self,
        coll: &str,
        index: Option<u8>,
        lower: Bound<&[u8]>,
        upper: Bound<&[u8]>,
        reverse: bool,
        f: &mut Visit<'_>,
    ) -> data_x_engine::Result<()>;
}

impl<T: ReadOps> ReadOpsDyn for T {
    fn get_dyn(&self, coll: &str, key: &[u8], out: &mut Vec<u8>) -> data_x_engine::Result<bool> {
        self.get(coll, key, out)
    }
    fn info_dyn(&self, coll: &str) -> data_x_engine::Result<Option<CollectionInfo>> {
        self.collection(coll)
    }
    fn infos_dyn(&self) -> data_x_engine::Result<Vec<CollectionInfo>> {
        self.collections()
    }
    fn scan_dyn(
        &self,
        coll: &str,
        index: Option<u8>,
        lower: Bound<&[u8]>,
        upper: Bound<&[u8]>,
        reverse: bool,
        f: &mut Visit<'_>,
    ) -> data_x_engine::Result<()> {
        match index {
            None => self.scan(coll, lower, upper, reverse, f),
            Some(i) => self.index_scan(coll, i, lower, upper, reverse, f),
        }
    }
}

/// Starts a transaction. `write != 0` first waits until async batches submitted
/// earlier have committed, then for the single writer slot.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_txn_begin(db: *mut DxDatabase, write: u8, out: *mut *mut DxTxn) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_open.
        let db = unsafe { handle(db) }?;
        let kind = if write != 0 {
            // Async batches issued earlier commit first (program order).
            let inflight = db
                .handle
                .writer
                .lock()
                .map_err(|_| FfiError::new(DX_ERR_PANIC, "writer lock poisoned"))?
                .as_ref()
                .map(AsyncWriter::inflight);
            if let Some(i) = inflight {
                i.wait_idle();
            }
            TxnKind::Write(Box::new(db.handle.db.begin_write()?))
        } else {
            TxnKind::Read(db.handle.db.begin_read()?)
        };
        write_val(
            out,
            Box::into_raw(Box::new(DxTxn {
                kind,
                out: Vec::new(),
                scratch: Vec::new(),
            })),
        )?;
        Ok(DX_OK)
    })
}

/// Commits a write transaction (or ends a read transaction) and frees the handle.
/// `sync`: -1 = database default, 0 = defer fsync, 1 = fsync now. `out_txn`
/// (may be NULL) receives the id of the committed transaction, or the
/// snapshot's id when nothing changed (always for a read transaction).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_txn_commit(txn: *mut DxTxn, sync: i8, out_txn: *mut u64) -> i32 {
    guard(|| {
        if txn.is_null() {
            return Err(FfiError::new(DX_ERR_NULL, "null handle"));
        }
        // SAFETY: the handle came from dx_txn_begin and is not used after this call.
        let txn = unsafe { Box::from_raw(txn) };
        let id = match txn.kind {
            TxnKind::Write(w) => match sync {
                -1 => w.commit()?,
                s => w.commit_with(s != 0)?,
            },
            TxnKind::Read(r) => r.txn_id(),
        };
        if !out_txn.is_null() {
            write_val(out_txn, id)?;
        }
        Ok(DX_OK)
    })
}

/// Id of the last committed transaction visible to `txn` (for a write
/// transaction: the one it started from).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_txn_id(txn: *mut DxTxn, out: *mut u64) -> i32 {
    guard(|| {
        // SAFETY: live handle from dx_txn_begin.
        let t = unsafe { handle(txn) }?;
        let id = match &t.kind {
            TxnKind::Read(r) => r.txn_id(),
            TxnKind::Write(w) => w.txn_id(),
        };
        write_val(out, id)?;
        Ok(DX_OK)
    })
}

/// Discards a transaction and frees the handle.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_txn_abort(txn: *mut DxTxn) {
    let _ = guard(|| {
        if !txn.is_null() {
            // SAFETY: the handle came from dx_txn_begin and is not used after this call.
            drop(unsafe { Box::from_raw(txn) });
        }
        Ok(DX_OK)
    });
}

// ---------------------------------------------------------------------------------
// Reads
// ---------------------------------------------------------------------------------

/// Reads one record. Returns `DX_NOT_FOUND` when the key is absent.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_get(
    txn: *mut DxTxn,
    coll: *const u8,
    coll_len: usize,
    key: *const u8,
    key_len: usize,
    out_ptr: *mut *const u8,
    out_len: *mut usize,
) -> i32 {
    guard(|| {
        // SAFETY: live handle and caller-provided buffers.
        let (t, coll, key) = unsafe { (handle(txn)?, utf8(coll, coll_len)?, bytes(key, key_len)?) };
        let mut out = std::mem::take(&mut t.out);
        let found = t.reader().get_dyn(coll, key, &mut out);
        t.out = out;
        if !found? {
            write_out(out_ptr, out_len, &[])?;
            return Ok(DX_NOT_FOUND);
        }
        write_out(out_ptr, out_len, &t.out)?;
        Ok(DX_OK)
    })
}

/// Reads many records of one collection in a single call (see packed formats).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_get_many(
    txn: *mut DxTxn,
    coll: *const u8,
    coll_len: usize,
    keys: *const u8,
    keys_len: usize,
    out_ptr: *mut *const u8,
    out_len: *mut usize,
) -> i32 {
    guard(|| {
        // SAFETY: live handle and caller-provided buffers.
        let (t, coll, mut keys) =
            unsafe { (handle(txn)?, utf8(coll, coll_len)?, bytes(keys, keys_len)?) };
        let mut out = std::mem::take(&mut t.out);
        let mut scratch = std::mem::take(&mut t.scratch);
        out.clear();
        out.extend_from_slice(&0u32.to_le_bytes());
        let mut count = 0u32;
        let result = (|| -> FfiResult<()> {
            while !keys.is_empty() {
                let key = ops::take_u32_prefixed(&mut keys)?;
                if t.reader().get_dyn(coll, key, &mut scratch)? {
                    out.extend_from_slice(&(scratch.len() as u32).to_le_bytes());
                    out.extend_from_slice(&scratch);
                } else {
                    out.extend_from_slice(&u32::MAX.to_le_bytes());
                }
                count += 1;
            }
            Ok(())
        })();
        out[..4].copy_from_slice(&count.to_le_bytes());
        t.out = out;
        t.scratch = scratch;
        result?;
        write_out(out_ptr, out_len, &t.out)?;
        Ok(DX_OK)
    })
}

#[repr(C)]
pub struct DxBound {
    pub key: *const u8,
    pub len: usize,
    /// One of `DX_BOUND_*`.
    pub kind: u8,
}

unsafe fn bound<'a>(b: *const DxBound) -> FfiResult<Bound<&'a [u8]>> {
    if b.is_null() {
        return Ok(Bound::Unbounded);
    }
    // SAFETY: caller passes a valid DxBound describing readable memory.
    let b = unsafe { &*b };
    // SAFETY: as above.
    let key = unsafe { bytes(b.key, b.len) }?;
    match b.kind {
        DX_BOUND_UNBOUNDED => Ok(Bound::Unbounded),
        DX_BOUND_INCLUDED => Ok(Bound::Included(key)),
        DX_BOUND_EXCLUDED => Ok(Bound::Excluded(key)),
        k => Err(FfiError::new(
            DX_ERR_FORMAT,
            format!("unknown bound kind {k}"),
        )),
    }
}

struct ScanSpec<'a> {
    coll: &'a str,
    index: Option<u8>,
    lower: Bound<&'a [u8]>,
    upper: Bound<&'a [u8]>,
    reverse: bool,
    offset: u32,
    limit: u32,
}

fn scan_impl(t: &mut DxTxn, spec: ScanSpec<'_>) -> FfiResult<()> {
    let ScanSpec {
        coll,
        index,
        lower,
        upper,
        reverse,
        offset,
        limit,
    } = spec;
    let mut out = std::mem::take(&mut t.out);
    out.clear();
    out.extend_from_slice(&0u32.to_le_bytes());
    let mut count = 0u32;
    let mut skipped = 0u32;
    let r = t
        .reader()
        .scan_dyn(coll, index, lower, upper, reverse, &mut |k, v| {
            if skipped < offset {
                skipped += 1;
                return Ok(true);
            }
            if count >= limit {
                return Ok(false);
            }
            out.extend_from_slice(&(k.len() as u32).to_le_bytes());
            out.extend_from_slice(k);
            out.extend_from_slice(&(v.len() as u32).to_le_bytes());
            out.extend_from_slice(v);
            count += 1;
            Ok(count < limit)
        });
    out[..4].copy_from_slice(&count.to_le_bytes());
    t.out = out;
    r.map_err(Into::into)
}

/// Range scan over a collection; at most `limit` entries after skipping `offset`.
/// Continue a page by passing the last key as an exclusive bound.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_scan(
    txn: *mut DxTxn,
    coll: *const u8,
    coll_len: usize,
    lower: *const DxBound,
    upper: *const DxBound,
    reverse: u8,
    offset: u32,
    limit: u32,
    out_ptr: *mut *const u8,
    out_len: *mut usize,
) -> i32 {
    guard(|| {
        // SAFETY: live handle and caller-provided buffers.
        let (t, coll, lo, hi) = unsafe {
            (
                handle(txn)?,
                utf8(coll, coll_len)?,
                bound(lower)?,
                bound(upper)?,
            )
        };
        scan_impl(
            t,
            ScanSpec {
                coll,
                index: None,
                lower: lo,
                upper: hi,
                reverse: reverse != 0,
                offset,
                limit,
            },
        )?;
        write_out(out_ptr, out_len, &t.out)?;
        Ok(DX_OK)
    })
}

/// Range scan over a secondary index. Entries are `index key → primary key`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_index_scan(
    txn: *mut DxTxn,
    coll: *const u8,
    coll_len: usize,
    index: u8,
    lower: *const DxBound,
    upper: *const DxBound,
    reverse: u8,
    offset: u32,
    limit: u32,
    out_ptr: *mut *const u8,
    out_len: *mut usize,
) -> i32 {
    guard(|| {
        // SAFETY: live handle and caller-provided buffers.
        let (t, coll, lo, hi) = unsafe {
            (
                handle(txn)?,
                utf8(coll, coll_len)?,
                bound(lower)?,
                bound(upper)?,
            )
        };
        scan_impl(
            t,
            ScanSpec {
                coll,
                index: Some(index),
                lower: lo,
                upper: hi,
                reverse: reverse != 0,
                offset,
                limit,
            },
        )?;
        write_out(out_ptr, out_len, &t.out)?;
        Ok(DX_OK)
    })
}

/// Counts the entries of a range without returning them: the primary keys when
/// `index < 0`, otherwise index `index` (0–255). With `distinct != 0` entries that
/// point at the same record count once (multi-entry indexes).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_count(
    txn: *mut DxTxn,
    coll: *const u8,
    coll_len: usize,
    index: i32,
    lower: *const DxBound,
    upper: *const DxBound,
    distinct: u8,
    out_count: *mut u64,
) -> i32 {
    guard(|| {
        // SAFETY: live handle and caller-provided buffers.
        let (t, coll, lo, hi) = unsafe {
            (
                handle(txn)?,
                utf8(coll, coll_len)?,
                bound(lower)?,
                bound(upper)?,
            )
        };
        let index = match index {
            i if i < 0 => None,
            i => Some(u8::try_from(i).map_err(|_| {
                FfiError::from(DxError::InvalidArgument(format!("index {i} out of range")))
            })?),
        };
        let mut n = 0u64;
        let mut seen: HashSet<Vec<u8>> = HashSet::new();
        t.reader()
            .scan_dyn(coll, index, lo, hi, false, &mut |_, v| {
                if distinct == 0 || seen.insert(v.to_vec()) {
                    n += 1;
                }
                Ok(true)
            })?;
        write_val(out_count, n)?;
        Ok(DX_OK)
    })
}

#[repr(C)]
#[derive(Default)]
pub struct DxCollectionInfo {
    /// 1 = table, 2 = box.
    pub kind: u8,
    pub index_count: u8,
    pub count: u64,
    pub next_id: u64,
}

/// Collection metadata; `DX_NOT_FOUND` when it does not exist. Index ids and
/// uniqueness are written to `out_indexes` as `id u8 | unique u8` pairs (borrowed).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_collection_info(
    txn: *mut DxTxn,
    coll: *const u8,
    coll_len: usize,
    out: *mut DxCollectionInfo,
    out_indexes: *mut *const u8,
    out_indexes_len: *mut usize,
) -> i32 {
    guard(|| {
        // SAFETY: live handle and caller-provided buffers.
        let (t, coll) = unsafe { (handle(txn)?, utf8(coll, coll_len)?) };
        let Some(info) = t.reader().info_dyn(coll)? else {
            return Ok(DX_NOT_FOUND);
        };
        write_val(
            out,
            DxCollectionInfo {
                kind: info.kind as u8,
                index_count: info.indexes.len() as u8,
                count: info.count,
                next_id: info.next_id,
            },
        )?;
        t.out.clear();
        for i in info.indexes.iter() {
            t.out.push(i.id);
            t.out.push(u8::from(i.unique));
        }
        if !out_indexes.is_null() {
            write_out(out_indexes, out_indexes_len, &t.out)?;
        }
        Ok(DX_OK)
    })
}

/// Names of every collection: `count u32` then repeated `kind u8 | len u16 | name`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_collections(
    txn: *mut DxTxn,
    out_ptr: *mut *const u8,
    out_len: *mut usize,
) -> i32 {
    guard(|| {
        // SAFETY: live handle.
        let t = unsafe { handle(txn) }?;
        let infos = t.reader().infos_dyn()?;
        t.out.clear();
        t.out.extend_from_slice(&(infos.len() as u32).to_le_bytes());
        for i in &infos {
            t.out.push(i.kind as u8);
            t.out
                .extend_from_slice(&(i.name.len() as u16).to_le_bytes());
            t.out.extend_from_slice(i.name.as_bytes());
        }
        write_out(out_ptr, out_len, &t.out)?;
        Ok(DX_OK)
    })
}

// ---------------------------------------------------------------------------------
// Writes
// ---------------------------------------------------------------------------------

/// Applies a packed batch of write operations inside `txn` (see [`ops`]). The
/// borrowed result holds one `u64` per operation.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_write(
    txn: *mut DxTxn,
    ops: *const u8,
    ops_len: usize,
    out_ptr: *mut *const u8,
    out_len: *mut usize,
) -> i32 {
    guard(|| {
        // SAFETY: live handle and caller-provided buffer.
        let (t, ops) = unsafe { (handle(txn)?, bytes(ops, ops_len)?) };
        let mut out = std::mem::take(&mut t.out);
        let r = ops::apply(t.writer()?, ops, &mut out);
        t.out = out;
        r?;
        write_out(out_ptr, out_len, &t.out)?;
        Ok(DX_OK)
    })
}

/// Runs a packed batch as its own transaction on the calling thread, but only
/// when that cannot block it: Normal durability (no fsync per commit), no
/// async batch of this engine in flight (program order) and the writer slot
/// free right now. Otherwise returns `DX_BUSY` and does nothing; the caller
/// then uses [`dx_write_async`]. Checkpoints never run here (they run on the
/// engine's checkpoint thread). On `DX_OK` the borrowed result (one `u64` per
/// op) stays valid until the next `dx_write_now` on `db`; `out_base_txn` and
/// `out_txn` receive the transaction ids before and after the commit (equal
/// when nothing changed).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_write_now(
    db: *mut DxDatabase,
    ops: *const u8,
    ops_len: usize,
    out_ptr: *mut *const u8,
    out_len: *mut usize,
    out_base_txn: *mut u64,
    out_txn: *mut u64,
) -> i32 {
    guard(|| {
        // SAFETY: live handle and caller-provided buffer.
        let (db, ops) = unsafe { (handle(db)?, bytes(ops, ops_len)?) };
        if db.handle.db.durability() == Durability::Full {
            return Ok(DX_BUSY);
        }
        let busy = db
            .handle
            .writer
            .lock()
            .map_err(|_| FfiError::new(DX_ERR_PANIC, "writer lock poisoned"))?
            .as_ref()
            .is_some_and(|w| !w.inflight().is_idle());
        if busy {
            return Ok(DX_BUSY);
        }
        let Some(mut txn) = db.handle.db.try_begin_write()? else {
            return Ok(DX_BUSY);
        };
        let base = txn.txn_id();
        let mut out = std::mem::take(&mut db.out);
        out.clear();
        let applied = ops::apply(&mut txn, ops, &mut out);
        db.out = out;
        applied?;
        let id = txn.commit_with(false)?;
        write_out(out_ptr, out_len, &db.out)?;
        write_val(out_base_txn, base)?;
        write_val(out_txn, id)?;
        Ok(DX_OK)
    })
}

/// Completion callback for [`dx_write_async`]. On success `status == DX_OK`,
/// `result` holds one `u64` per op and `base_txn` / `txn_id` are the
/// transaction ids before and after the commit (equal when nothing changed);
/// on failure `result` holds a UTF-8 message, and the ids differ when the batch
/// was committed (readers see it) but its fsync failed. Release `result` with
/// `dx_free(result, result_len)`.
pub type DxWriteCallback = extern "C" fn(
    request_id: i64,
    status: i32,
    result: *mut u8,
    result_len: usize,
    base_txn: u64,
    txn_id: u64,
);

/// Queues a packed batch to run as one transaction on the engine's writer thread.
/// Concurrent batches share fsyncs (group commit). The callback runs on the writer
/// thread after the data is durable (per the database durability mode). With
/// `sync != 0` it is fsynced first in every mode, together with everything
/// committed before it; an empty batch does only that.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_write_async(
    db: *mut DxDatabase,
    ops: *const u8,
    ops_len: usize,
    sync: u8,
    request_id: i64,
    // Spelled out (not `Option<DxWriteCallback>`) so cbindgen emits a C prototype.
    callback: Option<
        extern "C" fn(
            request_id: i64,
            status: i32,
            result: *mut u8,
            result_len: usize,
            base_txn: u64,
            txn_id: u64,
        ),
    >,
) -> i32 {
    guard(|| {
        // SAFETY: live handle and caller-provided buffer.
        let (db, ops) = unsafe { (handle(db)?, bytes(ops, ops_len)?) };
        let callback = callback.ok_or_else(|| FfiError::new(DX_ERR_NULL, "null callback"))?;
        let mut slot = db
            .handle
            .writer
            .lock()
            .map_err(|_| FfiError::new(DX_ERR_PANIC, "writer lock poisoned"))?;
        let writer = match slot.as_ref() {
            Some(w) => w,
            None => slot.insert(AsyncWriter::start(db.handle.db.clone())?),
        };
        writer.submit(ops.to_vec(), sync != 0, request_id, callback)?;
        Ok(DX_OK)
    })
}

/// Frees a buffer handed to a write callback.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn dx_free(ptr: *mut u8, len: usize) {
    if !ptr.is_null() && len > 0 {
        // SAFETY: the buffer was created by Box::<[u8]>::into_raw with this length.
        drop(unsafe { Box::from_raw(std::ptr::slice_from_raw_parts_mut(ptr, len)) });
    }
}

pub(crate) fn kind_from(v: u8) -> FfiResult<CollectionKind> {
    CollectionKind::from_u8(v).map_err(Into::into)
}
