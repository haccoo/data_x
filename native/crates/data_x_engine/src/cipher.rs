//! Page protection: every page written to the WAL or the main file goes through a
//! [`PageCipher`]. The plain cipher adds a CRC32 bound to the page id; the AES-GCM
//! cipher (see `crypto` module) encrypts and authenticates the page body.

use crate::error::{DxError, Result};
use crate::header::KEY_CHECK_LEN;
use crate::page::{PAGE_SIZE, PageId, USABLE, get_u32, put_u32};

pub trait PageCipher: Send + Sync {
    /// Protects `page[..USABLE]` in place and fills the trailer.
    fn seal(&self, id: PageId, page: &mut [u8; PAGE_SIZE]) -> Result<()>;
    /// Verifies the trailer and restores the plain body in place.
    fn open(&self, id: PageId, page: &mut [u8; PAGE_SIZE]) -> Result<()>;
    fn is_encrypted(&self) -> bool;
    /// The header's key-check block for a file with this id (zeros without a key).
    fn key_check(&self, db_id: u64) -> Result<[u8; KEY_CHECK_LEN]>;
}

/// No encryption: CRC32 over `page_id || body`, stored in the first 4 trailer bytes.
pub struct PlainCipher;

fn page_crc(id: PageId, body: &[u8]) -> u32 {
    let mut h = crc32fast::Hasher::new();
    h.update(&id.to_le_bytes());
    h.update(body);
    h.finalize()
}

impl PageCipher for PlainCipher {
    fn seal(&self, id: PageId, page: &mut [u8; PAGE_SIZE]) -> Result<()> {
        let crc = page_crc(id, &page[..USABLE]);
        page[USABLE..].fill(0);
        put_u32(&mut page[..], USABLE, crc);
        Ok(())
    }

    fn open(&self, id: PageId, page: &mut [u8; PAGE_SIZE]) -> Result<()> {
        let stored = get_u32(&page[..], USABLE);
        let actual = page_crc(id, &page[..USABLE]);
        if stored != actual {
            return Err(DxError::corrupt(format!(
                "checksum mismatch on page {id} (stored {stored:#010x}, computed {actual:#010x})"
            )));
        }
        Ok(())
    }

    fn is_encrypted(&self) -> bool {
        false
    }

    fn key_check(&self, _db_id: u64) -> Result<[u8; KEY_CHECK_LEN]> {
        Ok([0; KEY_CHECK_LEN])
    }
}
