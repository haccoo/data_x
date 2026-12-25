//! Repair: a new database from every record of a damaged one that can still be read.
//!
//! The damaged files are only read. Trees are walked from the catalog down; a page
//! that fails its checksum loses what is below it and nothing else. Records are
//! copied without their index entries: the caller knows the indexes and rebuilds
//! them, as after any change of the indexes. What cannot be read is counted, never
//! hidden.
//!
//! Header and meta page can be replaced: the catalog root never moves (see
//! `CATALOG_ROOT_INITIAL`), and the rest of them only matters to a running engine,
//! except the salt that a passphrase needs. Only the catalog has no substitute:
//! tree pages do not say to which collection they belong.

use std::fs::File;
use std::path::Path;
use std::sync::Arc;

use crate::backup::lock_closed;
use crate::btree;
use crate::catalog::{self, CollectionInfo, CollectionKind};
use crate::cipher::PageCipher;
use crate::crypto::{self, EncryptionKey};
use crate::db::{Database, Options, create_new, wal_path};
use crate::error::{DxError, Result};
use crate::header::{FileHeader, Meta};
use crate::node;
use crate::page::{CATALOG_ROOT_INITIAL, META_PAGE, PAGE_SIZE, PageId, new_page};
use crate::pio;
use crate::txn::{PageReader, PageRef};
use crate::wal::{Recovered, WalWriter};

/// What [`repair`] could read of one collection.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RepairedCollection {
    pub name: String,
    pub kind: CollectionKind,
    pub recovered: u64,
    /// Records the collection held that could not be read.
    pub lost: u64,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct RepairReport {
    pub collections: Vec<RepairedCollection>,
    /// Part of the catalog could not be read: whole collections may be missing,
    /// and nothing tells which.
    pub collections_missing: bool,
}

/// Bytes copied per transaction.
const BATCH_BYTES: usize = 8 << 20;

/// Writes every readable record of the closed database `path` into a new database
/// `target` (replacing a file there), encrypted with the same key.
pub fn repair(
    path: impl AsRef<Path>,
    target: impl AsRef<Path>,
    key: Option<&EncryptionKey>,
) -> Result<RepairReport> {
    let old = Damaged::open(path.as_ref(), key)?;
    let mut report = RepairReport::default();
    let mut infos: Vec<CollectionInfo> = Vec::new();
    old.page(CATALOG_ROOT_INITIAL)?; // nothing can be repaired without it
    let whole = old.walk(CATALOG_ROOT_INITIAL, |cells| {
        for (name, entry) in cells {
            match entry.and_then(|e| CollectionInfo::decode(&name, &e)) {
                Ok(info) => infos.push(info),
                Err(_) => report.collections_missing = true,
            }
        }
        Ok(())
    })?;
    report.collections_missing |= !whole;

    create_new(target.as_ref(), key)?;
    let new = Database::open(
        &target,
        Options {
            create: false,
            key: key.cloned(),
            ..Options::default()
        },
    )?;
    for info in &infos {
        let mut w = new.begin_write()?;
        w.create_collection(&info.name, info.kind)?;
        w.commit()?;
        let mut open = None;
        let (mut recovered, mut bytes) = (0u64, 0usize);
        old.walk(info.root, |cells| {
            let w = match &mut open {
                Some(w) => w,
                None => open.insert(new.begin_write()?),
            };
            for (k, record) in cells {
                let Ok(record) = record else { continue };
                let Ok(start) = catalog::payload_offset(&record) else {
                    continue;
                };
                if !w.put(&info.name, &k, &record[start..], &[])? {
                    recovered += 1;
                }
                bytes += k.len() + record.len();
            }
            if bytes >= BATCH_BYTES {
                bytes = 0;
                if let Some(w) = open.take() {
                    w.commit()?;
                }
            }
            Ok(())
        })?;
        let mut w = match open {
            Some(w) => w,
            None => new.begin_write()?,
        };
        // Ids of lost records are not handed out again.
        w.raise_next_id(&info.name, info.next_id)?;
        w.commit()?;
        report.collections.push(RepairedCollection {
            name: info.name.to_string(),
            kind: info.kind,
            recovered,
            lost: info.count.saturating_sub(recovered),
        });
    }
    new.begin_read()?.check_integrity()?;
    Ok(report)
}

/// The files of a damaged database, opened for reading only.
struct Damaged {
    /// Holds the lock that keeps the database closed meanwhile.
    file: File,
    wal: Option<(File, Recovered)>,
    cipher: Box<dyn PageCipher>,
    meta: Meta,
}

/// The cells of one leaf: key, and the value unless its overflow pages are damaged.
type Cells = Vec<(Vec<u8>, Result<Vec<u8>>)>;

impl Damaged {
    fn open(path: &Path, key: Option<&EncryptionKey>) -> Result<Self> {
        let file =
            lock_closed(path)?.ok_or_else(|| DxError::Io(std::io::ErrorKind::NotFound.into()))?;
        let len = file.metadata()?.len();
        let wal_file = match File::open(wal_path(path)) {
            Ok(f) => Some(f),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => None,
            Err(e) => return Err(e.into()),
        };

        let mut hp = new_page();
        let header = pio::read_exact_at(&file, &mut hp[..], 0)
            .map_err(DxError::from)
            .and_then(|()| FileHeader::decode(&mut hp));
        let (db_id, cipher) = match header {
            Ok(h) => (Some(h.db_id), crypto::cipher_for(&h, key)?),
            // Intact, but written by another version.
            Err(e @ DxError::UnsupportedVersion(_)) => return Err(e),
            // The WAL next to it says which id the file had.
            Err(_) => (
                match &wal_file {
                    Some(f) => WalWriter::stored_db_id(f)?,
                    None => None,
                },
                crypto::cipher_without_header(key)?,
            ),
        };
        let wal = match (wal_file, db_id) {
            (Some(f), Some(id)) => WalWriter::read(&f, id)?.map(|r| (f, r)),
            _ => None,
        };

        let mut old = Self {
            file,
            wal,
            cipher,
            meta: Meta {
                page_count: u32::try_from(len / PAGE_SIZE as u64).unwrap_or(u32::MAX),
                catalog_root: CATALOG_ROOT_INITIAL,
                freelist_head: 0,
                freelist_count: 0,
                txn_id: 0,
            },
        };
        if let Ok(meta) = old.page(META_PAGE).and_then(|p| Meta::decode(&p)) {
            old.meta = meta;
        }
        Ok(old)
    }

    /// Calls `visit` with the cells of every readable leaf below `root`, in key
    /// order. Returns whether every page could be read.
    fn walk(&self, root: PageId, mut visit: impl FnMut(Cells) -> Result<()>) -> Result<bool> {
        /// A subtree and the bounds its parent gives for its keys.
        type Todo = (PageId, Option<Vec<u8>>, Option<Vec<u8>>, usize);
        let mut whole = true;
        let mut stack: Vec<Todo> = vec![(root, None, None, 0)];
        while let Some((id, lo, hi, depth)) = stack.pop() {
            let page = match self.page(id) {
                Ok(p) if depth <= 32 => p,
                _ => {
                    whole = false;
                    continue;
                }
            };
            let p = &page[..];
            let n = node::ncells(p);
            if node::is_leaf(p) {
                let inside = |k: &[u8]| {
                    lo.as_deref().is_none_or(|lo| k >= lo) && hi.as_deref().is_none_or(|hi| k < hi)
                };
                let mut cells: Cells = Vec::with_capacity(n);
                for i in 0..n {
                    // A key elsewhere belongs to an older version of the page.
                    if !inside(node::key(p, i)) {
                        whole = false;
                        continue;
                    }
                    let mut value = Vec::new();
                    let read = btree::read_value(self, node::leaf_value(p, i), &mut value);
                    whole &= read.is_ok();
                    cells.push((node::key(p, i).to_vec(), read.map(|()| value)));
                }
                visit(cells)?;
            } else if node::is_internal(p) {
                let key = |i: usize| Some(node::key(p, i).to_vec());
                for i in (0..=n).rev() {
                    let lo = if i == 0 { lo.clone() } else { key(i - 1) };
                    let hi = if i == n { hi.clone() } else { key(i) };
                    stack.push((node::child(p, i), lo, hi, depth + 1));
                }
            } else {
                whole = false;
            }
        }
        Ok(whole)
    }
}

impl PageReader for Damaged {
    fn page(&self, id: PageId) -> Result<PageRef<'_>> {
        let mut buf = new_page();
        let frame = self
            .wal
            .as_ref()
            .and_then(|(f, r)| Some((f, r.index.lookup(id, r.max_frame)?)));
        match frame {
            Some((f, n)) => {
                pio::read_exact_at(f, &mut buf[..], WalWriter::payload_offset(0, n))?;
            }
            None => pio::read_exact_at(&self.file, &mut buf[..], id as u64 * PAGE_SIZE as u64)
                .map_err(|e| match e.kind() {
                    std::io::ErrorKind::UnexpectedEof => {
                        DxError::corrupt(format!("page {id} is past the end of the file"))
                    }
                    _ => DxError::Io(e),
                })?,
        }
        self.cipher.open(id, &mut buf)?;
        Ok(PageRef::Shared(Arc::from(buf)))
    }

    fn meta(&self) -> &Meta {
        &self.meta
    }
}
