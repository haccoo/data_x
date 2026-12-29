//! Transactions at the page level.
//!
//! * [`ReadTxn`]: a snapshot (`max_frame` + meta at begin). Never blocks the writer
//!   and never sees later commits.
//! * [`WriteTxn`]: the single writer. Modified pages live in a private dirty map until
//!   commit appends them to the WAL in one write; readers keep seeing old versions.

use std::cell::RefCell;
use std::ops::Deref;
use std::sync::Arc;
use std::sync::atomic::Ordering;

use crate::cache::SharedPage;
use crate::catalog::{CatalogCache, CatalogReads, WriteBufs};
use crate::db::{Durability, Shared, lock, write};
use crate::error::{DxError, Result};
use crate::header::Meta;
use crate::page::{
    META_PAGE, PAGE_SIZE, PageBuf, PageId, USABLE, get_u32, kind, new_page, put_u32,
};
use crate::util::IdMap;

/// A page borrowed from the writer's dirty map or shared from the cache.
pub enum PageRef<'a> {
    Shared(SharedPage),
    Borrowed(&'a [u8; PAGE_SIZE]),
}

impl Deref for PageRef<'_> {
    type Target = [u8; PAGE_SIZE];
    fn deref(&self) -> &Self::Target {
        match self {
            PageRef::Shared(p) => p,
            PageRef::Borrowed(p) => p,
        }
    }
}

/// Pages a transaction has already read, by id. A transaction's snapshot never
/// changes while it lives, so a page read once stays valid until it ends (a
/// writer's own changes live in its dirty map, which is consulted first).
/// Direct-mapped, so it is bounded and needs no hashing; a slot collision only
/// means the page is fetched from the shared cache again.
#[derive(Default)]
struct PageMemo(RefCell<Option<Box<MemoSlots>>>);

const MEMO_SLOTS: usize = 256;
type MemoSlots = [Option<(PageId, SharedPage)>; MEMO_SLOTS];

impl PageMemo {
    #[inline]
    fn get(&self, id: PageId) -> Option<SharedPage> {
        match self.0.borrow().as_deref()?[id as usize % MEMO_SLOTS] {
            Some((slot, ref page)) if slot == id => Some(Arc::clone(page)),
            _ => None,
        }
    }

    #[inline]
    fn put(&self, id: PageId, page: &SharedPage) {
        let mut memo = self.0.borrow_mut();
        let slots = memo.get_or_insert_with(|| Box::new(std::array::from_fn(|_| None)));
        slots[id as usize % MEMO_SLOTS] = Some((id, Arc::clone(page)));
    }
}

pub(crate) trait PageReader {
    fn page(&self, id: PageId) -> Result<PageRef<'_>>;
    fn meta(&self) -> &Meta;
}

pub(crate) trait PageWriter: PageReader {
    fn page_mut(&mut self, id: PageId) -> Result<&mut [u8; PAGE_SIZE]>;
    /// Allocates a page; its buffer is zeroed and already dirty.
    fn alloc(&mut self) -> Result<PageId>;
    fn free(&mut self, id: PageId) -> Result<()>;
}

// ---------------------------------------------------------------------------------
// Read transaction
// ---------------------------------------------------------------------------------

pub struct ReadTxn {
    shared: Arc<Shared>,
    meta: Meta,
    max_frame: u64,
    pub(crate) catalog_reads: CatalogReads,
    memo: PageMemo,
}

impl ReadTxn {
    pub(crate) fn new(shared: Arc<Shared>, meta: Meta, max_frame: u64) -> Self {
        Self {
            shared,
            meta,
            max_frame,
            catalog_reads: CatalogReads::default(),
            memo: PageMemo::default(),
        }
    }

    pub(crate) fn shared(&self) -> &Shared {
        &self.shared
    }

    pub(crate) fn max_frame(&self) -> u64 {
        self.max_frame
    }

    /// Id of the last transaction visible to this snapshot.
    pub fn txn_id(&self) -> u64 {
        self.meta.txn_id
    }
}

impl Drop for ReadTxn {
    fn drop(&mut self) {
        self.shared.leave_reader(self.max_frame);
    }
}

impl PageReader for ReadTxn {
    fn page(&self, id: PageId) -> Result<PageRef<'_>> {
        if let Some(p) = self.memo.get(id) {
            return Ok(PageRef::Shared(p));
        }
        if id >= self.meta.page_count {
            return Err(DxError::corrupt(format!("page {id} is out of range")));
        }
        let p = self.shared.read_page(id, self.max_frame)?;
        self.memo.put(id, &p);
        Ok(PageRef::Shared(p))
    }

    fn meta(&self) -> &Meta {
        &self.meta
    }
}

// ---------------------------------------------------------------------------------
// Write transaction
// ---------------------------------------------------------------------------------

pub struct WriteTxn {
    shared: Arc<Shared>,
    meta: Meta,
    base_meta: Meta,
    max_frame: u64,
    dirty: IdMap<PageId, PageBuf>,
    pub(crate) catalog: CatalogCache,
    pub(crate) catalog_reads: CatalogReads,
    pub(crate) bufs: WriteBufs,
    /// Set when a mutation failed half-way; the transaction can only roll back.
    poisoned: bool,
    finished: bool,
    frame_buf: Vec<u8>,
    memo: PageMemo,
}

impl WriteTxn {
    pub(crate) fn new(shared: Arc<Shared>, meta: Meta, max_frame: u64) -> Self {
        Self {
            shared,
            meta,
            base_meta: meta,
            max_frame,
            dirty: IdMap::default(),
            catalog: CatalogCache::default(),
            catalog_reads: CatalogReads::default(),
            bufs: WriteBufs::default(),
            poisoned: false,
            finished: false,
            frame_buf: Vec::new(),
            memo: PageMemo::default(),
        }
    }

    pub(crate) fn ensure_usable(&self) -> Result<()> {
        if self.poisoned {
            return Err(DxError::InvalidArgument(
                "transaction failed earlier and must be rolled back".into(),
            ));
        }
        Ok(())
    }

    /// Runs a mutation; any error from inside it poisons the transaction, because the
    /// in-memory pages may be half-updated.
    pub(crate) fn mutate<T>(&mut self, f: impl FnOnce(&mut Self) -> Result<T>) -> Result<T> {
        self.ensure_usable()?;
        let r = f(self);
        if r.is_err() {
            self.poisoned = true;
        }
        r
    }

    /// Commits and fsyncs according to the database [`Durability`]. Returns the
    /// id of the committed transaction (the snapshot's id when nothing changed).
    pub fn commit(self) -> Result<u64> {
        let sync = self.shared.options.durability == Durability::Full;
        self.commit_with(sync)
    }

    /// Commits; `sync == false` defers the fsync to a later [`crate::Database::sync`]
    /// (group commit). Readers see the data as soon as this returns.
    pub fn commit_with(mut self, sync: bool) -> Result<u64> {
        self.ensure_usable()?;
        crate::catalog::flush(&mut self)?;
        if self.dirty.is_empty() && self.meta == self.base_meta {
            return Ok(self.base_meta.txn_id); // read-only use of the writer: nothing to log
        }

        self.meta.txn_id = self.base_meta.txn_id + 1;
        let mut meta_page = new_page();
        self.meta.encode_into(&mut meta_page);
        crate::catalog::write_copy(&mut meta_page, &*self.page(self.meta.catalog_root)?);
        self.dirty.insert(META_PAGE, meta_page);

        // Seal copies; keep the plain pages for the cache. Meta goes last (commit frame).
        let mut ids: Vec<PageId> = self
            .dirty
            .keys()
            .copied()
            .filter(|&id| id != META_PAGE)
            .collect();
        ids.sort_unstable();
        ids.push(META_PAGE);

        // Plain pages stay in `dirty` (they go to the cache below); each one is
        // copied once into its WAL frame and sealed there.
        let mut frames: Vec<(PageId, &[u8; PAGE_SIZE])> = Vec::with_capacity(ids.len());
        for &id in &ids {
            let page = self
                .dirty
                .get(&id)
                .ok_or_else(|| DxError::corrupt("dirty page vanished"))?;
            frames.push((id, &**page));
        }
        let cipher = &*self.shared.cipher;
        let numbers = {
            let mut wal = lock(&self.shared.wal)?;
            wal.append(
                &self.shared.wal_file,
                &mut self.frame_buf,
                &frames,
                |id, payload| cipher.seal(id, payload),
                self.meta.page_count,
                self.meta.txn_id,
            )?
        };
        if sync {
            self.shared.sync_wal()?;
        }

        let max_frame = *numbers.last().unwrap_or(&self.max_frame);
        {
            let mut st = write(&self.shared.state)?;
            for (&id, &frame) in ids.iter().zip(&numbers) {
                st.index.insert(id, frame);
            }
            st.max_frame = max_frame;
            st.meta = self.meta;
        }
        {
            let mut cache = lock(&self.shared.cache)?;
            for (&id, &frame) in ids.iter().zip(&numbers) {
                if let Some(p) = self.dirty.remove(&id) {
                    cache.insert(id, frame, Arc::from(p));
                }
            }
        }

        // The checkpoint runs on the engine's checkpoint thread: commits and
        // readers never wait for its fsyncs.
        self.shared.maybe_request_checkpoint(max_frame)?;
        Ok(self.meta.txn_id)
    }

    /// Discards every change.
    pub fn rollback(mut self) {
        self.dirty.clear();
    }

    pub fn txn_id(&self) -> u64 {
        self.base_meta.txn_id
    }

    pub fn is_poisoned(&self) -> bool {
        self.poisoned
    }

    pub(crate) fn poison(&mut self) {
        self.poisoned = true;
    }
}

impl Drop for WriteTxn {
    fn drop(&mut self) {
        if !self.finished {
            self.finished = true;
            self.shared.release_writer();
        }
    }
}

impl WriteTxn {
    pub(crate) fn set_catalog_root(&mut self, id: PageId) {
        self.meta.catalog_root = id;
    }

    /// Ends a compaction: pages from `page_count` on are no longer part of the
    /// database and the freelist is empty (every page below is in use).
    pub(crate) fn finish_compaction(&mut self, page_count: u32) {
        self.meta.page_count = page_count;
        self.meta.freelist_head = 0;
        self.meta.freelist_count = 0;
        self.dirty.retain(|&id, _| id < page_count);
    }
}

impl PageReader for WriteTxn {
    fn page(&self, id: PageId) -> Result<PageRef<'_>> {
        if let Some(p) = self.dirty.get(&id) {
            return Ok(PageRef::Borrowed(p));
        }
        if let Some(p) = self.memo.get(id) {
            return Ok(PageRef::Shared(p));
        }
        if id >= self.meta.page_count {
            return Err(DxError::corrupt(format!("page {id} is out of range")));
        }
        let p = self.shared.read_page(id, self.max_frame)?;
        self.memo.put(id, &p);
        Ok(PageRef::Shared(p))
    }

    fn meta(&self) -> &Meta {
        &self.meta
    }
}

/// Freelist trunk: kind u8 | pad[3] | next u32 | count u32 | ids u32...
pub(crate) const FL_NEXT: usize = 4;
pub(crate) const FL_COUNT: usize = 8;
pub(crate) const FL_IDS: usize = 12;
const FL_CAPACITY: usize = (USABLE - FL_IDS) / 4;

impl PageWriter for WriteTxn {
    fn page_mut(&mut self, id: PageId) -> Result<&mut [u8; PAGE_SIZE]> {
        if !self.dirty.contains_key(&id) {
            if id >= self.meta.page_count {
                return Err(DxError::corrupt(format!("page {id} is out of range")));
            }
            let shared = match self.memo.get(id) {
                Some(p) => p,
                None => self.shared.read_page(id, self.max_frame)?,
            };
            let mut copy = new_page();
            copy.copy_from_slice(&shared[..]);
            self.dirty.insert(id, copy);
        }
        self.dirty
            .get_mut(&id)
            .map(|b| &mut **b)
            .ok_or_else(|| DxError::corrupt("dirty page vanished"))
    }

    fn alloc(&mut self) -> Result<PageId> {
        let head = self.meta.freelist_head;
        let id = if head != 0 {
            let trunk = self.page_mut(head)?;
            let count = get_u32(&trunk[..], FL_COUNT) as usize;
            let id = if count > 0 {
                let id = get_u32(&trunk[..], FL_IDS + (count - 1) * 4);
                put_u32(&mut trunk[..], FL_COUNT, (count - 1) as u32);
                id
            } else {
                // Empty trunk: hand out the trunk page itself.
                let next = get_u32(&trunk[..], FL_NEXT);
                self.meta.freelist_head = next;
                head
            };
            self.meta.freelist_count = self.meta.freelist_count.saturating_sub(1);
            id
        } else {
            let id = self.meta.page_count;
            if id == u32::MAX {
                return Err(DxError::InvalidArgument(
                    "database reached the maximum page count".into(),
                ));
            }
            self.meta.page_count += 1;
            id
        };
        self.dirty.insert(id, new_page());
        Ok(id)
    }

    fn free(&mut self, id: PageId) -> Result<()> {
        if id <= META_PAGE || id >= self.meta.page_count {
            return Err(DxError::corrupt(format!("freeing invalid page {id}")));
        }
        let head = self.meta.freelist_head;
        if head != 0 {
            let trunk = self.page_mut(head)?;
            let count = get_u32(&trunk[..], FL_COUNT) as usize;
            if count < FL_CAPACITY {
                put_u32(&mut trunk[..], FL_IDS + count * 4, id);
                put_u32(&mut trunk[..], FL_COUNT, (count + 1) as u32);
                self.meta.freelist_count += 1;
                self.dirty.remove(&id);
                return Ok(());
            }
        }
        // No trunk or trunk full: the freed page becomes the new trunk.
        let mut page = new_page();
        page[0] = kind::FREELIST;
        put_u32(&mut page[..], FL_NEXT, head);
        put_u32(&mut page[..], FL_COUNT, 0);
        self.dirty.insert(id, page);
        self.meta.freelist_head = id;
        self.meta.freelist_count += 1;
        Ok(())
    }
}

/// Marks the shared database poisoned flag as observed (helper for tests).
#[allow(dead_code)]
pub(crate) fn is_db_poisoned(shared: &Shared) -> bool {
    shared.poisoned.load(Ordering::Acquire)
}
