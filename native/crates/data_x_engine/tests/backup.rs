#![allow(clippy::unwrap_used, clippy::expect_used)]

//! Backups, and swapping the file of a closed database.

mod common;

use std::fs;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};

use common::*;
use data_x_engine::{
    CollectionKind, Database, DxError, EncryptionKey, Options, PAGE_SIZE, ReadOps, replace,
    set_aside,
};

fn put(db: &Database, from: u64, n: u64, byte: u8) {
    let mut w = db.begin_write().unwrap();
    if w.collection("c").unwrap().is_none() {
        w.create_collection("c", CollectionKind::Table).unwrap();
    }
    for i in from..from + n {
        w.put("c", &id(i), &[byte; 500], &[]).unwrap();
    }
    w.commit().unwrap();
}

fn count(path: &Path) -> u64 {
    let db = open(path);
    let r = db.begin_read().unwrap();
    r.check_integrity().unwrap();
    r.count("c").unwrap()
}

/// A crashed database: its commits are only in the WAL.
fn crashed(test: &str) -> TempDir {
    crash(test, |path| {
        let db = open_with(path, |o| o.checkpoint_frames = u64::MAX);
        put(&db, 1, 100, 1);
        db
    })
}

#[test]
fn a_backup_is_one_snapshot_while_writes_go_on() {
    let dir = TempDir::new("backup");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = 200);
    put(&db, 1, 2000, 0);
    let stop = AtomicBool::new(false);
    /// Stops the writer also when an assertion below fails: the scope waits for it.
    struct Stop<'a>(&'a AtomicBool);
    impl Drop for Stop<'_> {
        fn drop(&mut self) {
            self.0.store(true, Ordering::Relaxed);
        }
    }
    std::thread::scope(|s| {
        let _stop = Stop(&stop);
        // Every commit sets all records to one value.
        s.spawn(|| {
            let mut b = 1u8;
            while !stop.load(Ordering::Relaxed) {
                put(&db, 1, 2000, b);
                b = b.wrapping_add(1);
            }
        });
        for i in 0..8 {
            let target = dir.path(&format!("b{i}.dx"));
            db.backup(&target).unwrap();
            assert_eq!(count(&target), 2000);
            let copy = open(&target);
            let r = copy.begin_read().unwrap();
            let mut v = Vec::new();
            r.get("c", &id(1), &mut v).unwrap();
            let first = v.clone();
            for k in 2..=2000 {
                v.clear();
                r.get("c", &id(k), &mut v).unwrap();
                assert!(v == first, "record {k} is from another commit");
            }
        }
    });
}

#[test]
fn free_pages_do_not_matter() {
    let dir = TempDir::new("backup-free");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = u64::MAX);
    put(&db, 1, 2000, 1);
    // Pages allocated and freed in one transaction were never written.
    let mut w = db.begin_write().unwrap();
    w.create_collection("tmp", CollectionKind::Table).unwrap();
    for i in 1..500 {
        w.put("tmp", &id(i), &[2; 900], &[]).unwrap();
    }
    w.drop_collection("tmp").unwrap();
    w.clear("c").unwrap();
    w.put("c", &id(1), b"left", &[]).unwrap();
    w.commit().unwrap();
    assert!(db.stats().unwrap().free_pages > 50);
    db.backup(dir.path("b.dx")).unwrap();
    assert_eq!(count(&dir.path("b.dx")), 1);
    put(&open(&dir.path("b.dx")), 2, 3000, 3); // reuses the free pages
    assert_eq!(count(&dir.path("b.dx")), 3001);
}

#[test]
fn a_backup_keeps_the_key() {
    let dir = TempDir::new("backup-key");
    for key in [
        EncryptionKey::Raw([5; 32]),
        EncryptionKey::Passphrase(b"correct horse".to_vec()),
    ] {
        let _ = fs::remove_file(dir.db());
        let with = |key: Option<EncryptionKey>| Options {
            key,
            ..Options::default()
        };
        let db = Database::open(dir.db(), with(Some(key.clone()))).unwrap();
        put(&db, 1, 50, 0x41);
        let target = dir.path("b.dx");
        db.backup(&target).unwrap();
        assert!(
            !fs::read(&target)
                .unwrap()
                .windows(32)
                .any(|w| w == [0x41; 32]),
            "readable without the key"
        );
        assert!(matches!(
            Database::open(&target, with(None)),
            Err(DxError::KeyRequired)
        ));
        let wrong = EncryptionKey::Raw([6; 32]);
        assert!(matches!(
            Database::open(&target, with(Some(wrong))),
            Err(DxError::WrongKey)
        ));
        let copy = Database::open(&target, with(Some(key.clone()))).unwrap();
        assert_eq!(copy.begin_read().unwrap().count("c").unwrap(), 50);
        drop((copy, db));
        // Put back in place, it still opens with that key only.
        assert!(replace(dir.db(), &target, None, None).is_err());
        replace(dir.db(), &target, Some(&key), None).unwrap();
        let db = Database::open(dir.db(), with(Some(key))).unwrap();
        assert_eq!(db.begin_read().unwrap().count("c").unwrap(), 50);
    }
}

#[test]
fn a_backup_never_replaces_an_open_database_and_fails_on_damage() {
    let dir = TempDir::new("backup-refused");
    let db = open(&dir.db());
    put(&db, 1, 3000, 1);
    assert!(matches!(db.backup(dir.db()), Err(DxError::Locked)));
    let other = open(&dir.path("other.dx"));
    assert!(matches!(
        db.backup(dir.path("other.dx")),
        Err(DxError::Locked)
    ));
    drop(other);
    assert!(db.backup(dir.path("missing/b.dx")).is_err());

    db.backup(dir.path("b.dx")).unwrap();
    let before = fs::read(dir.path("b.dx")).unwrap();
    drop(db);
    let mut bytes = fs::read(dir.db()).unwrap();
    bytes[40 * PAGE_SIZE + 100] ^= 0xff;
    fs::write(dir.db(), bytes).unwrap();
    assert!(matches!(
        open(&dir.db()).backup(dir.path("b.dx")),
        Err(DxError::Corrupt(_))
    ));
    assert!(fs::read(dir.path("b.dx")).unwrap() == before, "backup lost");
    let left: Vec<_> = fs::read_dir(&dir.0)
        .unwrap()
        .map(|e| e.unwrap().file_name().into_string().unwrap())
        .filter(|n| n.contains("tmp"))
        .collect();
    assert!(left.is_empty(), "{left:?}");
}

#[test]
fn a_wal_left_behind_never_reaches_the_new_file() {
    let dir = crashed("a_wal_left_behind_never_reaches_the_new_file");
    let wal = fs::read(wal_of(&dir.db())).unwrap();
    {
        let src = open(&dir.path("src.dx"));
        put(&src, 1, 7, 9);
        src.backup(dir.path("b.dx")).unwrap();
    }
    // The state after a crash between the swap and removing the old WAL, twice
    // with the same backup.
    for _ in 0..2 {
        fs::copy(dir.path("b.dx"), dir.path("tmp.dx")).unwrap();
        let before = fs::read(wal_of(&dir.db())).ok();
        replace(dir.db(), dir.path("tmp.dx"), None, None).unwrap();
        assert!(!wal_of(&dir.db()).exists() && !dir.path("tmp.dx").exists());
        fs::write(wal_of(&dir.db()), before.unwrap_or_else(|| wal.clone())).unwrap();
        assert_eq!(count(&dir.db()), 7);
        // A WAL with commits of this very file.
        let db = open_with(&dir.db(), |o| o.checkpoint_frames = u64::MAX);
        put(&db, 1000, 5, 1);
        let unclean = fs::read(wal_of(&dir.db())).unwrap();
        drop(db);
        fs::write(wal_of(&dir.db()), unclean).unwrap();
    }
}

#[test]
fn replace_can_keep_the_old_files() {
    let dir = crashed("replace_can_keep_the_old_files");
    {
        let src = open(&dir.path("new.dx"));
        put(&src, 1, 7, 9);
    }
    let keep = dir.path("kept.dx");
    fs::write(&keep, b"x").unwrap();
    assert!(replace(dir.db(), dir.path("new.dx"), None, Some(&keep)).is_err());
    fs::remove_file(&keep).unwrap();
    replace(dir.db(), dir.path("new.dx"), None, Some(&keep)).unwrap();
    assert_eq!(count(&dir.db()), 7);
    assert_eq!(count(&keep), 100, "with the commits in its WAL");
    assert_eq!(count(&dir.db()), 7);
}

#[test]
fn set_aside_moves_a_closed_database() {
    let dir = crashed("set_aside_moves_a_closed_database");
    let aside = dir.path("aside.dx");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = u64::MAX);
    assert!(matches!(set_aside(dir.db(), &aside), Err(DxError::Locked)));
    drop(db);
    assert!(set_aside(dir.path("none.dx"), &aside).is_err());
    set_aside(dir.db(), &aside).unwrap();
    assert!(!dir.db().exists() && !wal_of(&dir.db()).exists());
    assert_eq!(count(&aside), 100);
    // Nothing is overwritten.
    put(&open(&dir.db()), 1, 3, 1);
    assert!(set_aside(dir.db(), &aside).is_err());
    assert_eq!(count(&dir.db()), 3);
}
