//! Page encryption: AES-256-GCM per page, keys from 32 raw bytes or Argon2id.
//!
//! Every sealed page carries `nonce (12 B) | tag (16 B)` in its trailer. The nonce is
//! random for every write (96-bit random nonces keep the collision probability far
//! below 2^-40 even after 10^8 page writes); the page id is the associated data, so
//! pages cannot be swapped or moved without detection. Because whole pages are
//! encrypted, keys, indexes and metadata are protected too — not just values.
//!
//! The header's key-check block is an encryption of 32 zero bytes bound to the
//! database id: opening with a wrong key fails with [`DxError::WrongKey`] before any
//! data page is read.

use aes_gcm::aead::Generate;
use aes_gcm::aead::inout::InOutBuf;
use aes_gcm::{AeadInOut, Aes256Gcm, Key, KeyInit};

type Nonce = aes_gcm::aead::Nonce<Aes256Gcm>;
type Tag = aes_gcm::aead::Tag<Aes256Gcm>;

use crate::cipher::{PageCipher, PlainCipher};
use crate::error::{DxError, Result};
use crate::header::{FLAG_ENCRYPTED, FileHeader, KDF_ARGON2ID, KDF_RAW, KEY_CHECK_LEN, KdfParams};
use crate::page::{PAGE_SIZE, PageId, USABLE};

/// A database key: 32 raw bytes, or a passphrase stretched with Argon2id.
#[derive(Clone)]
pub enum EncryptionKey {
    Raw([u8; 32]),
    Passphrase(Vec<u8>),
}

impl Drop for EncryptionKey {
    fn drop(&mut self) {
        match self {
            EncryptionKey::Raw(k) => k.fill(0),
            EncryptionKey::Passphrase(p) => p.fill(0),
        }
    }
}

/// Argon2id parameters for new databases (OWASP recommendation: 19 MiB, t=2, p=1).
const ARGON_M_KIB: u32 = 19 * 1024;
const ARGON_T: u32 = 2;
const ARGON_P: u32 = 1;

const NONCE_LEN: usize = 12;
const TAG_LEN: usize = 16;
const CHECK_PLAIN_LEN: usize = 32;

struct AesGcmCipher {
    aead: Aes256Gcm,
}

fn nonce_from(b: &[u8]) -> Result<Nonce> {
    Nonce::try_from(b).map_err(|_| DxError::Crypto)
}

fn tag_from(b: &[u8]) -> Result<Tag> {
    Tag::try_from(b).map_err(|_| DxError::Crypto)
}

fn random<const N: usize>() -> Result<[u8; N]> {
    <[u8; N]>::try_generate().map_err(|_| DxError::Crypto)
}

fn derive(key: &EncryptionKey, kdf: &KdfParams, salt: &[u8; 16]) -> Result<[u8; 32]> {
    match (key, kdf.kind) {
        (EncryptionKey::Raw(k), KDF_RAW) => Ok(*k),
        (EncryptionKey::Passphrase(p), KDF_ARGON2ID) => {
            let params = argon2::Params::new(kdf.m_cost_kib, kdf.t_cost, kdf.p_cost, Some(32))
                .map_err(|_| DxError::corrupt("invalid key derivation parameters in header"))?;
            let argon =
                argon2::Argon2::new(argon2::Algorithm::Argon2id, argon2::Version::V0x13, params);
            let mut out = [0u8; 32];
            argon
                .hash_password_into(p, salt, &mut out)
                .map_err(|_| DxError::Crypto)?;
            Ok(out)
        }
        // A raw key for a passphrase database (or vice versa) can never be right.
        _ => Err(DxError::WrongKey),
    }
}

impl AesGcmCipher {
    fn new(mut key: [u8; 32]) -> Self {
        let aead = Aes256Gcm::new(&Key::<Aes256Gcm>::from(key));
        key.fill(0);
        Self { aead }
    }

    fn verify_check(&self, db_id: u64, check: &[u8; KEY_CHECK_LEN]) -> Result<()> {
        let mut data = [0u8; CHECK_PLAIN_LEN];
        data.copy_from_slice(&check[NONCE_LEN + TAG_LEN..NONCE_LEN + TAG_LEN + CHECK_PLAIN_LEN]);
        self.aead
            .decrypt_inout_detached(
                &nonce_from(&check[..NONCE_LEN])?,
                &check_aad(db_id),
                InOutBuf::from(&mut data[..]),
                &tag_from(&check[NONCE_LEN..NONCE_LEN + TAG_LEN])?,
            )
            .map_err(|_| DxError::WrongKey)?;
        if data != [0u8; CHECK_PLAIN_LEN] {
            return Err(DxError::WrongKey);
        }
        Ok(())
    }
}

fn check_aad(db_id: u64) -> [u8; 24] {
    let mut aad = [0u8; 24];
    aad[..16].copy_from_slice(b"DATAX-KEY-CHECK\0");
    aad[16..].copy_from_slice(&db_id.to_le_bytes());
    aad
}

impl PageCipher for AesGcmCipher {
    fn seal(&self, id: PageId, page: &mut [u8; PAGE_SIZE]) -> Result<()> {
        let nonce: [u8; NONCE_LEN] = random()?;
        let (body, trailer) = page.split_at_mut(USABLE);
        let tag = self
            .aead
            .encrypt_inout_detached(
                &nonce_from(&nonce)?,
                &id.to_le_bytes(),
                InOutBuf::from(body),
            )
            .map_err(|_| DxError::Crypto)?;
        trailer.fill(0);
        trailer[..NONCE_LEN].copy_from_slice(&nonce);
        trailer[NONCE_LEN..NONCE_LEN + TAG_LEN].copy_from_slice(&tag);
        Ok(())
    }

    fn open(&self, id: PageId, page: &mut [u8; PAGE_SIZE]) -> Result<()> {
        let (body, trailer) = page.split_at_mut(USABLE);
        let mut nonce = [0u8; NONCE_LEN];
        let mut tag = [0u8; TAG_LEN];
        nonce.copy_from_slice(&trailer[..NONCE_LEN]);
        tag.copy_from_slice(&trailer[NONCE_LEN..NONCE_LEN + TAG_LEN]);
        self.aead
            .decrypt_inout_detached(
                &nonce_from(&nonce)?,
                &id.to_le_bytes(),
                InOutBuf::from(body),
                &tag_from(&tag)?,
            )
            .map_err(|_| {
                DxError::corrupt(format!(
                    "page {id} failed authentication (corrupted or tampered)"
                ))
            })
    }

    fn is_encrypted(&self) -> bool {
        true
    }

    fn key_check(&self, db_id: u64) -> Result<[u8; KEY_CHECK_LEN]> {
        let nonce: [u8; NONCE_LEN] = random()?;
        let mut plain = [0u8; CHECK_PLAIN_LEN];
        let tag = self
            .aead
            .encrypt_inout_detached(
                &nonce_from(&nonce)?,
                &check_aad(db_id),
                InOutBuf::from(&mut plain[..]),
            )
            .map_err(|_| DxError::Crypto)?;
        let mut out = [0u8; KEY_CHECK_LEN];
        out[..NONCE_LEN].copy_from_slice(&nonce);
        out[NONCE_LEN..NONCE_LEN + TAG_LEN].copy_from_slice(&tag);
        out[NONCE_LEN + TAG_LEN..NONCE_LEN + TAG_LEN + CHECK_PLAIN_LEN].copy_from_slice(&plain);
        Ok(out)
    }
}

/// Header + cipher for a brand-new database.
pub fn new_header(key: Option<&EncryptionKey>) -> Result<(FileHeader, Box<dyn PageCipher>)> {
    let Some(key) = key else {
        return Ok((FileHeader::plain(), Box::new(PlainCipher)));
    };
    let mut header = FileHeader::plain();
    header.flags |= FLAG_ENCRYPTED;
    header.kdf = match key {
        EncryptionKey::Raw(_) => KdfParams {
            kind: KDF_RAW,
            ..KdfParams::default()
        },
        EncryptionKey::Passphrase(p) => {
            if p.is_empty() {
                return Err(DxError::InvalidArgument(
                    "passphrase must not be empty".into(),
                ));
            }
            KdfParams {
                kind: KDF_ARGON2ID,
                m_cost_kib: ARGON_M_KIB,
                t_cost: ARGON_T,
                p_cost: ARGON_P,
            }
        }
    };
    header.salt = random()?;
    let cipher = AesGcmCipher::new(derive(key, &header.kdf, &header.salt)?);
    header.key_check = cipher.key_check(header.db_id)?;
    Ok((header, Box::new(cipher)))
}

/// Cipher for a database whose header is lost, for reading what is left of it. The
/// key cannot be checked; a passphrase is useless without the salt.
pub fn cipher_without_header(key: Option<&EncryptionKey>) -> Result<Box<dyn PageCipher>> {
    match key {
        None => Ok(Box::new(PlainCipher)),
        Some(EncryptionKey::Raw(k)) => Ok(Box::new(AesGcmCipher::new(*k))),
        Some(EncryptionKey::Passphrase(_)) => Err(DxError::corrupt(
            "the header is lost, and with it the salt the passphrase needs",
        )),
    }
}

/// Cipher for an existing database, verifying the key against the header.
pub fn cipher_for(header: &FileHeader, key: Option<&EncryptionKey>) -> Result<Box<dyn PageCipher>> {
    match (header.is_encrypted(), key) {
        (false, None) => Ok(Box::new(PlainCipher)),
        (false, Some(_)) => Err(DxError::NotEncrypted),
        (true, None) => Err(DxError::KeyRequired),
        (true, Some(key)) => {
            let cipher = AesGcmCipher::new(derive(key, &header.kdf, &header.salt)?);
            cipher.verify_check(header.db_id, &header.key_check)?;
            Ok(Box::new(cipher))
        }
    }
}
