//! Repair: a new database from every record of a damaged one that can still be read.
//!
//! The damaged files are only read. Trees are walked from the catalog down. A page
//! that fails its checksum hides what is below it; those pages are found by looking
//! at every page of the file that no tree reaches (see [`Damaged::strays`]), so only
//! the records on damaged pages themselves are lost. Records are copied without their
//! index entries: the caller knows the indexes and rebuilds them, as after any change
//! of the indexes. What cannot be read is counted, never hidden.
//!
//! Header, meta page and catalog can be replaced: the catalog root never moves (see
//! `CATALOG_ROOT_INITIAL`), the meta page holds a copy of the catalog, and the rest of
//! them only matters to a running engine, except the salt that a passphrase needs.

use std::collections::HashSet;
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
use crate::page::{
    CATALOG_ROOT_INITIAL, META_PAGE, PAGE_SIZE, PageId, USABLE, get_u32, kind, new_page,
};
use crate::pio;
use crate::txn::{FL_COUNT, FL_IDS, FL_NEXT, PageReader, PageRef, WriteTxn};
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
    let mut seen = Seen::default();
    let infos = old.catalog(&mut seen, &mut report.collections_missing)?;

    create_new(target.as_ref(), key)?;
    let new = Database::open(
        &target,
        Options {
            create: false,
            key: key.cloned(),
            ..Options::default()
        },
    )?;
    let mut copies: Vec<Copy<'_>> = Vec::with_capacity(infos.len());
    for info in &infos {
        let mut w = new.begin_write()?;
        w.create_collection(&info.name, info.kind)?;
        w.commit()?;
        let mut copy = Copy {
            new: &new,
            info,
            open: None,
            bytes: 0,
            recovered: 0,
            gaps: Vec::new(),
        };
        copy.gaps = old
            .walk(info.root, info.tag, &mut seen, |cells| copy.put(cells))?
            .gaps;
        copy.commit()?;
        copies.push(copy);
    }
    if copies.iter().any(|c| !c.gaps.is_empty()) {
        // Every other tree has to be known too, to tell which pages none of them reaches.
        let mut index_gaps = false;
        for idx in infos.iter().flat_map(|i| i.indexes.iter()) {
            index_gaps |= !old.reach(idx.root, idx.tag, &mut seen)?.gaps.is_empty();
        }
        let trees: Vec<(u32, &[Gap])> = copies
            .iter()
            .map(|c| (c.info.tag, c.gaps.as_slice()))
            .collect();
        // Pages without a tag can only belong to the one tree that misses some.
        let single = !index_gaps && !report.collections_missing;
        let strays = old.strays(&trees, single, &seen)?;
        for (copy, pages) in copies.iter_mut().zip(strays) {
            for id in pages {
                let page = old.page(id)?;
                copy.put(old.cells(&page[..], |_| true).0)?;
            }
            copy.commit()?;
        }
    }
    for copy in copies {
        let Copy {
            info, recovered, ..
        } = copy;
        // Ids of lost records are not handed out again.
        let mut w = new.begin_write()?;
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

/// Copies the records of one collection into the new database.
struct Copy<'a> {
    new: &'a Database,
    info: &'a CollectionInfo,
    open: Option<WriteTxn>,
    bytes: usize,
    recovered: u64,
    /// Key ranges whose pages could not be read.
    gaps: Vec<Gap>,
}

impl Copy<'_> {
    fn put(&mut self, cells: Cells) -> Result<()> {
        let w = match &mut self.open {
            Some(w) => w,
            None => self.open.insert(self.new.begin_write()?),
        };
        for (k, record) in cells {
            let Ok(record) = record else { continue };
            let Ok(start) = catalog::payload_offset(&record) else {
                continue;
            };
            if !w.put(&self.info.name, &k, &record[start..], &[])? {
                self.recovered += 1;
            }
            self.bytes += k.len() + record.len();
        }
        if self.bytes >= BATCH_BYTES {
            self.commit()?;
        }
        Ok(())
    }

    fn commit(&mut self) -> Result<()> {
        self.bytes = 0;
        match self.open.take() {
            Some(w) => w.commit().map(|_| ()),
            None => Ok(()),
        }
    }
}

/// A key range (from, up to but not including; `None` = open end) whose page could
/// not be read.
type Gap = (Option<Vec<u8>>, Option<Vec<u8>>);

fn inside((lo, hi): &Gap, k: &[u8]) -> bool {
    lo.as_deref().is_none_or(|lo| k >= lo) && hi.as_deref().is_none_or(|hi| k < hi)
}

/// Tree pages reached so far.
type Seen = HashSet<PageId>;

struct Walked {
    /// Whether everything could be read.
    whole: bool,
    gaps: Vec<Gap>,
}

/// The files of a damaged database, opened for reading only.
struct Damaged {
    /// Holds the lock that keeps the database closed meanwhile.
    file: File,
    wal: Option<(File, Recovered)>,
    /// Pages whose newest version was in a damaged WAL frame.
    lost: Vec<PageId>,
    cipher: Box<dyn PageCipher>,
    meta: Meta,
    /// The copy of the catalog in the meta page.
    copy: Option<Vec<CollectionInfo>>,
    /// Whether `meta` was read from the file.
    meta_read: bool,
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
        // Commits behind a damaged frame count too: its page is then a damaged one.
        let mut lost = Vec::new();
        let wal = wal.map(|(f, mut r)| {
            if let Some(b) = r.beyond.take()
                && let Some(missing) = b.missing
            {
                (r.index, r.max_frame, lost) = (b.index, b.max_frame, missing);
            }
            (f, r)
        });

        let mut old = Self {
            file,
            wal,
            lost,
            cipher,
            meta: Meta {
                page_count: u32::try_from(len / PAGE_SIZE as u64).unwrap_or(u32::MAX),
                catalog_root: CATALOG_ROOT_INITIAL,
                freelist_head: 0,
                freelist_count: 0,
                txn_id: 0,
            },
            copy: None,
            meta_read: false,
        };
        let meta = old
            .page(META_PAGE)
            .and_then(|p| Ok((Meta::decode(&p)?, catalog::read_copy(&p))));
        if let Ok((meta, copy)) = meta {
            old.meta = meta;
            old.copy = copy;
            old.meta_read = true;
        }
        Ok(old)
    }

    /// The collections; sets `missing` when there may be others. Fails when none of
    /// them can be known.
    fn catalog(&self, seen: &mut Seen, missing: &mut bool) -> Result<Vec<CollectionInfo>> {
        let mut infos = Vec::new();
        let mut add = |cells: Cells| {
            let mut whole = true;
            for (name, entry) in cells {
                match entry.and_then(|e| CollectionInfo::decode(&name, &e)) {
                    Ok(info) => infos.push(info),
                    Err(_) => whole = false,
                }
            }
            whole
        };
        let root = self.page(CATALOG_ROOT_INITIAL).map(|_| ());
        if root.is_err()
            && let Some(copy) = &self.copy
        {
            return Ok(copy.clone());
        }
        let mut whole = true;
        let walked = self.walk(CATALOG_ROOT_INITIAL, node::CATALOG_TAG, seen, |cells| {
            whole &= add(cells);
            Ok(())
        })?;
        if !walked.gaps.is_empty() {
            let trees = [(node::CATALOG_TAG, walked.gaps.as_slice())];
            for id in self.strays(&trees, false, seen)?.into_iter().flatten() {
                add(self.cells(&self.page(id)?[..], |_| true).0);
            }
        }
        if infos.is_empty() {
            root?;
        }
        *missing = !whole || !walked.whole;
        Ok(infos)
    }

    /// Calls `visit` with the cells of every readable leaf below `root`, in key order.
    fn walk(
        &self,
        root: PageId,
        tag: u32,
        seen: &mut Seen,
        mut visit: impl FnMut(Cells) -> Result<()>,
    ) -> Result<Walked> {
        let mut whole = true;
        let gaps = self.descend(root, tag, seen, |page, range| {
            let (cells, all) = self.cells(page, |k| inside(range, k));
            whole &= all;
            visit(cells)
        })?;
        whole &= gaps.is_empty();
        Ok(Walked { whole, gaps })
    }

    /// [`Self::walk`] that only finds the pages.
    fn reach(&self, root: PageId, tag: u32, seen: &mut Seen) -> Result<Walked> {
        let gaps = self.descend(root, tag, seen, |_, _| Ok(()))?;
        Ok(Walked {
            whole: gaps.is_empty(),
            gaps,
        })
    }

    /// Calls `leaf` with every readable leaf below `root` and the range its parent
    /// gives for its keys. Returns the ranges of the pages that are not readable.
    fn descend(
        &self,
        root: PageId,
        tag: u32,
        seen: &mut Seen,
        mut leaf: impl FnMut(&[u8], &Gap) -> Result<()>,
    ) -> Result<Vec<Gap>> {
        let mut gaps = Vec::new();
        let mut stack: Vec<(PageId, Gap, usize)> = vec![(root, (None, None), 0)];
        while let Some((id, range, depth)) = stack.pop() {
            let page = match self.page(id) {
                // A page of another tree: the one that belonged here was never written.
                Ok(p)
                    if depth <= 32 && is_node(&p[..]) && [0, tag].contains(&node::tag(&p[..])) =>
                {
                    p
                }
                _ => {
                    gaps.push(range);
                    continue;
                }
            };
            let p = &page[..];
            seen.insert(id);
            if node::is_leaf(p) {
                leaf(p, &range)?;
                continue;
            }
            let n = node::ncells(p);
            let key = |i: usize| Some(node::key(p, i).to_vec());
            for i in (0..=n).rev() {
                let lo = if i == 0 { range.0.clone() } else { key(i - 1) };
                let hi = if i == n { range.1.clone() } else { key(i) };
                stack.push((node::child(p, i), (lo, hi), depth + 1));
            }
        }
        Ok(gaps)
    }

    /// The cells of a leaf whose keys are `wanted`, and whether that is all of it. A
    /// key outside the range of the leaf belongs to an older version of the page.
    fn cells(&self, p: &[u8], wanted: impl Fn(&[u8]) -> bool) -> (Cells, bool) {
        let n = node::ncells(p);
        let mut whole = true;
        let mut cells: Cells = Vec::with_capacity(n);
        for i in 0..n {
            if !wanted(node::key(p, i)) {
                whole = false;
                continue;
            }
            let mut value = Vec::new();
            let read = btree::read_value(self, node::leaf_value(p, i), &mut value);
            whole &= read.is_ok();
            cells.push((node::key(p, i).to_vec(), read.map(|()| value)));
        }
        (cells, whole)
    }

    /// For each of `trees` (tag and gaps) the leaves that belong into its gaps although
    /// no page leads to them, in key order.
    ///
    /// A page that no tree reaches may also be a free one, with records as they once
    /// were. So all of this needs an intact freelist, and a leaf counts only when its
    /// tag names the tree, its keys lie within one gap and no other leaf claims the
    /// same range. A leaf without a tag (see [`node`]) counts only with `single` (the
    /// catalog and every index are intact) and if just one of `trees` has gaps.
    fn strays(
        &self,
        trees: &[(u32, &[Gap])],
        single: bool,
        seen: &Seen,
    ) -> Result<Vec<Vec<PageId>>> {
        type Leaf = (Vec<u8>, Vec<u8>, PageId); // first key, last key
        let mut found: Vec<Vec<Leaf>> = vec![Vec::new(); trees.len()];
        let Some(free) = self.free_pages() else {
            return Ok(vec![Vec::new(); trees.len()]);
        };
        let mut broken = (0..trees.len()).filter(|&t| !trees[t].1.is_empty());
        let untagged = match (broken.next(), broken.next()) {
            (Some(t), None) if single => Some(t),
            _ => None,
        };
        for id in CATALOG_ROOT_INITIAL + 1..self.meta.page_count {
            if seen.contains(&id) || free.contains(&id) {
                continue;
            }
            let Ok(page) = self.page(id) else { continue };
            let p = &page[..];
            let n = node::ncells(p);
            if !node::is_leaf(p) || n == 0 {
                continue;
            }
            let tree = match node::tag(p) {
                0 => untagged,
                tag => {
                    let mut named = (0..trees.len()).filter(|&t| trees[t].0 == tag);
                    named.next().filter(|_| named.next().is_none())
                }
            };
            let Some(tree) = tree else { continue };
            let (first, last) = (node::key(p, 0), node::key(p, n - 1));
            if trees[tree]
                .1
                .iter()
                .any(|g| inside(g, first) && inside(g, last))
            {
                found[tree].push((first.to_vec(), last.to_vec(), id));
            }
        }
        Ok(found
            .into_iter()
            .map(|mut leaves| {
                leaves.sort_unstable();
                let mut kept = Vec::with_capacity(leaves.len());
                let mut end: Option<&[u8]> = None; // largest key so far
                for (i, (first, last, id)) in leaves.iter().enumerate() {
                    let before = end.is_some_and(|end| end >= first.as_slice());
                    let after = leaves.get(i + 1).is_some_and(|next| next.0 <= *last);
                    if !before && !after {
                        kept.push(*id);
                    }
                    end = end.max(Some(last));
                }
                kept
            })
            .collect())
    }

    /// Every page of the freelist, `None` unless all of it can be read.
    fn free_pages(&self) -> Option<HashSet<PageId>> {
        let mut free = HashSet::new();
        let mut trunk = self.meta.freelist_head;
        while trunk != 0 {
            let p = self.page(trunk).ok()?;
            let count = get_u32(&p[..], FL_COUNT) as usize;
            if p[0] != kind::FREELIST || FL_IDS + count * 4 > USABLE || !free.insert(trunk) {
                return None;
            }
            free.extend((0..count).map(|i| get_u32(&p[..], FL_IDS + i * 4)));
            trunk = get_u32(&p[..], FL_NEXT);
        }
        (self.meta_read && free.len() == self.meta.freelist_count as usize).then_some(free)
    }
}

fn is_node(p: &[u8]) -> bool {
    node::is_leaf(p) || node::is_internal(p)
}

impl PageReader for Damaged {
    fn page(&self, id: PageId) -> Result<PageRef<'_>> {
        if self.lost.contains(&id) {
            return Err(DxError::corrupt(format!(
                "the newest version of page {id} is damaged in the WAL"
            )));
        }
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
