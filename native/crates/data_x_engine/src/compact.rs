//! Compaction: rebuilds every tree densely, then moves every page in use to the
//! front of the file so the file can shrink to exactly the pages in use.
//!
//! It runs as one ordinary write transaction. First each collection and index
//! tree is copied, in key order, into a new tree (in-order inserts fill pages
//! almost completely, while deletes and random inserts leave pages partly
//! empty) and the old tree is freed. Then all structures are walked to find
//! each page in use and the one place that refers to it (a parent node, a leaf
//! cell's overflow head, the previous overflow page, or a root in the catalog);
//! pages beyond the new end are copied into free pages before it and their
//! reference is updated; then the page count drops and the freelist is emptied.
//! Commit makes that atomic through the WAL like any other change, so a crash
//! leaves either the old or the compacted state. Truncating the main file comes
//! later, after a checkpoint (see `Database::compact`).

use std::ops::Bound;
use std::sync::Arc;

use crate::btree::{self, OVF_NEXT, Tree};
use crate::catalog::ReadOps;
use crate::error::{DxError, Result};
use crate::node::{self, LeafValue};
use crate::page::{META_PAGE, PageId, USABLE, get_u32, kind, put_u32};
use crate::txn::{PageReader, PageWriter, WriteTxn};
use crate::util::IdMap;

/// Where the single reference to a page lives.
#[derive(Debug, Clone)]
enum Ref {
    /// `meta.catalog_root`.
    Catalog,
    /// Root of a collection (`index == None`) or of one of its indexes.
    Root {
        collection: Arc<str>,
        index: Option<u8>,
    },
    /// Child pointer `slot` (`0..=ncells`) of an internal node.
    Child { parent: PageId, slot: usize },
    /// Overflow head of leaf cell `cell`.
    OverflowHead { leaf: PageId, cell: usize },
    /// `next` pointer of the previous overflow page.
    OverflowNext { page: PageId },
}

/// Pages before and after compaction.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Compaction {
    pub pages_before: u32,
    pub pages_after: u32,
}

/// Relocates pages inside `w` (a transaction with no other changes) and
/// shrinks its page count. The caller commits.
pub(crate) fn relocate(w: &mut WriteTxn) -> Result<Compaction> {
    let before = w.meta().page_count;
    for info in w.collections()? {
        let root = rebuild(w, info.tree())?;
        w.set_root(&info.name, None, root)?;
        for idx in info.indexes.iter() {
            let root = rebuild(w, idx.tree())?;
            w.set_root(&info.name, Some(idx.id), root)?;
        }
    }
    crate::catalog::flush(w)?;
    // Free pages below the new end get filled, so nothing may allocate from
    // the freelist meanwhile: forget it (its pages end up beyond the new end
    // or become moved pages). New pages, if any, are appended.
    let grown = w.meta().page_count; // rebuilding may have appended pages
    w.finish_compaction(grown);
    // Writing moved roots into the catalog may itself move catalog pages;
    // another pass then places those. One pass is the norm.
    for _ in 0..8 {
        let refs = pages_in_use(w)?;
        // Header and meta page stay where they are; every other page in use
        // ends up below `target`.
        let target = u32::try_from(refs.len() + 2)
            .map_err(|_| DxError::corrupt("more pages in use than page ids"))?;
        if target > w.meta().page_count {
            return Err(DxError::corrupt("more pages in use than the page count"));
        }
        let mut movers: Vec<PageId> = refs.keys().copied().filter(|&id| id >= target).collect();
        if movers.is_empty() {
            w.finish_compaction(target);
            return Ok(Compaction {
                pages_before: before,
                pages_after: target,
            });
        }
        movers.sort_unstable();
        let mut refs = refs;
        let mut holes = (META_PAGE + 1..target)
            .filter(|id| !refs.contains_key(id))
            .collect::<Vec<_>>()
            .into_iter();
        for page in movers {
            let hole = holes
                .next()
                .ok_or_else(|| DxError::corrupt("no free page left while compacting"))?;
            move_page(w, &mut refs, page, hole)?;
        }
        crate::catalog::flush(w)?;
    }
    Err(DxError::corrupt("compaction does not converge"))
}

/// Copies the tree at `old` into a new tree in key order, frees the old one and
/// returns the new root. Entries are copied in batches of a few MiB.
fn rebuild(w: &mut WriteTxn, Tree { root: old, tag }: Tree) -> Result<PageId> {
    const BATCH_BYTES: usize = 4 << 20;
    let new = btree::create(w, tag)?;
    let mut after: Option<Vec<u8>> = None;
    loop {
        let mut batch: Vec<(Vec<u8>, Vec<u8>)> = Vec::new();
        let mut bytes = 0;
        let lower = after.as_deref().map_or(Bound::Unbounded, Bound::Excluded);
        btree::scan(&*w, old, lower, Bound::Unbounded, false, |k, v| {
            bytes += k.len() + v.len();
            batch.push((k.to_vec(), v.to_vec()));
            Ok(bytes < BATCH_BYTES)
        })?;
        let Some((last, _)) = batch.last() else { break };
        after = Some(last.clone());
        for (k, v) in &batch {
            btree::put_hinted(w, Tree { root: new, tag }, k, v, true)?;
        }
    }
    btree::destroy(w, old)?;
    Ok(new)
}

/// Every page in use (besides header and meta) and where it is referenced.
fn pages_in_use(w: &WriteTxn) -> Result<IdMap<PageId, Ref>> {
    let mut refs: IdMap<PageId, Ref> = IdMap::default();
    walk(w, w.meta().catalog_root, Ref::Catalog, &mut refs)?;
    for info in w.collections()? {
        walk(
            w,
            info.root,
            Ref::Root {
                collection: Arc::clone(&info.name),
                index: None,
            },
            &mut refs,
        )?;
        for idx in info.indexes.iter() {
            walk(
                w,
                idx.root,
                Ref::Root {
                    collection: Arc::clone(&info.name),
                    index: Some(idx.id),
                },
                &mut refs,
            )?;
        }
    }
    Ok(refs)
}

/// Records `root` (reached through `via`) and everything below it.
fn walk(w: &WriteTxn, root: PageId, via: Ref, refs: &mut IdMap<PageId, Ref>) -> Result<()> {
    let mut stack = vec![(root, via, 0usize)];
    while let Some((id, via, depth)) = stack.pop() {
        if depth > 32 {
            return Err(DxError::corrupt("tree is too deep"));
        }
        claim(refs, id, via)?;
        let p = w.page(id)?;
        if node::is_leaf(&p[..]) {
            for cell in 0..node::ncells(&p[..]) {
                if let LeafValue::Overflow { head, .. } = node::leaf_value(&p[..], cell) {
                    let mut prev = None;
                    let mut ov = head;
                    while ov != 0 {
                        let r = match prev {
                            None => Ref::OverflowHead { leaf: id, cell },
                            Some(page) => Ref::OverflowNext { page },
                        };
                        claim(refs, ov, r)?;
                        let op = w.page(ov)?;
                        if op[0] != kind::OVERFLOW {
                            return Err(DxError::corrupt(format!(
                                "page {ov} is not an overflow page"
                            )));
                        }
                        prev = Some(ov);
                        ov = get_u32(&op[..], OVF_NEXT);
                    }
                }
            }
        } else if node::is_internal(&p[..]) {
            for slot in 0..=node::ncells(&p[..]) {
                stack.push((
                    node::child(&p[..], slot),
                    Ref::Child { parent: id, slot },
                    depth + 1,
                ));
            }
        } else {
            return Err(DxError::corrupt(format!("page {id} is not a tree node")));
        }
    }
    Ok(())
}

fn claim(refs: &mut IdMap<PageId, Ref>, id: PageId, via: Ref) -> Result<()> {
    if id <= META_PAGE {
        return Err(DxError::corrupt(format!("reference to reserved page {id}")));
    }
    if refs.insert(id, via).is_some() {
        return Err(DxError::corrupt(format!("page {id} is referenced twice")));
    }
    Ok(())
}

/// Copies `from` into the free page `to` and points its reference at `to`.
fn move_page(
    w: &mut WriteTxn,
    refs: &mut IdMap<PageId, Ref>,
    from: PageId,
    to: PageId,
) -> Result<()> {
    let body: Vec<u8> = w.page(from)?[..USABLE].to_vec();
    w.page_mut(to)?[..USABLE].copy_from_slice(&body);

    let via = refs
        .remove(&from)
        .ok_or_else(|| DxError::corrupt("moving a page that is not in use"))?;
    match &via {
        Ref::Catalog => w.set_catalog_root(to),
        Ref::Root { collection, index } => w.set_root(collection, *index, to)?,
        Ref::Child { parent, slot } => node::set_child(&mut w.page_mut(*parent)?[..], *slot, to),
        Ref::OverflowHead { leaf, cell } => {
            node::set_overflow_head(&mut w.page_mut(*leaf)?[..], *cell, to)
        }
        Ref::OverflowNext { page } => put_u32(&mut w.page_mut(*page)?[..], OVF_NEXT, to),
    }
    refs.insert(to, via);

    // Pages this one refers to are now referred to from `to`.
    if node::is_leaf(&body) {
        for cell in 0..node::ncells(&body) {
            if let LeafValue::Overflow { head, .. } = node::leaf_value(&body, cell) {
                refs.insert(head, Ref::OverflowHead { leaf: to, cell });
            }
        }
    } else if node::is_internal(&body) {
        for slot in 0..=node::ncells(&body) {
            refs.insert(node::child(&body, slot), Ref::Child { parent: to, slot });
        }
    } else if body[0] == kind::OVERFLOW {
        let next = get_u32(&body, OVF_NEXT);
        if next != 0 {
            refs.insert(next, Ref::OverflowNext { page: to });
        }
    }
    Ok(())
}
