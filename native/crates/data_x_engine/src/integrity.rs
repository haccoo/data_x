//! Full structural verification of a snapshot: every B+Tree (catalog, collections,
//! indexes), overflow chain and freelist page is visited, and every page id below
//! `page_count` must be used exactly once.

use std::ops::Bound;

use crate::btree;
use crate::catalog::{CollectionInfo, ReadOps};
use crate::error::{DxError, Result};
use crate::node::{self, LeafValue};
use crate::page::{HEADER_PAGE, META_PAGE, PageId, USABLE, get_u32, kind};
use crate::txn::{PageReader, ReadTxn};

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct IntegrityReport {
    pub pages: u32,
    pub tree_pages: u32,
    pub overflow_pages: u32,
    pub free_pages: u32,
    pub collections: usize,
    pub records: u64,
    /// Tree pages without the tag of their tree: last written before 0.5.0.
    pub untagged_pages: u32,
}

struct Checker<'a> {
    r: &'a ReadTxn,
    owner: Vec<u8>,
    report: IntegrityReport,
}

const UNUSED: u8 = 0;
const USED: u8 = 1;

impl Checker<'_> {
    fn claim(&mut self, id: PageId, what: &str) -> Result<()> {
        let slot = self.owner.get_mut(id as usize).ok_or_else(|| {
            DxError::corrupt(format!("{what} references page {id} beyond page_count"))
        })?;
        if *slot != UNUSED {
            return Err(DxError::corrupt(format!(
                "page {id} is used twice (again as {what})"
            )));
        }
        *slot = USED;
        Ok(())
    }

    /// Returns (entries, leaf depth).
    fn tree(
        &mut self,
        root: PageId,
        tag: u32,
        lo: Option<Vec<u8>>,
        hi: Option<Vec<u8>>,
        depth: usize,
    ) -> Result<(u64, usize)> {
        if depth > 32 {
            return Err(DxError::corrupt("tree is too deep"));
        }
        self.claim(root, "tree node")?;
        self.report.tree_pages += 1;
        let p = self.r.page(root)?;
        self.report.untagged_pages += u32::from(node::tag(&p[..]) != tag);
        let n = node::ncells(&p[..]);
        let keys: Vec<Vec<u8>> = (0..n).map(|i| node::key(&p[..], i).to_vec()).collect();
        for w in keys.windows(2) {
            if w[0] >= w[1] {
                return Err(DxError::corrupt(format!(
                    "keys out of order in page {root}"
                )));
            }
        }
        if let (Some(lo), Some(first)) = (&lo, keys.first())
            && first < lo
        {
            return Err(DxError::corrupt(format!(
                "page {root} has a key below its separator"
            )));
        }
        if let (Some(hi), Some(last)) = (&hi, keys.last())
            && last >= hi
        {
            return Err(DxError::corrupt(format!(
                "page {root} has a key above its separator"
            )));
        }
        if node::used_space(&p[..]) > USABLE {
            return Err(DxError::corrupt(format!(
                "page {root} overflows its usable area"
            )));
        }

        if node::is_leaf(&p[..]) {
            let mut chains = Vec::new();
            for i in 0..n {
                if let LeafValue::Overflow { head, len } = node::leaf_value(&p[..], i) {
                    chains.push((head, len));
                }
            }
            drop(p);
            for (head, len) in chains {
                self.overflow(head, len)?;
            }
            return Ok((n as u64, depth));
        }
        if !node::is_internal(&p[..]) {
            return Err(DxError::corrupt(format!("page {root} is not a tree node")));
        }
        let children: Vec<PageId> = (0..=n).map(|i| node::child(&p[..], i)).collect();
        drop(p);
        let mut total = 0;
        let mut leaf_depth = None;
        for (i, c) in children.into_iter().enumerate() {
            let clo = if i == 0 {
                lo.clone()
            } else {
                Some(keys[i - 1].clone())
            };
            let chi = if i == n {
                hi.clone()
            } else {
                Some(keys[i].clone())
            };
            let (count, d) = self.tree(c, tag, clo, chi, depth + 1)?;
            if *leaf_depth.get_or_insert(d) != d {
                return Err(DxError::corrupt(format!(
                    "leaves under page {root} have different depths"
                )));
            }
            total += count;
        }
        Ok((total, leaf_depth.unwrap_or(depth)))
    }

    fn overflow(&mut self, head: PageId, len: usize) -> Result<()> {
        let mut id = head;
        let mut seen = 0usize;
        while seen < len {
            if id == 0 {
                return Err(DxError::corrupt("overflow chain ends early"));
            }
            self.claim(id, "overflow page")?;
            self.report.overflow_pages += 1;
            let p = self.r.page(id)?;
            if p[0] != kind::OVERFLOW {
                return Err(DxError::corrupt(format!(
                    "page {id} is not an overflow page"
                )));
            }
            seen += get_u32(&p[..], 8) as usize;
            id = get_u32(&p[..], 4);
        }
        if seen != len || id != 0 {
            return Err(DxError::corrupt("overflow chain length mismatch"));
        }
        Ok(())
    }

    fn freelist(&mut self) -> Result<()> {
        let mut trunk = self.r.meta().freelist_head;
        let mut total = 0u32;
        while trunk != 0 {
            self.claim(trunk, "freelist trunk")?;
            total += 1;
            let p = self.r.page(trunk)?;
            if p[0] != kind::FREELIST {
                return Err(DxError::corrupt(format!(
                    "page {trunk} is not a freelist trunk"
                )));
            }
            let count = get_u32(&p[..], 8) as usize;
            let ids: Vec<PageId> = (0..count).map(|i| get_u32(&p[..], 12 + i * 4)).collect();
            let next = get_u32(&p[..], 4);
            drop(p);
            for id in ids {
                self.claim(id, "free page")?;
                total += 1;
            }
            trunk = next;
        }
        if total != self.r.meta().freelist_count {
            return Err(DxError::corrupt(format!(
                "freelist holds {total} pages but meta says {}",
                self.r.meta().freelist_count
            )));
        }
        self.report.free_pages = total;
        Ok(())
    }
}

impl ReadTxn {
    /// Verifies every structure of this snapshot. Expensive: reads every page.
    pub fn check_integrity(&self) -> Result<IntegrityReport> {
        let meta = *self.meta();
        let mut c = Checker {
            r: self,
            owner: vec![UNUSED; meta.page_count as usize],
            report: IntegrityReport {
                pages: meta.page_count,
                ..Default::default()
            },
        };
        c.claim(HEADER_PAGE, "header")?;
        c.claim(META_PAGE, "meta")?;
        c.tree(meta.catalog_root, node::CATALOG_TAG, None, None, 0)?;

        let infos: Vec<CollectionInfo> = self.collections()?;
        c.report.collections = infos.len();
        for info in &infos {
            let (records, _) = c.tree(info.root, info.tag, None, None, 0)?;
            if records != info.count {
                return Err(DxError::corrupt(format!(
                    "collection {} has {records} records but its count is {}",
                    info.name, info.count
                )));
            }
            c.report.records += records;
            for idx in info.indexes.iter() {
                c.tree(idx.root, idx.tag, None, None, 0)?;
            }
        }
        c.freelist()?;

        if let Some(leaked) = c.owner.iter().position(|&o| o == UNUSED) {
            return Err(DxError::corrupt(format!(
                "page {leaked} is leaked (not referenced by anything)"
            )));
        }
        // Touch the scan path once so a broken cursor shows up here too.
        btree::scan(
            self,
            meta.catalog_root,
            Bound::Unbounded,
            Bound::Unbounded,
            false,
            |_, _| Ok(true),
        )?;
        Ok(c.report)
    }
}
