//! Collections, records and secondary indexes on top of the B+Tree.
//!
//! The catalog is a B+Tree (`meta.catalog_root`) mapping a collection name to its
//! [`CollectionInfo`]. Every collection has a primary tree (key → record) and one
//! tree per secondary index.
//!
//! The engine is schema-agnostic: index keys are computed by the caller (Dart) and
//! passed with each `put`. They are stored in a record prefix so updates and deletes
//! can remove stale index entries:
//!
//! ```text
//! record = n u16 | n × (index id u8 | key len u16 | key) | payload
//! unique index entry:     index key            → primary key
//! non-unique index entry: index key ‖ primary  → primary key
//! ```
//! Index keys must be encoded prefix-free by the caller (fixed-width numbers,
//! terminated strings) so range scans over the index never mix values.

use std::cell::RefCell;
use std::collections::HashMap;
use std::ops::Bound;
use std::sync::Arc;

use crate::btree::{self, Tree};
use crate::error::{DxError, Result};
use crate::node::{self, LeafValue};
use crate::page::{MAX_KEY_LEN, PAGE_SIZE, PageId, USABLE, get_u16, get_u32, get_u64, put_u16};
use crate::txn::{PageReader, ReadTxn, WriteTxn};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum CollectionKind {
    /// Entities with secondary indexes: `u64` ids (8-byte big-endian keys, which
    /// advance the id sequence) or caller-defined byte ids (e.g. UTF-8 strings).
    Table = 1,
    /// Key-value store with caller-defined byte keys.
    Box = 2,
}

impl CollectionKind {
    pub fn from_u8(v: u8) -> Result<Self> {
        match v {
            1 => Ok(CollectionKind::Table),
            2 => Ok(CollectionKind::Box),
            _ => Err(DxError::InvalidArgument(format!(
                "unknown collection kind {v}"
            ))),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IndexInfo {
    pub id: u8,
    pub unique: bool,
    pub root: PageId,
    /// Tag of its nodes; follows from the names, not stored.
    pub(crate) tag: u32,
}

impl IndexInfo {
    pub(crate) fn tree(&self) -> Tree {
        Tree {
            root: self.root,
            tag: self.tag,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CollectionInfo {
    /// Shared so that copying an info (once per operation) never allocates.
    pub name: Arc<str>,
    pub kind: CollectionKind,
    pub root: PageId,
    /// Next id handed out by the sequence (tables only; starts at 1).
    pub next_id: u64,
    pub count: u64,
    pub indexes: Arc<[IndexInfo]>,
    /// Tag of the nodes that hold its records; follows from the name, not stored.
    pub(crate) tag: u32,
}

impl CollectionInfo {
    pub(crate) fn tree(&self) -> Tree {
        Tree {
            root: self.root,
            tag: self.tag,
        }
    }

    pub fn index(&self, id: u8) -> Option<&IndexInfo> {
        self.indexes.iter().find(|i| i.id == id)
    }

    fn encode(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(24 + self.indexes.len() * 6);
        out.push(1); // encoding version
        out.push(self.kind as u8);
        out.extend_from_slice(&self.root.to_le_bytes());
        out.extend_from_slice(&self.next_id.to_le_bytes());
        out.extend_from_slice(&self.count.to_le_bytes());
        out.extend_from_slice(&(self.indexes.len() as u16).to_le_bytes());
        for i in self.indexes.iter() {
            out.push(i.id);
            out.push(u8::from(i.unique));
            out.extend_from_slice(&i.root.to_le_bytes());
        }
        out
    }

    pub(crate) fn decode(name: &[u8], b: &[u8]) -> Result<Self> {
        let bad = || DxError::corrupt("catalog entry is malformed");
        if b.len() < 24 || b[0] != 1 {
            return Err(bad());
        }
        let n = get_u16(b, 22) as usize;
        if b.len() != 24 + n * 6 {
            return Err(bad());
        }
        let name = std::str::from_utf8(name).map_err(|_| bad())?;
        let indexes = (0..n)
            .map(|i| {
                let o = 24 + i * 6;
                IndexInfo {
                    id: b[o],
                    unique: b[o + 1] != 0,
                    root: get_u32(b, o + 2),
                    tag: node::tree_tag(name, Some(b[o])),
                }
            })
            .collect::<Vec<_>>()
            .into();
        Ok(Self {
            name: Arc::from(name),
            kind: CollectionKind::from_u8(b[1]).map_err(|_| bad())?,
            root: get_u32(b, 2),
            next_id: get_u64(b, 6),
            count: get_u64(b, 14),
            indexes,
            tag: node::tree_tag(name, None),
        })
    }
}

/// Catalog entries a transaction has read from the catalog tree. The tree only
/// changes when a write transaction commits, so within one transaction (one
/// snapshot) an entry read once stays valid; a write transaction's own changes
/// live in [`CatalogCache`] and are consulted first.
#[derive(Default)]
pub(crate) struct CatalogReads(RefCell<Vec<(Box<str>, Option<CollectionInfo>)>>);

impl CatalogReads {
    /// Bound on remembered entries (lookups are a linear scan).
    const MAX: usize = 64;

    fn get_or_load<R: PageReader>(&self, r: &R, name: &str) -> Result<Option<CollectionInfo>> {
        if let Some((_, info)) = self.0.borrow().iter().find(|(n, _)| &**n == name) {
            return Ok(info.clone());
        }
        let info = load(r, name)?;
        let mut entries = self.0.borrow_mut();
        if entries.len() < Self::MAX {
            entries.push((name.into(), info.clone()));
        }
        Ok(info)
    }
}

/// Scratch buffers a write transaction reuses across `put`/`delete` calls, so a
/// batch of records does not allocate per record.
#[derive(Default)]
pub(crate) struct WriteBufs {
    old: Vec<u8>,
    probe: Vec<u8>,
    record: Vec<u8>,
    entry: Vec<u8>,
}

/// Collection infos loaded or changed by the write transaction.
#[derive(Default)]
pub(crate) struct CatalogCache {
    /// `None` marks a dropped collection.
    entries: HashMap<String, Option<CollectionInfo>>,
    dirty: Vec<String>,
}

fn load<R: PageReader>(r: &R, name: &str) -> Result<Option<CollectionInfo>> {
    let mut buf = Vec::new();
    if btree::get(r, r.meta().catalog_root, name.as_bytes(), &mut buf)? {
        Ok(Some(CollectionInfo::decode(name.as_bytes(), &buf)?))
    } else {
        Ok(None)
    }
}

/// Writes changed collection infos into the catalog tree (called by commit).
pub(crate) fn flush(txn: &mut WriteTxn) -> Result<()> {
    let dirty = std::mem::take(&mut txn.catalog.dirty);
    for name in dirty {
        let entry = txn.catalog.entries.get(&name).cloned().flatten();
        let root = txn.meta_root();
        let tree = Tree {
            root,
            tag: node::CATALOG_TAG,
        };
        let r = match entry {
            Some(info) => btree::put(txn, tree, name.as_bytes(), &info.encode()).map(|_| ()),
            None => btree::delete(txn, root, name.as_bytes()).map(|_| ()),
        };
        if let Err(e) = r {
            txn.poison();
            return Err(e);
        }
    }
    Ok(())
}

// ------------------------------------------------------------------------------
// Copy of the catalog in the meta page
// ------------------------------------------------------------------------------

/// Every commit writes the meta page anyway, and all but its first bytes are unused:
/// `version u8 | pad u8 | n u16 | n × (name len u16 | entry len u16 | name | entry)`.
/// The copy is there for [`crate::repair`] only. Versions before 0.5.0 ignore it and
/// write zeros, so it is never older than the catalog next to it.
const COPY: usize = 32;
const COPY_CELLS: usize = COPY + 4;

/// Copies the catalog into the meta page when its root (`root`) is a leaf, which it
/// is up to some hundred collections; else leaves the page without a copy.
pub(crate) fn write_copy(meta: &mut [u8; PAGE_SIZE], root: &[u8; PAGE_SIZE]) {
    meta[COPY..COPY_CELLS].fill(0);
    if !node::is_leaf(&root[..]) {
        return;
    }
    let n = node::ncells(&root[..]);
    let mut o = COPY_CELLS;
    for i in 0..n {
        let name = node::key(&root[..], i);
        let LeafValue::Inline(entry) = node::leaf_value(&root[..], i) else {
            return;
        };
        let end = o + 4 + name.len() + entry.len();
        if end > USABLE {
            return;
        }
        put_u16(&mut meta[..], o, name.len() as u16);
        put_u16(&mut meta[..], o + 2, entry.len() as u16);
        meta[o + 4..o + 4 + name.len()].copy_from_slice(name);
        meta[o + 4 + name.len()..end].copy_from_slice(entry);
        o = end;
    }
    put_u16(&mut meta[..], COPY + 2, n as u16);
    meta[COPY] = 1;
}

/// The collections in the copy, `None` when the page holds none.
pub(crate) fn read_copy(meta: &[u8; PAGE_SIZE]) -> Option<Vec<CollectionInfo>> {
    if meta[COPY] != 1 {
        return None;
    }
    let mut out = Vec::new();
    let mut o = COPY_CELLS;
    for _ in 0..get_u16(&meta[..], COPY + 2) {
        let cell = meta.get(o..USABLE).filter(|c| c.len() >= 4)?;
        let name_end = 4 + get_u16(cell, 0) as usize;
        let end = name_end + get_u16(cell, 2) as usize;
        let entry = cell.get(name_end..end)?;
        out.push(CollectionInfo::decode(&cell[4..name_end], entry).ok()?);
        o += end;
    }
    Some(out)
}

// ------------------------------------------------------------------------------
// Record prefix
// ------------------------------------------------------------------------------

/// (index id, index key) pairs.
pub type IndexKeys<'a> = [(u8, &'a [u8])];

fn encode_record(out: &mut Vec<u8>, index_keys: &IndexKeys<'_>, payload: &[u8]) {
    out.clear();
    out.extend_from_slice(&(index_keys.len() as u16).to_le_bytes());
    for (id, k) in index_keys {
        out.push(*id);
        out.extend_from_slice(&(k.len() as u16).to_le_bytes());
        out.extend_from_slice(k);
    }
    out.extend_from_slice(payload);
}

/// Returns the stored index keys and the payload offset of a raw record.
/// Stored (index id, index key) pairs plus the payload offset.
type ParsedRecord<'a> = (Vec<(u8, &'a [u8])>, usize);

fn parse_record(raw: &[u8]) -> Result<ParsedRecord<'_>> {
    let bad = || DxError::corrupt("record prefix is malformed");
    if raw.len() < 2 {
        return Err(bad());
    }
    let n = get_u16(raw, 0) as usize;
    let mut keys = Vec::with_capacity(n);
    let mut o = 2;
    for _ in 0..n {
        if raw.len() < o + 3 {
            return Err(bad());
        }
        let id = raw[o];
        let len = get_u16(raw, o + 1) as usize;
        o += 3;
        if raw.len() < o + len {
            return Err(bad());
        }
        keys.push((id, &raw[o..o + len]));
        o += len;
    }
    Ok((keys, o))
}

pub(crate) fn payload_offset(raw: &[u8]) -> Result<usize> {
    parse_record(raw).map(|(_, o)| o)
}

/// The index tree key of an entry, built in `buf`.
fn index_entry_key<'a>(buf: &'a mut Vec<u8>, unique: bool, ik: &[u8], pk: &[u8]) -> &'a [u8] {
    buf.clear();
    buf.extend_from_slice(ik);
    if !unique {
        buf.extend_from_slice(pk);
    }
    buf
}

fn validate_name(name: &str) -> Result<()> {
    if name.is_empty() || name.len() > 255 {
        return Err(DxError::InvalidArgument(
            "collection names must be 1-255 bytes".into(),
        ));
    }
    Ok(())
}

// ------------------------------------------------------------------------------
// Read API (shared by both transaction types)
// ------------------------------------------------------------------------------

/// Read operations available on [`ReadTxn`] and [`WriteTxn`].
pub trait ReadOps {
    /// Collection metadata, `None` when it does not exist.
    fn collection(&self, name: &str) -> Result<Option<CollectionInfo>>;

    /// Every collection, ordered by name.
    fn collections(&self) -> Result<Vec<CollectionInfo>>;

    /// Copies the payload of `key` into `out`. Returns whether the key exists.
    fn get(&self, collection: &str, key: &[u8], out: &mut Vec<u8>) -> Result<bool>;

    fn contains(&self, collection: &str, key: &[u8]) -> Result<bool>;

    fn count(&self, collection: &str) -> Result<u64>;

    /// Visits records in key order (or reverse). `f(key, payload)` returns `false` to stop.
    fn scan<F>(
        &self,
        collection: &str,
        lower: Bound<&[u8]>,
        upper: Bound<&[u8]>,
        reverse: bool,
        f: F,
    ) -> Result<()>
    where
        F: FnMut(&[u8], &[u8]) -> Result<bool>;

    /// Visits index entries in index-key order. `f(index_key, primary_key)`.
    fn index_scan<F>(
        &self,
        collection: &str,
        index: u8,
        lower: Bound<&[u8]>,
        upper: Bound<&[u8]>,
        reverse: bool,
        f: F,
    ) -> Result<()>
    where
        F: FnMut(&[u8], &[u8]) -> Result<bool>;
}

fn require(info: Option<CollectionInfo>, name: &str) -> Result<CollectionInfo> {
    info.ok_or_else(|| DxError::CollectionNotFound(name.to_string()))
}

macro_rules! impl_read_ops {
    ($t:ty, $lookup:ident) => {
        impl ReadOps for $t {
            fn collection(&self, name: &str) -> Result<Option<CollectionInfo>> {
                self.$lookup(name)
            }

            fn collections(&self) -> Result<Vec<CollectionInfo>> {
                let mut names = Vec::new();
                btree::scan(
                    self,
                    self.meta().catalog_root,
                    Bound::Unbounded,
                    Bound::Unbounded,
                    false,
                    |k, _| {
                        names.push(String::from_utf8_lossy(k).into_owned());
                        Ok(true)
                    },
                )?;
                let mut out = Vec::with_capacity(names.len());
                for n in names {
                    if let Some(i) = self.$lookup(&n)? {
                        out.push(i);
                    }
                }
                out.extend(self.extra_collections(&out));
                out.sort_by(|a, b| a.name.cmp(&b.name));
                Ok(out)
            }

            fn get(&self, collection: &str, key: &[u8], out: &mut Vec<u8>) -> Result<bool> {
                let info = require(self.$lookup(collection)?, collection)?;
                if !btree::get(self, info.root, key, out)? {
                    return Ok(false);
                }
                let off = payload_offset(out)?;
                out.drain(..off);
                Ok(true)
            }

            fn contains(&self, collection: &str, key: &[u8]) -> Result<bool> {
                let info = require(self.$lookup(collection)?, collection)?;
                btree::contains(self, info.root, key)
            }

            fn count(&self, collection: &str) -> Result<u64> {
                Ok(require(self.$lookup(collection)?, collection)?.count)
            }

            fn scan<F>(
                &self,
                collection: &str,
                lower: Bound<&[u8]>,
                upper: Bound<&[u8]>,
                reverse: bool,
                mut f: F,
            ) -> Result<()>
            where
                F: FnMut(&[u8], &[u8]) -> Result<bool>,
            {
                let info = require(self.$lookup(collection)?, collection)?;
                btree::scan(self, info.root, lower, upper, reverse, |k, raw| {
                    let off = payload_offset(raw)?;
                    f(k, &raw[off..])
                })
            }

            fn index_scan<F>(
                &self,
                collection: &str,
                index: u8,
                lower: Bound<&[u8]>,
                upper: Bound<&[u8]>,
                reverse: bool,
                mut f: F,
            ) -> Result<()>
            where
                F: FnMut(&[u8], &[u8]) -> Result<bool>,
            {
                let info = require(self.$lookup(collection)?, collection)?;
                let idx = info
                    .index(index)
                    .cloned()
                    .ok_or_else(|| DxError::IndexNotFound {
                        collection: collection.to_string(),
                        index,
                    })?;
                if idx.unique {
                    btree::scan(self, idx.root, lower, upper, reverse, |k, pk| f(k, pk))
                } else {
                    // Entry keys are `ik ‖ pk`; bounds on `ik` must cover every pk suffix.
                    let upper_owned: Option<Vec<u8>> = match upper {
                        Bound::Included(u) => Some(prefix_successor(u)),
                        _ => None,
                    };
                    let upper = match (&upper_owned, upper) {
                        (Some(s), _) if s.is_empty() => Bound::Unbounded,
                        (Some(s), _) => Bound::Excluded(s.as_slice()),
                        (None, b) => b,
                    };
                    let lower_owned: Option<Vec<u8>> = match lower {
                        Bound::Excluded(l) => Some(prefix_successor(l)),
                        _ => None,
                    };
                    let lower = match (&lower_owned, lower) {
                        (Some(s), _) if s.is_empty() => return Ok(()),
                        (Some(s), _) => Bound::Included(s.as_slice()),
                        (None, b) => b,
                    };
                    btree::scan(self, idx.root, lower, upper, reverse, |k, pk| {
                        if k.len() < pk.len() {
                            return Err(DxError::corrupt(
                                "index entry shorter than its primary key",
                            ));
                        }
                        f(&k[..k.len() - pk.len()], pk)
                    })
                }
            }
        }
    };
}

/// Smallest byte string greater than every string that starts with `p`
/// (empty when no such string exists, i.e. `p` is all `0xff`).
fn prefix_successor(p: &[u8]) -> Vec<u8> {
    let mut s = p.to_vec();
    while let Some(last) = s.pop() {
        if last != 0xff {
            s.push(last + 1);
            return s;
        }
    }
    Vec::new()
}

impl ReadTxn {
    fn lookup_collection(&self, name: &str) -> Result<Option<CollectionInfo>> {
        self.catalog_reads.get_or_load(self, name)
    }

    fn extra_collections(&self, _known: &[CollectionInfo]) -> Vec<CollectionInfo> {
        Vec::new()
    }
}

impl WriteTxn {
    fn lookup_collection(&self, name: &str) -> Result<Option<CollectionInfo>> {
        match self.catalog.entries.get(name) {
            Some(e) => Ok(e.clone()),
            None => self.catalog_reads.get_or_load(self, name),
        }
    }

    /// Collections created in this transaction (not yet in the catalog tree).
    fn extra_collections(&self, known: &[CollectionInfo]) -> Vec<CollectionInfo> {
        self.catalog
            .entries
            .values()
            .flatten()
            .filter(|i| !known.iter().any(|k| k.name == i.name))
            .cloned()
            .collect()
    }
}

impl_read_ops!(ReadTxn, lookup_collection);
impl_read_ops!(WriteTxn, lookup_collection);

// ------------------------------------------------------------------------------
// Write API
// ------------------------------------------------------------------------------

impl WriteTxn {
    pub(crate) fn meta_root(&self) -> PageId {
        PageReader::meta(self).catalog_root
    }

    fn info(&self, name: &str) -> Result<CollectionInfo> {
        require(self.lookup_collection(name)?, name)
    }

    /// Moves the root of a collection (`index == None`) or of one of its indexes.
    pub(crate) fn set_root(
        &mut self,
        collection: &str,
        index: Option<u8>,
        root: PageId,
    ) -> Result<()> {
        let mut info = self.info(collection)?;
        match index {
            None => info.root = root,
            Some(id) => {
                let mut indexes = info.indexes.to_vec();
                let idx = indexes.iter_mut().find(|i| i.id == id).ok_or_else(|| {
                    DxError::IndexNotFound {
                        collection: collection.to_string(),
                        index: id,
                    }
                })?;
                idx.root = root;
                info.indexes = indexes.into();
            }
        }
        self.store_info(collection, Some(info));
        Ok(())
    }

    fn store_info(&mut self, name: &str, info: Option<CollectionInfo>) {
        match self.catalog.entries.get_mut(name) {
            Some(slot) => *slot = info,
            None => {
                self.catalog.entries.insert(name.to_string(), info);
            }
        }
        if !self.catalog.dirty.iter().any(|d| d == name) {
            self.catalog.dirty.push(name.to_string());
        }
    }

    /// Opens a collection, creating it when missing.
    pub fn create_collection(
        &mut self,
        name: &str,
        kind: CollectionKind,
    ) -> Result<CollectionInfo> {
        validate_name(name)?;
        self.ensure_usable()?;
        if let Some(info) = self.lookup_collection(name)? {
            if info.kind != kind {
                return Err(DxError::CollectionKindMismatch(name.to_string()));
            }
            return Ok(info);
        }
        self.mutate(|t| {
            let tag = node::tree_tag(name, None);
            let root = btree::create(t, tag)?;
            let info = CollectionInfo {
                name: Arc::from(name),
                kind,
                root,
                next_id: 1,
                count: 0,
                indexes: Arc::from([]),
                tag,
            };
            t.store_info(name, Some(info.clone()));
            Ok(info)
        })
    }

    /// Deletes a collection and all of its pages. Returns whether it existed.
    pub fn drop_collection(&mut self, name: &str) -> Result<bool> {
        self.ensure_usable()?;
        let Some(info) = self.lookup_collection(name)? else {
            return Ok(false);
        };
        self.mutate(|t| {
            for idx in info.indexes.iter() {
                btree::destroy(t, idx.root)?;
            }
            btree::destroy(t, info.root)?;
            t.store_info(name, None);
            Ok(true)
        })
    }

    /// Adds a secondary index. Existing records are not indexed: re-`put` them with
    /// their index keys to backfill.
    pub fn create_index(&mut self, collection: &str, index: u8, unique: bool) -> Result<()> {
        self.ensure_usable()?;
        let mut info = self.info(collection)?;
        if let Some(existing) = info.index(index) {
            if existing.unique != unique {
                return Err(DxError::InvalidArgument(format!(
                    "index {index} of {collection} exists with a different uniqueness"
                )));
            }
            return Ok(());
        }
        self.mutate(|t| {
            let tag = node::tree_tag(collection, Some(index));
            let root = btree::create(t, tag)?;
            let mut indexes = info.indexes.to_vec();
            indexes.push(IndexInfo {
                id: index,
                unique,
                root,
                tag,
            });
            info.indexes = indexes.into();
            t.store_info(collection, Some(info));
            Ok(())
        })
    }

    pub fn drop_index(&mut self, collection: &str, index: u8) -> Result<bool> {
        self.ensure_usable()?;
        let mut info = self.info(collection)?;
        let Some(pos) = info.indexes.iter().position(|i| i.id == index) else {
            return Ok(false);
        };
        self.mutate(|t| {
            let mut indexes = info.indexes.to_vec();
            let idx = indexes.remove(pos);
            info.indexes = indexes.into();
            btree::destroy(t, idx.root)?;
            t.store_info(collection, Some(info));
            Ok(true)
        })
    }

    /// Reserves `n` consecutive ids from a table's sequence and returns the first.
    pub fn next_ids(&mut self, collection: &str, n: u64) -> Result<u64> {
        self.ensure_usable()?;
        let mut info = self.info(collection)?;
        if info.kind != CollectionKind::Table {
            return Err(DxError::CollectionKindMismatch(collection.to_string()));
        }
        let first = info.next_id;
        info.next_id = first
            .checked_add(n)
            .ok_or_else(|| DxError::InvalidArgument("id sequence exhausted".into()))?;
        self.store_info(collection, Some(info));
        Ok(first)
    }

    /// Makes a table's sequence continue at `next` or later.
    pub(crate) fn raise_next_id(&mut self, collection: &str, next: u64) -> Result<()> {
        let mut info = self.info(collection)?;
        if info.kind == CollectionKind::Table && info.next_id < next {
            info.next_id = next;
            self.store_info(collection, Some(info));
        }
        Ok(())
    }

    /// Inserts or replaces a record. Returns `true` when a record was replaced.
    /// Unique violations are detected before anything changes, so the transaction
    /// stays usable after such an error.
    pub fn put(
        &mut self,
        collection: &str,
        key: &[u8],
        payload: &[u8],
        index_keys: &IndexKeys<'_>,
    ) -> Result<bool> {
        let mut bufs = std::mem::take(&mut self.bufs);
        let r = self.put_with(&mut bufs, collection, key, payload, index_keys);
        self.bufs = bufs;
        r
    }

    fn put_with(
        &mut self,
        bufs: &mut WriteBufs,
        collection: &str,
        key: &[u8],
        payload: &[u8],
        index_keys: &IndexKeys<'_>,
    ) -> Result<bool> {
        let WriteBufs {
            old,
            probe,
            record,
            entry,
        } = bufs;
        self.ensure_usable()?;
        btree::validate_key(key)?;
        let mut info = self.info(collection)?;
        if index_keys.len() > u16::MAX as usize {
            return Err(DxError::InvalidArgument("too many index keys".into()));
        }
        for &(id, ik) in index_keys {
            let idx = info.index(id).ok_or_else(|| DxError::IndexNotFound {
                collection: collection.to_string(),
                index: id,
            })?;
            let entry_len = if idx.unique {
                ik.len()
            } else {
                ik.len() + key.len()
            };
            if ik.is_empty() {
                return Err(DxError::EmptyKey);
            }
            if entry_len > MAX_KEY_LEN {
                return Err(DxError::KeyTooLarge(entry_len));
            }
        }

        // Every put of an 8-byte key advances `next_id` past it, so a table key at
        // or beyond `next_id` cannot be stored yet: no old record to look up.
        let fresh = info.kind == CollectionKind::Table
            && key
                .first_chunk::<8>()
                .is_some_and(|k| key.len() == 8 && u64::from_be_bytes(*k) >= info.next_id);
        let old_keys: Vec<(u8, &[u8])> =
            if !info.indexes.is_empty() && !fresh && btree::get(self, info.root, key, old)? {
                parse_record(old)?.0
            } else {
                Vec::new()
            };

        // Bit i set: unique entry i already maps to this record (seen by the probe),
        // so writing it again would change nothing.
        let mut present: u128 = 0;
        for (i, &(id, ik)) in index_keys.iter().enumerate() {
            if let Some(idx) = info.index(id).filter(|i| i.unique)
                && btree::get(self, idx.root, ik, probe)?
            {
                if probe.as_slice() != key {
                    return Err(DxError::UniqueViolation {
                        collection: collection.to_string(),
                        index: id,
                    });
                }
                if i < 128 {
                    present |= 1 << i;
                }
            }
        }

        self.mutate(|t| {
            for &(id, ok) in &old_keys {
                if index_keys.iter().any(|&(nid, nk)| nid == id && nk == ok) {
                    continue; // re-put below as an upsert
                }
                if let Some(idx) = info.index(id) {
                    remove_index_entry(t, idx, ok, key, probe, entry)?;
                }
            }

            encode_record(record, index_keys, payload);
            let replaced = btree::put_hinted(t, info.tree(), key, record, fresh)?;

            for (i, &(id, ik)) in index_keys.iter().enumerate() {
                if i < 128 && present & (1 << i) != 0 {
                    continue;
                }
                if let Some(idx) = info.index(id) {
                    btree::put(
                        t,
                        idx.tree(),
                        index_entry_key(entry, idx.unique, ik, key),
                        key,
                    )?;
                }
            }

            if !replaced {
                info.count += 1;
            }
            if info.kind == CollectionKind::Table && key.len() == 8 {
                let mut a = [0u8; 8];
                a.copy_from_slice(key);
                let id = u64::from_be_bytes(a);
                if id >= info.next_id {
                    info.next_id = id.saturating_add(1);
                }
            }
            t.store_info(collection, Some(info));
            Ok(replaced)
        })
    }

    /// Deletes a record. Returns whether it existed.
    pub fn delete(&mut self, collection: &str, key: &[u8]) -> Result<bool> {
        let mut bufs = std::mem::take(&mut self.bufs);
        let r = self.delete_with(&mut bufs, collection, key);
        self.bufs = bufs;
        r
    }

    fn delete_with(&mut self, bufs: &mut WriteBufs, collection: &str, key: &[u8]) -> Result<bool> {
        let WriteBufs {
            old, probe, entry, ..
        } = bufs;
        self.ensure_usable()?;
        let mut info = self.info(collection)?;
        let old_keys: Vec<(u8, &[u8])> = if info.indexes.is_empty() {
            Vec::new()
        } else if btree::get(self, info.root, key, old)? {
            parse_record(old)?.0
        } else {
            return Ok(false);
        };
        self.mutate(|t| {
            for &(id, ok) in &old_keys {
                if let Some(idx) = info.index(id) {
                    remove_index_entry(t, idx, ok, key, probe, entry)?;
                }
            }
            let found = btree::delete(t, info.root, key)?;
            if found {
                info.count = info.count.saturating_sub(1);
                t.store_info(collection, Some(info));
            }
            Ok(found)
        })
    }

    /// Removes every record (and index entry); keeps the collection and its sequence.
    /// Returns how many records were removed.
    pub fn clear(&mut self, collection: &str) -> Result<u64> {
        self.ensure_usable()?;
        let mut info = self.info(collection)?;
        self.mutate(|t| {
            btree::clear(t, info.tree())?;
            for idx in info.indexes.iter() {
                btree::clear(t, idx.tree())?;
            }
            let removed = info.count;
            info.count = 0;
            t.store_info(collection, Some(info));
            Ok(removed)
        })
    }
}

fn remove_index_entry(
    t: &mut WriteTxn,
    idx: &IndexInfo,
    ik: &[u8],
    pk: &[u8],
    owner: &mut Vec<u8>,
    entry: &mut Vec<u8>,
) -> Result<()> {
    if idx.unique {
        // Only remove the entry if it still points at this record (an index may have
        // been dropped and recreated, leaving stale keys in old records).
        if btree::get(t, idx.root, ik, owner)? && owner.as_slice() == pk {
            btree::delete(t, idx.root, ik)?;
        }
    } else {
        btree::delete(t, idx.root, index_entry_key(entry, false, ik, pk))?;
    }
    Ok(())
}
