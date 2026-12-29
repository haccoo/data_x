//! Slotted B+Tree node layout inside a page body (`page[..USABLE]`).
//!
//! ```text
//! header (16 B): kind u8 | flags u8 | ncells u16 | content_start u16 | frag u16 | right u32 | tag u32
//! slots:         ncells × u16 cell offsets, sorted by key, right after the header
//! cells:         packed at the end of the usable area, growing downwards
//! leaf cell:     klen u16 | vlen u32 | flags u8 | key | value (inline) or overflow head u32
//! internal cell: child u32 | klen u16 | key
//! ```
//! In an internal node, cell `i`'s child holds keys `< key_i`; `right` holds keys
//! `>= key_{n-1}`. Leaves have no sibling links (cursors keep a path stack instead),
//! so splits and merges never touch neighbouring leaves.
//!
//! `tag` names the tree a node belongs to, for a repair that finds the node but not
//! the way to it. Nothing else reads it. It is 0 in nodes last written before 0.5.0.

use std::cmp::Ordering;

use crate::page::{PageId, USABLE, get_u16, get_u32, kind, put_u16, put_u32};

pub const HEADER: usize = 16;
pub const LEAF_CELL_OVERHEAD: usize = 7;
pub const INTERNAL_CELL_OVERHEAD: usize = 6;
pub const FLAG_OVERFLOW: u8 = 1;
/// Largest leaf cell stored inline (keeps >= 4 cells per page).
pub const MAX_INLINE_CELL: usize = (USABLE - HEADER) / 4 - 2;
/// Nodes below this many used bytes try to merge with a sibling.
pub const MIN_FILL: usize = (USABLE - HEADER) / 4;

const TAG: usize = 12;
/// [`tag`] of the catalog.
pub const CATALOG_TAG: u32 = 1;

/// The tag of the tree that holds the records of `collection` (`index == None`) or
/// one of its indexes.
pub fn tree_tag(collection: &str, index: Option<u8>) -> u32 {
    let mut h = crc32fast::Hasher::new();
    h.update(&[u8::from(index.is_some()), index.unwrap_or(0)]);
    h.update(collection.as_bytes());
    h.finalize().max(CATALOG_TAG + 1)
}

pub fn init(p: &mut [u8], k: u8, tag: u32) {
    p[..HEADER].fill(0);
    p[0] = k;
    put_u16(p, 4, USABLE as u16);
    set_tag(p, tag);
}

/// Which tree the node belongs to; 0 = not recorded.
#[inline]
pub fn tag(p: &[u8]) -> u32 {
    get_u32(p, TAG)
}

#[inline]
pub fn set_tag(p: &mut [u8], tag: u32) {
    put_u32(p, TAG, tag);
}

#[inline]
pub fn node_kind(p: &[u8]) -> u8 {
    p[0]
}

#[inline]
pub fn is_leaf(p: &[u8]) -> bool {
    p[0] == kind::LEAF
}

#[inline]
pub fn ncells(p: &[u8]) -> usize {
    get_u16(p, 2) as usize
}

#[inline]
fn set_ncells(p: &mut [u8], n: usize) {
    put_u16(p, 2, n as u16);
}

#[inline]
fn content_start(p: &[u8]) -> usize {
    get_u16(p, 4) as usize
}

#[inline]
fn frag(p: &[u8]) -> usize {
    get_u16(p, 6) as usize
}

#[inline]
pub fn right(p: &[u8]) -> PageId {
    get_u32(p, 8)
}

#[inline]
pub fn set_right(p: &mut [u8], id: PageId) {
    put_u32(p, 8, id);
}

#[inline]
fn slot(i: usize) -> usize {
    HEADER + 2 * i
}

#[inline]
pub fn cell_offset(p: &[u8], i: usize) -> usize {
    get_u16(p, slot(i)) as usize
}

pub fn cell_size_at(p: &[u8], off: usize) -> usize {
    if is_leaf(p) {
        let klen = get_u16(p, off) as usize;
        let vlen = get_u32(p, off + 2) as usize;
        let flags = p[off + 6];
        LEAF_CELL_OVERHEAD + klen + if flags & FLAG_OVERFLOW != 0 { 4 } else { vlen }
    } else {
        INTERNAL_CELL_OVERHEAD + get_u16(p, off + 4) as usize
    }
}

pub fn cell_bytes(p: &[u8], i: usize) -> &[u8] {
    let off = cell_offset(p, i);
    &p[off..off + cell_size_at(p, off)]
}

pub fn key(p: &[u8], i: usize) -> &[u8] {
    key_at(p, i, is_leaf(p))
}

/// Key of cell `i`, with the node kind already known.
#[inline]
fn key_at(p: &[u8], i: usize, leaf: bool) -> &[u8] {
    let off = cell_offset(p, i);
    if leaf {
        let klen = get_u16(p, off) as usize;
        &p[off + LEAF_CELL_OVERHEAD..off + LEAF_CELL_OVERHEAD + klen]
    } else {
        let klen = get_u16(p, off + 4) as usize;
        &p[off + INTERNAL_CELL_OVERHEAD..off + INTERNAL_CELL_OVERHEAD + klen]
    }
}

/// A leaf value: inline bytes or the head of an overflow chain.
#[derive(Debug, Clone, Copy)]
pub enum LeafValue<'a> {
    Inline(&'a [u8]),
    Overflow { head: PageId, len: usize },
}

pub fn leaf_value(p: &[u8], i: usize) -> LeafValue<'_> {
    let off = cell_offset(p, i);
    let klen = get_u16(p, off) as usize;
    let vlen = get_u32(p, off + 2) as usize;
    let start = off + LEAF_CELL_OVERHEAD + klen;
    if p[off + 6] & FLAG_OVERFLOW != 0 {
        LeafValue::Overflow {
            head: get_u32(p, start),
            len: vlen,
        }
    } else {
        LeafValue::Inline(&p[start..start + vlen])
    }
}

/// Child pointer `i` (`0..=ncells`); `ncells` is the right pointer.
pub fn child(p: &[u8], i: usize) -> PageId {
    if i == ncells(p) {
        right(p)
    } else {
        get_u32(p, cell_offset(p, i))
    }
}

pub fn set_child(p: &mut [u8], i: usize, id: PageId) {
    if i == ncells(p) {
        set_right(p, id);
    } else {
        let off = cell_offset(p, i);
        put_u32(p, off, id);
    }
}

/// Points leaf cell `i` (which must hold an overflow value) at chain head `id`.
pub fn set_overflow_head(p: &mut [u8], i: usize, id: PageId) {
    let off = cell_offset(p, i);
    let klen = get_u16(p, off) as usize;
    put_u32(p, off + LEAF_CELL_OVERHEAD + klen, id);
}

/// Binary search over the keys of a node.
pub fn search(p: &[u8], k: &[u8]) -> Result<usize, usize> {
    let leaf = is_leaf(p);
    let prefix = k.first_chunk::<8>().map(|b| u64::from_be_bytes(*b));
    let (mut lo, mut hi) = (0usize, ncells(p));
    while lo < hi {
        let mid = (lo + hi) / 2;
        match compare_keys(key_at(p, mid, leaf), k, prefix) {
            Ordering::Less => lo = mid + 1,
            Ordering::Greater => hi = mid,
            Ordering::Equal => return Ok(mid),
        }
    }
    Err(lo)
}

/// Byte-wise (lexicographic) comparison of `a` with `b`, where `b_prefix` is the
/// first 8 bytes of `b` as a big-endian u64 (None when `b` is shorter).
///
/// When both keys have 8 bytes, comparing those as big-endian integers orders
/// them exactly like comparing the bytes one by one; only on a tie do the
/// remaining bytes decide. Otherwise this is a plain slice comparison. Table ids
/// (u64 big-endian) are therefore settled by one integer comparison.
#[inline]
pub fn compare_keys(a: &[u8], b: &[u8], b_prefix: Option<u64>) -> Ordering {
    if let (Some(bp), Some(a8)) = (b_prefix, a.first_chunk::<8>()) {
        let ap = u64::from_be_bytes(*a8);
        if ap != bp {
            return ap.cmp(&bp);
        }
        return a[8..].cmp(&b[8..]);
    }
    a.cmp(b)
}

/// Which child of an internal node may contain `k`.
/// [`search`] that first compares with the last key: an insert at the end
/// (ascending keys) then costs one comparison instead of a binary search.
pub fn search_append(p: &[u8], k: &[u8]) -> Result<usize, usize> {
    let n = ncells(p);
    if n > 0 {
        let prefix = k.first_chunk::<8>().map(|b| u64::from_be_bytes(*b));
        match compare_keys(key_at(p, n - 1, is_leaf(p)), k, prefix) {
            Ordering::Less => return Err(n),
            Ordering::Equal => return Ok(n - 1),
            Ordering::Greater => {}
        }
    }
    search(p, k)
}

pub fn child_index(p: &[u8], k: &[u8]) -> usize {
    match search(p, k) {
        Ok(i) => i + 1,
        Err(i) => i,
    }
}

fn gap(p: &[u8]) -> usize {
    content_start(p) - slot(ncells(p))
}

/// Free bytes including fragmented holes (reclaimable by [`defrag`]).
pub fn free_space(p: &[u8]) -> usize {
    gap(p) + frag(p)
}

/// Bytes used by slots and cells.
pub fn used_space(p: &[u8]) -> usize {
    USABLE - HEADER - free_space(p)
}

/// Inserts a raw cell at slot `i`. Returns `false` when it does not fit.
pub fn insert_cell(p: &mut [u8], i: usize, cell: &[u8]) -> bool {
    let need = cell.len() + 2;
    if gap(p) < need {
        if free_space(p) < need {
            return false;
        }
        defrag(p);
    }
    let n = ncells(p);
    let start = content_start(p) - cell.len();
    p[start..start + cell.len()].copy_from_slice(cell);
    p.copy_within(slot(i)..slot(n), slot(i) + 2);
    put_u16(p, slot(i), start as u16);
    set_ncells(p, n + 1);
    put_u16(p, 4, start as u16);
    true
}

pub fn remove_cell(p: &mut [u8], i: usize) {
    let n = ncells(p);
    let off = cell_offset(p, i);
    let size = cell_size_at(p, off);
    p.copy_within(slot(i + 1)..slot(n), slot(i));
    set_ncells(p, n - 1);
    if off == content_start(p) {
        put_u16(p, 4, (off + size) as u16);
    } else {
        put_u16(p, 6, (frag(p) + size) as u16);
    }
}

/// Repacks cells contiguously at the end of the usable area.
pub fn defrag(p: &mut [u8]) {
    let n = ncells(p);
    let mut tmp = [0u8; USABLE];
    let mut end = USABLE;
    for i in 0..n {
        let c = cell_bytes(p, i);
        end -= c.len();
        tmp[end..end + c.len()].copy_from_slice(c);
        put_u16(&mut tmp, slot(i), end as u16);
    }
    p[slot(0)..slot(n)].copy_from_slice(&tmp[slot(0)..slot(n)]);
    p[end..USABLE].copy_from_slice(&tmp[end..USABLE]);
    put_u16(p, 4, end as u16);
    put_u16(p, 6, 0);
}

/// Rewrites the node with exactly `cells` (already in key order).
pub fn rebuild(p: &mut [u8], k: u8, tag: u32, right_ptr: PageId, cells: &[&[u8]]) {
    init(p, k, tag);
    set_right(p, right_ptr);
    let mut end = USABLE;
    for (i, c) in cells.iter().enumerate() {
        end -= c.len();
        p[end..end + c.len()].copy_from_slice(c);
        put_u16(p, slot(i), end as u16);
    }
    set_ncells(p, cells.len());
    put_u16(p, 4, end as u16);
}

/// Bytes a set of cells needs in a node (cells + slots).
pub fn space_for(cells: &[&[u8]]) -> usize {
    cells.iter().map(|c| c.len() + 2).sum()
}

pub const CAPACITY: usize = USABLE - HEADER;

pub fn encode_leaf_cell(
    out: &mut Vec<u8>,
    k: &[u8],
    vlen: usize,
    inline: Option<&[u8]>,
    overflow: PageId,
) {
    out.clear();
    out.extend_from_slice(&(k.len() as u16).to_le_bytes());
    out.extend_from_slice(&(vlen as u32).to_le_bytes());
    match inline {
        Some(v) => {
            out.push(0);
            out.extend_from_slice(k);
            out.extend_from_slice(v);
        }
        None => {
            out.push(FLAG_OVERFLOW);
            out.extend_from_slice(k);
            out.extend_from_slice(&overflow.to_le_bytes());
        }
    }
}

pub fn encode_internal_cell(child: PageId, k: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(INTERNAL_CELL_OVERHEAD + k.len());
    out.extend_from_slice(&child.to_le_bytes());
    out.extend_from_slice(&(k.len() as u16).to_le_bytes());
    out.extend_from_slice(k);
    out
}

/// Child pointer stored in a raw internal cell.
pub fn raw_internal_child(cell: &[u8]) -> PageId {
    get_u32(cell, 0)
}

pub fn raw_internal_key(cell: &[u8]) -> &[u8] {
    &cell[INTERNAL_CELL_OVERHEAD..]
}

pub fn raw_leaf_key(cell: &[u8]) -> &[u8] {
    let klen = get_u16(cell, 0) as usize;
    &cell[LEAF_CELL_OVERHEAD..LEAF_CELL_OVERHEAD + klen]
}

pub fn set_raw_internal_child(cell: &mut [u8], id: PageId) {
    put_u32(cell, 0, id);
}

pub fn is_internal(p: &[u8]) -> bool {
    node_kind(p) == kind::INTERNAL
}

#[cfg(test)]
mod tests {
    use super::*;

    /// xorshift64*: deterministic test data without a dependency.
    struct Rng(u64);
    impl Rng {
        fn next(&mut self) -> u64 {
            self.0 ^= self.0 >> 12;
            self.0 ^= self.0 << 25;
            self.0 ^= self.0 >> 27;
            self.0.wrapping_mul(0x2545_f491_4f6c_dd1d)
        }
        fn key(&mut self) -> Vec<u8> {
            let len = (self.next() % 20) as usize;
            // Few distinct byte values so equal prefixes and ties are common.
            (0..len)
                .map(|_| [0u8, 1, 0x7f, 0x80, 0xff][(self.next() % 5) as usize])
                .collect()
        }
    }

    #[test]
    fn compare_keys_matches_byte_order() {
        let mut rng = Rng(0x9e37_79b9_7f4a_7c15);
        for _ in 0..200_000 {
            let (a, b) = (rng.key(), rng.key());
            let prefix = b.first_chunk::<8>().map(|x| u64::from_be_bytes(*x));
            assert_eq!(compare_keys(&a, &b, prefix), a.cmp(&b), "{a:?} vs {b:?}");
        }
        for (a, b) in [(1u64, 2u64), (u64::MAX, 0), (0x0100, 0x00ff), (7, 7)] {
            let (a, b) = (a.to_be_bytes(), b.to_be_bytes());
            let prefix = Some(u64::from_be_bytes(b));
            assert_eq!(compare_keys(&a, &b, prefix), a.cmp(&b));
        }
    }

    #[test]
    fn search_matches_a_linear_scan() {
        let mut rng = Rng(42);
        for round in 0..200u32 {
            let mut keys: Vec<Vec<u8>> = (0..150)
                .map(|_| rng.key())
                .filter(|k| !k.is_empty())
                .collect();
            if round.is_multiple_of(2) {
                keys.extend((0..100u64).map(|i| (i * 3).to_be_bytes().to_vec()));
            }
            keys.sort();
            keys.dedup();
            let mut page = vec![0u8; USABLE];
            init(
                &mut page,
                if round.is_multiple_of(3) {
                    kind::INTERNAL
                } else {
                    kind::LEAF
                },
                7,
            );
            let leaf = is_leaf(&page);
            let mut placed = Vec::new();
            for k in &keys {
                let cell = if leaf {
                    let mut c = Vec::new();
                    encode_leaf_cell(&mut c, k, 1, Some(&[9]), 0);
                    c
                } else {
                    encode_internal_cell(7, k)
                };
                if !insert_cell(&mut page, placed.len(), &cell) {
                    break;
                }
                placed.push(k.clone());
            }
            for _ in 0..300 {
                let probe = if rng.next().is_multiple_of(2) && !placed.is_empty() {
                    placed[(rng.next() as usize) % placed.len()].clone()
                } else {
                    rng.key()
                };
                let expected = placed.binary_search(&probe);
                assert_eq!(search(&page, &probe), expected, "{probe:?}");
                assert_eq!(search_append(&page, &probe), expected, "append {probe:?}");
            }
        }
    }
}
