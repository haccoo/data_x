//! Page cache holding decoded (verified/decrypted) immutable page versions.
//!
//! Entries are keyed by `(page id, version)` where the version is the WAL frame
//! number the page was read from, or [`MAIN_FILE`] for the copy in the main file.
//! Keying by version lets snapshot readers and the writer share the cache safely.
//! Eviction uses the CLOCK algorithm (an LRU approximation without list upkeep).

use std::sync::Arc;

use crate::page::{PAGE_SIZE, PageId};
use crate::util::IdMap;

pub const MAIN_FILE: u64 = 0;

pub type SharedPage = Arc<[u8; PAGE_SIZE]>;

struct Slot {
    key: (PageId, u64),
    page: SharedPage,
    referenced: bool,
}

pub struct PageCache {
    capacity: usize,
    slots: Vec<Slot>,
    index: IdMap<(PageId, u64), usize>,
    hand: usize,
}

impl PageCache {
    pub fn new(capacity: usize) -> Self {
        let capacity = capacity.max(16);
        Self {
            capacity,
            slots: Vec::with_capacity(capacity),
            index: IdMap::with_capacity_and_hasher(capacity, Default::default()),
            hand: 0,
        }
    }

    /// Forgets every page with an id of `first` or more (the file shrank).
    pub fn drop_from(&mut self, first: PageId) {
        let gone: Vec<(PageId, u64)> = self
            .index
            .keys()
            .copied()
            .filter(|&(id, _)| id >= first)
            .collect();
        for (id, version) in gone {
            self.remove(id, version);
        }
    }

    pub fn get(&mut self, id: PageId, version: u64) -> Option<SharedPage> {
        let &i = self.index.get(&(id, version))?;
        let slot = &mut self.slots[i];
        slot.referenced = true;
        Some(Arc::clone(&slot.page))
    }

    pub fn insert(&mut self, id: PageId, version: u64, page: SharedPage) {
        let key = (id, version);
        if let Some(&i) = self.index.get(&key) {
            self.slots[i].page = page;
            self.slots[i].referenced = true;
            return;
        }
        if self.slots.len() < self.capacity {
            self.index.insert(key, self.slots.len());
            self.slots.push(Slot {
                key,
                page,
                referenced: true,
            });
            return;
        }
        // CLOCK: skip referenced slots once (clearing their bit), evict the first cold one.
        loop {
            let slot = &mut self.slots[self.hand];
            if slot.referenced {
                slot.referenced = false;
                self.hand = (self.hand + 1) % self.capacity;
                continue;
            }
            self.index.remove(&slot.key);
            *slot = Slot {
                key,
                page,
                referenced: true,
            };
            self.index.insert(key, self.hand);
            self.hand = (self.hand + 1) % self.capacity;
            return;
        }
    }

    /// Drops one cached version (used when the main-file copy of a page changes).
    pub fn remove(&mut self, id: PageId, version: u64) {
        let Some(i) = self.index.remove(&(id, version)) else {
            return;
        };
        let last = self.slots.len() - 1;
        self.slots.swap_remove(i);
        if i != last {
            let moved = self.slots[i].key;
            self.index.insert(moved, i);
        }
        if self.hand >= self.slots.len() {
            self.hand = 0;
        }
    }

    pub fn clear(&mut self) {
        self.slots.clear();
        self.index.clear();
        self.hand = 0;
    }

    pub fn len(&self) -> usize {
        self.slots.len()
    }
}
