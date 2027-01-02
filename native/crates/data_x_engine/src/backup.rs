//! Copies of a database as one file, and swapping the file of a closed database.
//!
//! A WAL belongs to the file whose id it carries. Every copy made here gets an id
//! of its own, so a WAL left behind by another file can never be replayed over it.

use std::collections::HashSet;
use std::fs::{self, File, OpenOptions, TryLockError};
use std::path::{Path, PathBuf};

use crate::crypto::{self, EncryptionKey};
use crate::db::{Database, sync_dir, wal_path};
use crate::error::{DxError, Result};
use crate::header::FileHeader;
use crate::page::{META_PAGE, PAGE_SIZE, PageId, get_u32, kind, new_page};
use crate::pio;
use crate::txn::{PageReader, ReadTxn};

/// Pages written per I/O call.
const CHUNK: usize = 64;

impl Database {
    /// Writes the state committed now to `target` as one complete database file
    /// (temp file + rename), encrypted with the same key. Readers and writers
    /// carry on meanwhile. Every page is verified, so a damaged database fails
    /// here instead of becoming a damaged backup. Returns the number of pages.
    pub fn backup(&self, target: impl AsRef<Path>) -> Result<u32> {
        let target = target.as_ref();
        let mut tmp = target.as_os_str().to_owned();
        tmp.push(".dx-tmp");
        let tmp = PathBuf::from(tmp);
        // Before the work and again before the rename.
        drop(lock_closed(target)?);
        let r = self.begin_read()?;
        let done = write_copy(&r, &tmp).and_then(|()| {
            let _ = fs::remove_file(wal_path(target));
            move_over(&tmp, target)
        });
        if done.is_err() {
            let _ = fs::remove_file(&tmp);
        }
        done.map(|()| r.meta().page_count)
    }
}

fn write_copy(r: &ReadTxn, tmp: &Path) -> Result<()> {
    let shared = r.shared();
    let cipher = &*shared.cipher;
    let free = free_pages(r)?;
    let out = OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .open(tmp)?;

    let mut hp = new_page();
    pio::read_exact_at(&shared.file, &mut hp[..], 0)?;
    let mut header = FileHeader::decode(&mut hp)?;
    header.db_id = crate::util::random_u64();
    header.key_check = cipher.key_check(header.db_id)?;

    let mut buf = Vec::with_capacity(CHUNK * PAGE_SIZE);
    buf.extend_from_slice(&header.encode()?[..]);
    let mut offset = 0u64;
    for id in META_PAGE..r.meta().page_count {
        let mut page = new_page();
        // A free page holds nothing, and may never have been written at all.
        if !free.contains(&id) {
            shared.load_page(id, r.max_frame(), &mut page)?;
        }
        cipher.seal(id, &mut page)?;
        buf.extend_from_slice(&page[..]);
        if buf.len() == CHUNK * PAGE_SIZE {
            pio::write_all_at(&out, &buf, offset)?;
            offset += buf.len() as u64;
            buf.clear();
        }
    }
    pio::write_all_at(&out, &buf, offset)?;
    out.sync_all()?;
    Ok(())
}

/// The free pages whose content does not matter (the trunks that list them do).
pub(crate) fn free_pages(r: &ReadTxn) -> Result<HashSet<PageId>> {
    let mut free = HashSet::new();
    let mut trunks = HashSet::new();
    let mut trunk = r.meta().freelist_head;
    while trunk != 0 {
        let p = r.page(trunk)?;
        let count = get_u32(&p[..], 8) as usize;
        if p[0] != kind::FREELIST || !trunks.insert(trunk) || 12 + count * 4 > PAGE_SIZE {
            return Err(DxError::corrupt(format!(
                "page {trunk} is not a freelist trunk"
            )));
        }
        free.extend((0..count).map(|i| get_u32(&p[..], 12 + i * 4)));
        trunk = get_u32(&p[..], 4);
    }
    Ok(free)
}

/// Puts the closed database file `source` in the place of `path`, which must not
/// be open anywhere; `source` is gone afterwards. The swap is one rename: after a
/// crash either the old or the new database is there, complete. With `keep` the
/// old file and its WAL stay under that name, which must not exist.
pub fn replace(
    path: impl AsRef<Path>,
    source: impl AsRef<Path>,
    key: Option<&EncryptionKey>,
    keep: Option<&Path>,
) -> Result<()> {
    let (path, source) = (path.as_ref(), source.as_ref());
    {
        let file = OpenOptions::new().read(true).write(true).open(source)?;
        let mut hp = new_page();
        pio::read_exact_at(&file, &mut hp[..], 0)?;
        let mut header = FileHeader::decode(&mut hp)?;
        let cipher = crypto::cipher_for(&header, key)?;
        header.db_id = crate::util::random_u64();
        header.key_check = cipher.key_check(header.db_id)?;
        pio::write_all_at(&file, &header.encode()?[..], 0)?;
        file.sync_all()?;
    }
    if let Some(keep) = keep {
        must_not_exist(keep)?;
        drop(lock_closed(path)?);
        // First a second name for the old files, then the swap: renaming them
        // would leave a moment without any database.
        if fs::hard_link(path, keep).is_err() {
            copy(path, keep)?; // e.g. Android: apps may not create links
        }
        // Always a copy: a crash before the old WAL is removed below would let the
        // new database reuse that file.
        if wal_path(path).exists() {
            copy(&wal_path(path), &wal_path(keep))?;
        }
    }
    move_over(source, path)?;
    // Both carry other ids and would be ignored: only tidying up.
    let _ = fs::remove_file(wal_path(path));
    let _ = fs::remove_file(wal_path(source));
    Ok(())
}

/// Renames the closed database `path` (and its WAL) to `target`, which must not
/// exist. Nothing is read or changed, so this works for a damaged file too.
pub fn set_aside(path: impl AsRef<Path>, target: impl AsRef<Path>) -> Result<()> {
    let (path, target) = (path.as_ref(), target.as_ref());
    must_not_exist(target)?;
    // The main file first: alone it would open without the commits in the WAL.
    let locked = lock_closed(path)?;
    if locked.is_none() {
        return Err(DxError::Io(std::io::ErrorKind::NotFound.into()));
    }
    release_for_rename(locked, || fs::rename(path, target))?;
    if wal_path(path).exists() {
        fs::rename(wal_path(path), wal_path(target))?;
    }
    sync_dir(path);
    Ok(())
}

/// Copies the open database `path`, whose file is `file`, and its WAL as they are to
/// a free name `<path>.damaged-<UTC date>`, the names data_x_core uses too. Returns
/// that name.
pub(crate) fn keep_damaged(path: &Path, file: &File) -> Result<PathBuf> {
    let mut name = path.as_os_str().to_owned();
    name.push(format!(".damaged-{}", crate::util::utc_stamp()));
    let mut keep = PathBuf::from(&name);
    let mut n = 1;
    while must_not_exist(&keep).is_err() {
        n += 1;
        let mut next = name.clone();
        next.push(format!("-{n}"));
        keep = PathBuf::from(next);
    }
    let mut tmp = path.as_os_str().to_owned();
    tmp.push(".dx-tmp");
    let tmp = PathBuf::from(tmp);
    // Through the open handle: on Windows its lock keeps every other one out.
    let done = copy_open(file, &tmp)
        .and_then(|()| copy(&wal_path(path), &wal_path(&keep)))
        .and_then(|()| Ok(fs::rename(&tmp, &keep)?));
    if done.is_err() {
        let _ = fs::remove_file(&tmp);
        let _ = fs::remove_file(wal_path(&keep));
    }
    done?;
    sync_dir(path);
    Ok(keep)
}

fn copy_open(file: &File, to: &Path) -> Result<()> {
    let out = File::create(to)?;
    let len = file.metadata()?.len();
    let mut buf = vec![0u8; CHUNK * PAGE_SIZE];
    let mut offset = 0;
    while offset < len {
        let n = usize::try_from(len - offset).map_or(buf.len(), |left| left.min(buf.len()));
        pio::read_exact_at(file, &mut buf[..n], offset)?;
        pio::write_all_at(&out, &buf[..n], offset)?;
        offset += n as u64;
    }
    out.sync_all()?;
    Ok(())
}

fn must_not_exist(path: &Path) -> Result<()> {
    if path.exists() || wal_path(path).exists() {
        return Err(DxError::Io(std::io::ErrorKind::AlreadyExists.into()));
    }
    Ok(())
}

fn copy(from: &Path, to: &Path) -> Result<()> {
    fs::copy(from, to)?;
    OpenOptions::new().write(true).open(to)?.sync_all()?;
    Ok(())
}

fn move_over(from: &Path, to: &Path) -> Result<()> {
    let locked = lock_closed(to)?;
    release_for_rename(locked, || fs::rename(from, to))?;
    sync_dir(to);
    Ok(())
}

/// Locks `path` to make sure no database has it open; `None` when it is missing.
pub(crate) fn lock_closed(path: &Path) -> Result<Option<File>> {
    let file = match OpenOptions::new().read(true).write(true).open(path) {
        Ok(f) => f,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(e.into()),
    };
    match file.try_lock() {
        Ok(()) => Ok(Some(file)),
        Err(TryLockError::WouldBlock) => Err(DxError::Locked),
        Err(TryLockError::Error(e)) => Err(e.into()),
    }
}

/// Runs `rename` while the lock is held; Windows renames only closed files.
fn release_for_rename(
    lock: Option<File>,
    rename: impl FnOnce() -> std::io::Result<()>,
) -> Result<()> {
    if cfg!(windows) {
        drop(lock);
        return Ok(rename()?);
    }
    let r = rename();
    drop(lock);
    Ok(r?)
}
