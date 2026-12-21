//! Page geometry and little-endian byte helpers shared by every on-disk structure.

/// Size of every page in the main file and of every WAL frame payload.
pub const PAGE_SIZE: usize = 16 * 1024;
/// Bytes reserved at the end of each page for the checksum or the AEAD nonce + tag.
pub const TRAILER_SIZE: usize = 32;
/// Bytes of a page that structures may use.
pub const USABLE: usize = PAGE_SIZE - TRAILER_SIZE;

/// Largest key accepted by any B+Tree. Keeps at least four cells per node.
pub const MAX_KEY_LEN: usize = 1024;
/// Largest value accepted (values above the inline limit go to overflow pages).
pub const MAX_VALUE_LEN: usize = u32::MAX as usize;

pub type PageId = u32;

/// Fixed page ids.
pub const HEADER_PAGE: PageId = 0;
pub const META_PAGE: PageId = 1;
pub const CATALOG_ROOT_INITIAL: PageId = 2;

/// Page type tags (first byte of a page body).
pub mod kind {
    pub const META: u8 = 0x02;
    pub const LEAF: u8 = 0x03;
    pub const INTERNAL: u8 = 0x04;
    pub const OVERFLOW: u8 = 0x05;
    pub const FREELIST: u8 = 0x06;
}

/// An owned page buffer. Always exactly [`PAGE_SIZE`] bytes.
pub type PageBuf = Box<[u8; PAGE_SIZE]>;

pub fn new_page() -> PageBuf {
    Box::new([0u8; PAGE_SIZE])
}

#[inline]
pub fn get_u16(b: &[u8], off: usize) -> u16 {
    u16::from_le_bytes([b[off], b[off + 1]])
}

#[inline]
pub fn put_u16(b: &mut [u8], off: usize, v: u16) {
    b[off..off + 2].copy_from_slice(&v.to_le_bytes());
}

#[inline]
pub fn get_u32(b: &[u8], off: usize) -> u32 {
    u32::from_le_bytes([b[off], b[off + 1], b[off + 2], b[off + 3]])
}

#[inline]
pub fn put_u32(b: &mut [u8], off: usize, v: u32) {
    b[off..off + 4].copy_from_slice(&v.to_le_bytes());
}

#[inline]
pub fn get_u64(b: &[u8], off: usize) -> u64 {
    let mut a = [0u8; 8];
    a.copy_from_slice(&b[off..off + 8]);
    u64::from_le_bytes(a)
}

#[inline]
pub fn put_u64(b: &mut [u8], off: usize, v: u64) {
    b[off..off + 8].copy_from_slice(&v.to_le_bytes());
}
