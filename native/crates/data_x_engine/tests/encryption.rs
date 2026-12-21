#![allow(clippy::unwrap_used, clippy::expect_used)]

mod common;

use std::fs;

use common::*;
use data_x_engine::{CollectionKind, Database, DxError, EncryptionKey, Options, ReadOps};

fn with_key(key: EncryptionKey) -> Options {
    Options {
        key: Some(key),
        ..Options::default()
    }
}

fn fill(db: &Database) {
    let mut w = db.begin_write().unwrap();
    w.create_collection("secrets", CollectionKind::Box).unwrap();
    w.create_index("secrets", 1, true).unwrap();
    for i in 0..500u32 {
        let key = format!("user-{i:04}");
        let ik = format!("idx-{i:04}\0");
        w.put(
            "secrets",
            key.as_bytes(),
            b"TOP-SECRET-PAYLOAD",
            &[(1, ik.as_bytes())],
        )
        .unwrap();
    }
    w.commit().unwrap();
}

#[test]
fn raw_key_roundtrip_and_nothing_in_plaintext() {
    let dir = TempDir::new("enc-raw");
    let key = [7u8; 32];
    {
        let db = Database::open(dir.db(), with_key(EncryptionKey::Raw(key))).unwrap();
        assert!(db.is_encrypted());
        fill(&db);
        // Uncheckpointed frames live in the WAL: it must be encrypted as well.
        let wal = fs::read(wal_of(&dir.db())).unwrap();
        assert!(!contains(&wal, b"TOP-SECRET"), "WAL leaks plaintext values");
        assert!(!contains(&wal, b"user-0001"), "WAL leaks plaintext keys");
    }
    let file = fs::read(dir.db()).unwrap();
    for needle in [&b"TOP-SECRET"[..], b"user-0001", b"idx-0001", b"secrets"] {
        assert!(
            !contains(&file, needle),
            "main file leaks {:?}",
            String::from_utf8_lossy(needle)
        );
    }

    let db = Database::open(dir.db(), with_key(EncryptionKey::Raw(key))).unwrap();
    let r = db.begin_read().unwrap();
    let mut out = Vec::new();
    assert!(r.get("secrets", b"user-0042", &mut out).unwrap());
    assert_eq!(out, b"TOP-SECRET-PAYLOAD");
    r.check_integrity().unwrap();
}

#[test]
fn wrong_missing_or_unexpected_keys() {
    let dir = TempDir::new("enc-wrong");
    drop(Database::open(dir.db(), with_key(EncryptionKey::Raw([1u8; 32]))).unwrap());

    assert!(matches!(
        Database::open(dir.db(), with_key(EncryptionKey::Raw([2u8; 32]))),
        Err(DxError::WrongKey)
    ));
    assert!(matches!(
        Database::open(dir.db(), Options::default()),
        Err(DxError::KeyRequired)
    ));
    assert!(matches!(
        Database::open(dir.db(), with_key(EncryptionKey::Passphrase(b"x".to_vec()))),
        Err(DxError::WrongKey)
    ));

    let plain = dir.path("plain.dx");
    drop(Database::open(&plain, Options::default()).unwrap());
    assert!(matches!(
        Database::open(&plain, with_key(EncryptionKey::Raw([1u8; 32]))),
        Err(DxError::NotEncrypted)
    ));
}

#[test]
fn passphrase_with_argon2id() {
    let dir = TempDir::new("enc-pass");
    {
        let db = Database::open(
            dir.db(),
            with_key(EncryptionKey::Passphrase(b"correct horse".to_vec())),
        )
        .unwrap();
        fill(&db);
    }
    assert!(matches!(
        Database::open(
            dir.db(),
            with_key(EncryptionKey::Passphrase(b"wrong horse".to_vec()))
        ),
        Err(DxError::WrongKey)
    ));
    let db = Database::open(
        dir.db(),
        with_key(EncryptionKey::Passphrase(b"correct horse".to_vec())),
    )
    .unwrap();
    assert_eq!(db.begin_read().unwrap().count("secrets").unwrap(), 500);
}

#[test]
fn tampering_is_detected() {
    let dir = TempDir::new("enc-tamper");
    let key = [9u8; 32];
    drop({
        let db = Database::open(dir.db(), with_key(EncryptionKey::Raw(key))).unwrap();
        fill(&db);
        db
    });
    let mut bytes = fs::read(dir.db()).unwrap();
    let target = 3 * 16384 + 1000; // inside a data page
    bytes[target] ^= 1;
    fs::write(dir.db(), &bytes).unwrap();

    let db = Database::open(dir.db(), with_key(EncryptionKey::Raw(key))).unwrap();
    let err = db.begin_read().unwrap().check_integrity().unwrap_err();
    assert!(matches!(err, DxError::Corrupt(_)), "got {err}");
}

#[test]
fn encrypted_crash_recovery() {
    let dir = TempDir::new("enc-crash");
    let key = [3u8; 32];
    let mut o = with_key(EncryptionKey::Raw(key));
    o.checkpoint_frames = u64::MAX;
    let db = Database::open(dir.db(), o).unwrap();
    fill(&db);
    let copy = dir.path("copy.dx");
    fs::copy(dir.db(), &copy).unwrap();
    fs::copy(wal_of(&dir.db()), wal_of(&copy)).unwrap();
    let db2 = Database::open(&copy, with_key(EncryptionKey::Raw(key))).unwrap();
    assert_eq!(db2.begin_read().unwrap().count("secrets").unwrap(), 500);
    drop(db);
}

fn contains(hay: &[u8], needle: &[u8]) -> bool {
    hay.windows(needle.len()).any(|w| w == needle)
}
