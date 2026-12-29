//! Byte-key B+Tree over slotted pages (see [`crate::node`]).
//!
//! * The root page id never changes: a root split moves the old root's content into a
//!   new child; collapsing a one-child root copies the child back.
//! * Leaf splits use the shortest separator between the halves (suffix truncation),
//!   and an append split when the new key is the last one in the leaf, so
//!   monotonically increasing ids fill pages almost completely.
//! * Deletes merge an underfull node with a sibling when both fit in one page.
//! * Values larger than [`node::MAX_INLINE_CELL`] live in overflow page chains.

use std::ops::Bound;

use crate::error::{DxError, Result};
use crate::node::{
    self, CAPACITY, INTERNAL_CELL_OVERHEAD, LEAF_CELL_OVERHEAD, LeafValue, MAX_INLINE_CELL,
    MIN_FILL,
};
use crate::page::{MAX_KEY_LEN, MAX_VALUE_LEN, PageId, USABLE, get_u32, kind, put_u32};
use crate::txn::{PageReader, PageRef, PageWriter};

const MAX_DEPTH: usize = 32;

/// Overflow page: kind u8 | pad[3] | next u32 | len u32 | data
pub(crate) const OVF_NEXT: usize = 4;
const OVF_LEN: usize = 8;
const OVF_DATA: usize = 12;
const OVF_CAP: usize = USABLE - OVF_DATA;

pub(crate) fn validate_key(key: &[u8]) -> Result<()> {
    if key.is_empty() {
        return Err(DxError::EmptyKey);
    }
    if key.len() > MAX_KEY_LEN {
        return Err(DxError::KeyTooLarge(key.len()));
    }
    Ok(())
}

/// A tree to write to: its root page and the tag of its nodes (see
/// [`node::tree_tag`]), which every node gets when it is written.
#[derive(Debug, Clone, Copy)]
pub(crate) struct Tree {
    pub root: PageId,
    pub tag: u32,
}

/// Creates an empty tree and returns its root page.
pub(crate) fn create<W: PageWriter>(w: &mut W, tag: u32) -> Result<PageId> {
    let id = w.alloc()?;
    node::init(&mut w.page_mut(id)?[..], kind::LEAF, tag);
    Ok(id)
}

fn corrupt_kind(id: PageId) -> DxError {
    DxError::corrupt(format!("page {id} is not a B+Tree node"))
}

// ------------------------------------------------------------------------------
// Lookup
// ------------------------------------------------------------------------------

/// Copies the value of `key` into `out` (cleared first). Returns whether it exists.
pub(crate) fn get<R: PageReader>(
    r: &R,
    root: PageId,
    key: &[u8],
    out: &mut Vec<u8>,
) -> Result<bool> {
    out.clear();
    let mut id = root;
    for _ in 0..MAX_DEPTH {
        let p = r.page(id)?;
        if node::is_leaf(&p[..]) {
            return match node::search(&p[..], key) {
                Ok(i) => {
                    read_value(r, node::leaf_value(&p[..], i), out)?;
                    Ok(true)
                }
                Err(_) => Ok(false),
            };
        }
        if !node::is_internal(&p[..]) {
            return Err(corrupt_kind(id));
        }
        id = node::child(&p[..], node::child_index(&p[..], key));
    }
    Err(DxError::corrupt("B+Tree is too deep"))
}

pub(crate) fn contains<R: PageReader>(r: &R, root: PageId, key: &[u8]) -> Result<bool> {
    let mut id = root;
    for _ in 0..MAX_DEPTH {
        let p = r.page(id)?;
        if node::is_leaf(&p[..]) {
            return Ok(node::search(&p[..], key).is_ok());
        }
        if !node::is_internal(&p[..]) {
            return Err(corrupt_kind(id));
        }
        id = node::child(&p[..], node::child_index(&p[..], key));
    }
    Err(DxError::corrupt("B+Tree is too deep"))
}

pub(crate) fn read_value<R: PageReader>(r: &R, v: LeafValue<'_>, out: &mut Vec<u8>) -> Result<()> {
    match v {
        LeafValue::Inline(b) => out.extend_from_slice(b),
        LeafValue::Overflow { head, len } => read_overflow(r, head, len, out)?,
    }
    Ok(())
}

fn read_overflow<R: PageReader>(r: &R, head: PageId, len: usize, out: &mut Vec<u8>) -> Result<()> {
    out.reserve(len);
    let target = out.len() + len;
    let mut id = head;
    while out.len() < target {
        if id == 0 {
            return Err(DxError::corrupt("overflow chain ends early"));
        }
        let p = r.page(id)?;
        if p[0] != kind::OVERFLOW {
            return Err(DxError::corrupt(format!(
                "page {id} is not an overflow page"
            )));
        }
        let n = get_u32(&p[..], OVF_LEN) as usize;
        if n > OVF_CAP || out.len() + n > target {
            return Err(DxError::corrupt("overflow page length is invalid"));
        }
        out.extend_from_slice(&p[OVF_DATA..OVF_DATA + n]);
        id = get_u32(&p[..], OVF_NEXT);
    }
    Ok(())
}

fn write_overflow<W: PageWriter>(w: &mut W, data: &[u8]) -> Result<PageId> {
    let chunks: Vec<&[u8]> = data.chunks(OVF_CAP).collect();
    let mut ids = Vec::with_capacity(chunks.len());
    for _ in &chunks {
        ids.push(w.alloc()?);
    }
    for (i, chunk) in chunks.iter().enumerate() {
        let next = ids.get(i + 1).copied().unwrap_or(0);
        let p = w.page_mut(ids[i])?;
        p[0] = kind::OVERFLOW;
        put_u32(&mut p[..], OVF_NEXT, next);
        put_u32(&mut p[..], OVF_LEN, chunk.len() as u32);
        p[OVF_DATA..OVF_DATA + chunk.len()].copy_from_slice(chunk);
    }
    ids.first()
        .copied()
        .ok_or_else(|| DxError::corrupt("empty overflow value"))
}

fn free_overflow<W: PageWriter>(w: &mut W, head: PageId) -> Result<()> {
    let mut id = head;
    let limit = w.meta().page_count;
    let mut steps = 0u32;
    while id != 0 {
        steps += 1;
        if steps > limit {
            return Err(DxError::corrupt("overflow chain has a cycle"));
        }
        let next = {
            let p = w.page(id)?;
            if p[0] != kind::OVERFLOW {
                return Err(DxError::corrupt(format!(
                    "page {id} is not an overflow page"
                )));
            }
            get_u32(&p[..], OVF_NEXT)
        };
        w.free(id)?;
        id = next;
    }
    Ok(())
}

// ------------------------------------------------------------------------------
// Insert
// ------------------------------------------------------------------------------

/// Path from the root to a leaf: (internal page, child index taken).
type Path = Vec<(PageId, usize)>;

/// Finds the leaf for `key`. With `append` (the caller expects `key` to sort
/// after every stored key) each node is first compared with its last key, so an
/// append costs one comparison per level instead of a binary search.
fn descend<R: PageReader>(
    r: &R,
    root: PageId,
    key: &[u8],
    path: &mut Path,
    append: bool,
) -> Result<PageId> {
    path.clear();
    let mut id = root;
    loop {
        let p = r.page(id)?;
        if node::is_leaf(&p[..]) {
            return Ok(id);
        }
        if !node::is_internal(&p[..]) {
            return Err(corrupt_kind(id));
        }
        let ci = if append {
            match node::search_append(&p[..], key) {
                Ok(i) => i + 1,
                Err(i) => i,
            }
        } else {
            node::child_index(&p[..], key)
        };
        path.push((id, ci));
        id = node::child(&p[..], ci);
        if path.len() > MAX_DEPTH {
            return Err(DxError::corrupt("B+Tree is too deep"));
        }
    }
}

/// Inserts or replaces. Returns `true` when an existing value was replaced.
pub(crate) fn put<W: PageWriter>(w: &mut W, tree: Tree, key: &[u8], value: &[u8]) -> Result<bool> {
    put_hinted(w, tree, key, value, false)
}

/// [`put`] with a hint that `key` likely sorts after every stored key (fresh
/// table ids, in-order copies). Only the search order depends on it: a wrong
/// hint costs one comparison per level, never correctness.
pub(crate) fn put_hinted<W: PageWriter>(
    w: &mut W,
    Tree { root, tag }: Tree,
    key: &[u8],
    value: &[u8],
    append: bool,
) -> Result<bool> {
    validate_key(key)?;
    if value.len() > MAX_VALUE_LEN {
        return Err(DxError::ValueTooLarge(value.len()));
    }

    let mut path = Path::new();
    let leaf = descend(w, root, key, &mut path, append)?;

    let (found, pos, old_overflow) = {
        let p = w.page(leaf)?;
        let at = if append {
            node::search_append(&p[..], key)
        } else {
            node::search(&p[..], key)
        };
        match at {
            Ok(i) => {
                let ovf = match node::leaf_value(&p[..], i) {
                    LeafValue::Overflow { head, .. } => Some(head),
                    LeafValue::Inline(_) => None,
                };
                (true, i, ovf)
            }
            Err(i) => (false, i, None),
        }
    };
    if let Some(head) = old_overflow {
        free_overflow(w, head)?;
    }

    let mut cell =
        Vec::with_capacity(LEAF_CELL_OVERHEAD + key.len() + value.len().min(MAX_INLINE_CELL));
    if LEAF_CELL_OVERHEAD + key.len() + value.len() <= MAX_INLINE_CELL {
        node::encode_leaf_cell(&mut cell, key, value.len(), Some(value), 0);
    } else {
        let head = write_overflow(w, value)?;
        node::encode_leaf_cell(&mut cell, key, value.len(), None, head);
    }

    if found {
        // Same-size replacement (typical for updates and re-put index entries):
        // overwrite the cell in place, or leave the page clean when nothing changed.
        let (off, same_len, identical) = {
            let p = w.page(leaf)?;
            let off = node::cell_offset(&p[..], pos);
            let old = node::cell_bytes(&p[..], pos);
            (off, old.len() == cell.len(), old == cell.as_slice())
        };
        if identical {
            return Ok(true);
        }
        if same_len {
            let p = w.page_mut(leaf)?;
            p[off..off + cell.len()].copy_from_slice(&cell);
            node::set_tag(&mut p[..], tag);
            return Ok(true);
        }
    }

    let gathered = {
        let p = w.page_mut(leaf)?;
        node::set_tag(&mut p[..], tag);
        if found {
            node::remove_cell(&mut p[..], pos);
        }
        if node::insert_cell(&mut p[..], pos, &cell) {
            None
        } else {
            let n = node::ncells(&p[..]);
            let mut cells: Vec<Vec<u8>> = (0..n)
                .map(|i| node::cell_bytes(&p[..], i).to_vec())
                .collect();
            cells.insert(pos, cell);
            Some(cells)
        }
    };

    let mut pending = match gathered {
        None => None,
        Some(cells) => {
            let append = !found && pos + 1 == cells.len();
            Some(split_leaf(w, leaf, tag, cells, append)?)
        }
    };

    let mut child_id = leaf;
    while let Some((sep, new_right)) = pending.take() {
        match path.pop() {
            Some((parent, ci)) => {
                let cell = node::encode_internal_cell(child_id, &sep);
                let gathered = {
                    let p = w.page_mut(parent)?;
                    node::set_tag(&mut p[..], tag);
                    if node::insert_cell(&mut p[..], ci, &cell) {
                        node::set_child(&mut p[..], ci + 1, new_right);
                        None
                    } else {
                        let n = node::ncells(&p[..]);
                        let mut cells: Vec<Vec<u8>> = (0..n)
                            .map(|i| node::cell_bytes(&p[..], i).to_vec())
                            .collect();
                        let mut right = node::right(&p[..]);
                        cells.insert(ci, cell);
                        if ci + 1 < cells.len() {
                            node::set_raw_internal_child(&mut cells[ci + 1], new_right);
                        } else {
                            right = new_right;
                        }
                        Some((cells, right))
                    }
                };
                if let Some((cells, right)) = gathered {
                    pending = Some(split_internal(w, parent, tag, cells, right)?);
                }
                child_id = parent;
            }
            None => {
                // Root split: move the root's content to a new page, keep the root id.
                let left = w.alloc()?;
                let copy: Vec<u8> = w.page(root)?[..USABLE].to_vec();
                w.page_mut(left)?[..USABLE].copy_from_slice(&copy);
                let cell = node::encode_internal_cell(left, &sep);
                node::rebuild(
                    &mut w.page_mut(root)?[..],
                    kind::INTERNAL,
                    tag,
                    new_right,
                    &[&cell],
                );
            }
        }
    }
    Ok(found)
}

/// Shortest key `s` with `a < s <= b` (requires `a < b`).
fn separator(a: &[u8], b: &[u8]) -> Vec<u8> {
    let common = a.iter().zip(b).take_while(|(x, y)| x == y).count();
    b[..(common + 1).min(b.len())].to_vec()
}

fn split_point(cells: &[Vec<u8>]) -> usize {
    let total: usize = cells.iter().map(|c| c.len() + 2).sum();
    let mut acc = 0;
    for (i, c) in cells.iter().enumerate() {
        acc += c.len() + 2;
        if acc >= total / 2 {
            return (i + 1).clamp(1, cells.len() - 1);
        }
    }
    cells.len() / 2
}

fn split_leaf<W: PageWriter>(
    w: &mut W,
    id: PageId,
    tag: u32,
    cells: Vec<Vec<u8>>,
    append: bool,
) -> Result<(Vec<u8>, PageId)> {
    if cells.len() < 2 {
        return Err(DxError::corrupt(
            "cannot split a leaf with fewer than two cells",
        ));
    }
    let mut s = if append {
        cells.len() - 1
    } else {
        split_point(&cells)
    };
    let fits = |part: &[Vec<u8>]| part.iter().map(|c| c.len() + 2).sum::<usize>() <= CAPACITY;
    if !fits(&cells[..s]) || !fits(&cells[s..]) {
        s = split_point(&cells);
    }
    let sep = separator(
        node::raw_leaf_key(&cells[s - 1]),
        node::raw_leaf_key(&cells[s]),
    );
    let left: Vec<&[u8]> = cells[..s].iter().map(Vec::as_slice).collect();
    let right: Vec<&[u8]> = cells[s..].iter().map(Vec::as_slice).collect();
    node::rebuild(&mut w.page_mut(id)?[..], kind::LEAF, tag, 0, &left);
    let rid = w.alloc()?;
    node::rebuild(&mut w.page_mut(rid)?[..], kind::LEAF, tag, 0, &right);
    Ok((sep, rid))
}

fn split_internal<W: PageWriter>(
    w: &mut W,
    id: PageId,
    tag: u32,
    cells: Vec<Vec<u8>>,
    right_ptr: PageId,
) -> Result<(Vec<u8>, PageId)> {
    if cells.len() < 3 {
        return Err(DxError::corrupt(
            "cannot split an internal node with fewer than three cells",
        ));
    }
    let mid = split_point(&cells).clamp(1, cells.len() - 2);
    let promoted = node::raw_internal_key(&cells[mid]).to_vec();
    let left_right = node::raw_internal_child(&cells[mid]);
    let left: Vec<&[u8]> = cells[..mid].iter().map(Vec::as_slice).collect();
    let right: Vec<&[u8]> = cells[mid + 1..].iter().map(Vec::as_slice).collect();
    node::rebuild(
        &mut w.page_mut(id)?[..],
        kind::INTERNAL,
        tag,
        left_right,
        &left,
    );
    let rid = w.alloc()?;
    node::rebuild(
        &mut w.page_mut(rid)?[..],
        kind::INTERNAL,
        tag,
        right_ptr,
        &right,
    );
    Ok((promoted, rid))
}

// ------------------------------------------------------------------------------
// Delete
// ------------------------------------------------------------------------------

/// Removes `key`. Returns whether it existed.
pub(crate) fn delete<W: PageWriter>(w: &mut W, root: PageId, key: &[u8]) -> Result<bool> {
    let mut path = Path::new();
    let leaf = descend(w, root, key, &mut path, false)?;
    let (pos, overflow) = {
        let p = w.page(leaf)?;
        match node::search(&p[..], key) {
            Ok(i) => (
                i,
                match node::leaf_value(&p[..], i) {
                    LeafValue::Overflow { head, .. } => Some(head),
                    LeafValue::Inline(_) => None,
                },
            ),
            Err(_) => return Ok(false),
        }
    };
    if let Some(head) = overflow {
        free_overflow(w, head)?;
    }
    node::remove_cell(&mut w.page_mut(leaf)?[..], pos);

    let mut child_id = leaf;
    while let Some((parent, ci)) = path.pop() {
        if node::used_space(&w.page(child_id)?[..]) >= MIN_FILL {
            break;
        }
        if !merge_children(w, parent, ci)? {
            break;
        }
        child_id = parent;
    }
    collapse_root(w, root)?;
    Ok(true)
}

/// Merges child `ci` of `parent` with a sibling when both fit in one page.
fn merge_children<W: PageWriter>(w: &mut W, parent: PageId, ci: usize) -> Result<bool> {
    let (left, right, sep) = {
        let p = w.page(parent)?;
        let n = node::ncells(&p[..]);
        if n == 0 {
            return Ok(false);
        }
        let (li, ri) = if ci > 0 { (ci - 1, ci) } else { (0, 1) };
        (
            node::child(&p[..], li),
            node::child(&p[..], ri),
            (li, node::key(&p[..], li).to_vec()),
        )
    };
    let (li, sep_key) = sep;

    // Cheap check first: when the two nodes cannot fit in one page, give up
    // without copying their cells (sequential deletes hit this on every call).
    {
        let lp = w.page(left)?;
        let rp = w.page(right)?;
        let sep_cost = if node::is_internal(&lp[..]) {
            INTERNAL_CELL_OVERHEAD + sep_key.len() + 2
        } else {
            0
        };
        if node::used_space(&lp[..]) + node::used_space(&rp[..]) + sep_cost > CAPACITY {
            return Ok(false);
        }
    }

    let (merged, kind_tag, tag, right_ptr) = {
        let lp = w.page(left)?;
        let rp = w.page(right)?;
        let lk = node::node_kind(&lp[..]);
        if lk != node::node_kind(&rp[..]) || !(lk == kind::LEAF || lk == kind::INTERNAL) {
            return Err(DxError::corrupt("siblings have different node types"));
        }
        let mut cells: Vec<Vec<u8>> = (0..node::ncells(&lp[..]))
            .map(|i| node::cell_bytes(&lp[..], i).to_vec())
            .collect();
        if lk == kind::INTERNAL {
            cells.push(node::encode_internal_cell(node::right(&lp[..]), &sep_key));
        }
        cells.extend((0..node::ncells(&rp[..])).map(|i| node::cell_bytes(&rp[..], i).to_vec()));
        (cells, lk, node::tag(&lp[..]), node::right(&rp[..]))
    };
    let refs: Vec<&[u8]> = merged.iter().map(Vec::as_slice).collect();
    if node::space_for(&refs) > CAPACITY {
        return Ok(false);
    }
    let rp = if kind_tag == kind::LEAF { 0 } else { right_ptr };
    node::rebuild(&mut w.page_mut(left)?[..], kind_tag, tag, rp, &refs);
    w.free(right)?;
    let p = w.page_mut(parent)?;
    node::remove_cell(&mut p[..], li);
    node::set_child(&mut p[..], li, left);
    Ok(true)
}

fn collapse_root<W: PageWriter>(w: &mut W, root: PageId) -> Result<()> {
    loop {
        let only = {
            let p = w.page(root)?;
            if !node::is_internal(&p[..]) || node::ncells(&p[..]) > 0 {
                return Ok(());
            }
            node::right(&p[..])
        };
        let copy: Vec<u8> = w.page(only)?[..USABLE].to_vec();
        w.page_mut(root)?[..USABLE].copy_from_slice(&copy);
        w.free(only)?;
    }
}

// ------------------------------------------------------------------------------
// Bulk operations
// ------------------------------------------------------------------------------

fn free_subtree<W: PageWriter>(w: &mut W, id: PageId, free_self: bool, depth: usize) -> Result<()> {
    if depth > MAX_DEPTH {
        return Err(DxError::corrupt("B+Tree is too deep"));
    }
    let (children, overflows) = {
        let p = w.page(id)?;
        let n = node::ncells(&p[..]);
        if node::is_leaf(&p[..]) {
            let ovf: Vec<PageId> = (0..n)
                .filter_map(|i| match node::leaf_value(&p[..], i) {
                    LeafValue::Overflow { head, .. } => Some(head),
                    LeafValue::Inline(_) => None,
                })
                .collect();
            (Vec::new(), ovf)
        } else if node::is_internal(&p[..]) {
            (
                (0..=n).map(|i| node::child(&p[..], i)).collect(),
                Vec::new(),
            )
        } else {
            return Err(corrupt_kind(id));
        }
    };
    for head in overflows {
        free_overflow(w, head)?;
    }
    for c in children {
        free_subtree(w, c, true, depth + 1)?;
    }
    if free_self {
        w.free(id)?;
    }
    Ok(())
}

/// Removes every entry; the root stays allocated as an empty leaf.
pub(crate) fn clear<W: PageWriter>(w: &mut W, Tree { root, tag }: Tree) -> Result<()> {
    free_subtree(w, root, false, 0)?;
    node::init(&mut w.page_mut(root)?[..], kind::LEAF, tag);
    Ok(())
}

/// Frees every page of the tree, including the root.
pub(crate) fn destroy<W: PageWriter>(w: &mut W, root: PageId) -> Result<()> {
    free_subtree(w, root, true, 0)
}

// ------------------------------------------------------------------------------
// Range scan
// ------------------------------------------------------------------------------

fn before_upper(key: &[u8], upper: Bound<&[u8]>) -> bool {
    match upper {
        Bound::Included(u) => key <= u,
        Bound::Excluded(u) => key < u,
        Bound::Unbounded => true,
    }
}

fn after_lower(key: &[u8], lower: Bound<&[u8]>) -> bool {
    match lower {
        Bound::Included(l) => key >= l,
        Bound::Excluded(l) => key > l,
        Bound::Unbounded => true,
    }
}

/// Visits entries in `[lower, upper]` (per bounds) in key order, or reverse order.
/// `f(key, value)` returns `false` to stop.
pub(crate) fn scan<R, F>(
    r: &R,
    root: PageId,
    lower: Bound<&[u8]>,
    upper: Bound<&[u8]>,
    reverse: bool,
    mut f: F,
) -> Result<()>
where
    R: PageReader,
    F: FnMut(&[u8], &[u8]) -> Result<bool>,
{
    let mut scratch = Vec::new();
    // Stack of (internal page, child index currently descended into).
    let mut stack: Vec<(PageRef<'_>, usize)> = Vec::new();

    // Descend to the starting leaf.
    let mut page = r.page(root)?;
    while !node::is_leaf(&page[..]) {
        if !node::is_internal(&page[..]) {
            return Err(DxError::corrupt("scan reached a non-node page"));
        }
        let n = node::ncells(&page[..]);
        let ci = if reverse {
            match upper {
                Bound::Included(k) => node::child_index(&page[..], k),
                Bound::Excluded(k) => match node::search(&page[..], k) {
                    Ok(i) | Err(i) => i,
                },
                Bound::Unbounded => n,
            }
        } else {
            match lower {
                Bound::Included(k) | Bound::Excluded(k) => node::child_index(&page[..], k),
                Bound::Unbounded => 0,
            }
        };
        let child = node::child(&page[..], ci);
        stack.push((page, ci));
        if stack.len() > MAX_DEPTH {
            return Err(DxError::corrupt("B+Tree is too deep"));
        }
        page = r.page(child)?;
    }

    let n = node::ncells(&page[..]) as isize;
    let mut idx: isize = if reverse {
        match upper {
            Bound::Included(k) => match node::search(&page[..], k) {
                Ok(i) => i as isize,
                Err(i) => i as isize - 1,
            },
            Bound::Excluded(k) => match node::search(&page[..], k) {
                Ok(i) | Err(i) => i as isize - 1,
            },
            Bound::Unbounded => n - 1,
        }
    } else {
        match lower {
            Bound::Included(k) => match node::search(&page[..], k) {
                Ok(i) | Err(i) => i as isize,
            },
            Bound::Excluded(k) => match node::search(&page[..], k) {
                Ok(i) => i as isize + 1,
                Err(i) => i as isize,
            },
            Bound::Unbounded => 0,
        }
    };

    loop {
        let n = node::ncells(&page[..]) as isize;
        if idx >= 0 && idx < n {
            let i = idx as usize;
            let key = node::key(&page[..], i);
            let in_range = if reverse {
                after_lower(key, lower)
            } else {
                before_upper(key, upper)
            };
            if !in_range {
                return Ok(());
            }
            let cont = match node::leaf_value(&page[..], i) {
                LeafValue::Inline(v) => f(key, v)?,
                ovf @ LeafValue::Overflow { .. } => {
                    scratch.clear();
                    read_value(r, ovf, &mut scratch)?;
                    f(key, &scratch)?
                }
            };
            if !cont {
                return Ok(());
            }
            idx += if reverse { -1 } else { 1 };
            continue;
        }

        // Leaf exhausted: climb to the next subtree.
        let next_child = loop {
            let Some((parent, ci)) = stack.pop() else {
                return Ok(());
            };
            let pn = node::ncells(&parent[..]);
            if reverse {
                if ci > 0 {
                    let c = node::child(&parent[..], ci - 1);
                    stack.push((parent, ci - 1));
                    break c;
                }
            } else if ci < pn {
                let c = node::child(&parent[..], ci + 1);
                stack.push((parent, ci + 1));
                break c;
            }
        };

        // Descend to the leftmost (forward) or rightmost (reverse) leaf.
        page = r.page(next_child)?;
        while !node::is_leaf(&page[..]) {
            if !node::is_internal(&page[..]) {
                return Err(DxError::corrupt("scan reached a non-node page"));
            }
            let ci = if reverse { node::ncells(&page[..]) } else { 0 };
            let child = node::child(&page[..], ci);
            stack.push((page, ci));
            if stack.len() > MAX_DEPTH {
                return Err(DxError::corrupt("B+Tree is too deep"));
            }
            page = r.page(child)?;
        }
        idx = if reverse {
            node::ncells(&page[..]) as isize - 1
        } else {
            0
        };
    }
}
