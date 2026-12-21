//! Page 0 (file header, never encrypted) and page 1 (meta, a normal page).

use crate::cipher::{PageCipher, PlainCipher};
use crate::error::{DxError, Result};
use crate::page::{
    HEADER_PAGE, PAGE_SIZE, PageId, get_u32, get_u64, kind, new_page, put_u32, put_u64,
};

pub const MAGIC: &[u8; 8] = b"DATAX\0DB";
pub const FORMAT_VERSION: u32 = 1;
pub const FLAG_ENCRYPTED: u32 = 1;

/// Key derivation recorded in the header. `kind == 0` means a raw 32-byte key.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct KdfParams {
    pub kind: u32,
    pub m_cost_kib: u32,
    pub t_cost: u32,
    pub p_cost: u32,
}

pub const KDF_RAW: u32 = 0;
pub const KDF_ARGON2ID: u32 = 1;
pub const KEY_CHECK_LEN: usize = 64;

/// The immutable part of the database identity (rewritten only on rekey).
#[derive(Debug, Clone)]
pub struct FileHeader {
    pub flags: u32,
    pub kdf: KdfParams,
    pub salt: [u8; 16],
    /// Cipher-defined block that proves a key is correct without touching data.
    pub key_check: [u8; KEY_CHECK_LEN],
    /// Random identity of this database file; the WAL must carry the same id.
    pub db_id: u64,
}

impl FileHeader {
    pub fn plain() -> Self {
        Self {
            flags: 0,
            kdf: KdfParams::default(),
            salt: [0; 16],
            key_check: [0; KEY_CHECK_LEN],
            db_id: crate::util::random_u64(),
        }
    }

    pub fn is_encrypted(&self) -> bool {
        self.flags & FLAG_ENCRYPTED != 0
    }

    pub fn encode(&self) -> Result<Box<[u8; PAGE_SIZE]>> {
        let mut p = new_page();
        p[0..8].copy_from_slice(MAGIC);
        put_u32(&mut p[..], 8, FORMAT_VERSION);
        put_u32(&mut p[..], 12, PAGE_SIZE as u32);
        put_u32(&mut p[..], 16, self.flags);
        put_u32(&mut p[..], 20, self.kdf.kind);
        put_u32(&mut p[..], 24, self.kdf.m_cost_kib);
        put_u32(&mut p[..], 28, self.kdf.t_cost);
        put_u32(&mut p[..], 32, self.kdf.p_cost);
        p[36..52].copy_from_slice(&self.salt);
        p[52..52 + KEY_CHECK_LEN].copy_from_slice(&self.key_check);
        put_u64(&mut p[..], 116, self.db_id);
        PlainCipher.seal(HEADER_PAGE, &mut p)?;
        Ok(p)
    }

    pub fn decode(page: &mut [u8; PAGE_SIZE]) -> Result<Self> {
        if &page[0..8] != MAGIC {
            return Err(DxError::NotADatabase);
        }
        PlainCipher.open(HEADER_PAGE, page)?;
        let version = get_u32(&page[..], 8);
        if version != FORMAT_VERSION {
            return Err(DxError::UnsupportedVersion(version));
        }
        let page_size = get_u32(&page[..], 12);
        if page_size as usize != PAGE_SIZE {
            return Err(DxError::corrupt(format!(
                "unsupported page size {page_size}"
            )));
        }
        let mut salt = [0u8; 16];
        salt.copy_from_slice(&page[36..52]);
        let mut key_check = [0u8; KEY_CHECK_LEN];
        key_check.copy_from_slice(&page[52..52 + KEY_CHECK_LEN]);
        Ok(Self {
            flags: get_u32(&page[..], 16),
            kdf: KdfParams {
                kind: get_u32(&page[..], 20),
                m_cost_kib: get_u32(&page[..], 24),
                t_cost: get_u32(&page[..], 28),
                p_cost: get_u32(&page[..], 32),
            },
            salt,
            key_check,
            db_id: get_u64(&page[..], 116),
        })
    }
}

/// Mutable database state, stored in page 1 and versioned through the WAL.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Meta {
    /// Number of pages in the database (ids `0..page_count` are valid).
    pub page_count: u32,
    pub catalog_root: PageId,
    /// First freelist trunk page, 0 when the freelist is empty.
    pub freelist_head: PageId,
    /// Number of free page ids recorded in the freelist.
    pub freelist_count: u32,
    /// Id of the last committed write transaction.
    pub txn_id: u64,
}

impl Meta {
    pub fn encode_into(&self, page: &mut [u8; PAGE_SIZE]) {
        page.fill(0);
        page[0] = kind::META;
        put_u32(&mut page[..], 4, self.page_count);
        put_u32(&mut page[..], 8, self.catalog_root);
        put_u32(&mut page[..], 12, self.freelist_head);
        put_u32(&mut page[..], 16, self.freelist_count);
        put_u64(&mut page[..], 24, self.txn_id);
    }

    pub fn decode(page: &[u8; PAGE_SIZE]) -> Result<Self> {
        if page[0] != kind::META {
            return Err(DxError::corrupt("meta page has the wrong type"));
        }
        Ok(Self {
            page_count: get_u32(&page[..], 4),
            catalog_root: get_u32(&page[..], 8),
            freelist_head: get_u32(&page[..], 12),
            freelist_count: get_u32(&page[..], 16),
            txn_id: get_u64(&page[..], 24),
        })
    }
}
