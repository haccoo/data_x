#![allow(clippy::unwrap_used, clippy::expect_used)]

//! Crash and corruption behaviour. A crash is a child process that dies with the
//! database open (see `common::crash`); its files are then opened here, optionally
//! as copies with a torn WAL tail.

mod common;

use std::fs;
use std::path::Path;

use common::*;
use data_x_engine::{CollectionKind, Database, Durability, DxError, Options, ReadOps};

/// Commits `n` transactions; transaction `t` writes keys `t*10 .. t*10+10`.
fn write_txns(db: &Database, from: u64, n: u64) {
    for t in from..from + n {
        let mut w = db.begin_write().unwrap();
        for i in 0..10 {
            w.put("c", &id(t * 10 + i), &vec![t as u8; 300], &[])
                .unwrap();
        }
        w.commit().unwrap();
    }
}

fn snapshot_files(dir: &TempDir, tag: &str) -> std::path::PathBuf {
    let copy = dir.path(&format!("{tag}.dx"));
    fs::copy(dir.db(), &copy).unwrap();
    fs::copy(wal_of(&dir.db()), wal_of(&copy)).unwrap();
    copy
}

/// A database with table `c` and `txns` transactions in the WAL only.
fn filled(path: &Path, durability: Durability, txns: u64) -> Database {
    let db = open_with(path, |o| {
        o.checkpoint_frames = u64::MAX;
        o.durability = durability;
    });
    let mut w = db.begin_write().unwrap();
    w.create_collection("c", CollectionKind::Table).unwrap();
    w.commit().unwrap();
    write_txns(&db, 0, txns);
    db
}

#[test]
fn normal_durability_survives_an_app_crash() {
    let dir = crash("normal_durability_survives_an_app_crash", |path| {
        filled(path, Durability::Normal, 20)
    });
    let db = open(&dir.db());
    assert_eq!(db.begin_read().unwrap().count("c").unwrap(), 200);
}

#[test]
fn full_durability_survives_an_app_crash() {
    let dir = crash("full_durability_survives_an_app_crash", |path| {
        filled(path, Durability::Full, 20)
    });
    let db = open(&dir.db());
    assert_eq!(db.begin_read().unwrap().count("c").unwrap(), 200);
}

#[test]
fn torn_wal_tail_keeps_a_transaction_prefix() {
    let dir = crash("torn_wal_tail_keeps_a_transaction_prefix", |path| {
        filled(path, Options::default().durability, 30)
    });

    let wal_len = fs::metadata(wal_of(&dir.db())).unwrap().len();
    let mut rng = Rng::new(7);
    let mut last_count = 0;
    let mut cuts: Vec<u64> = (0..25).map(|_| rng.below(wal_len)).collect();
    cuts.sort_unstable();
    for (i, cut) in cuts.into_iter().enumerate() {
        let copy = snapshot_files(&dir, &format!("torn{i}"));
        let f = fs::OpenOptions::new()
            .write(true)
            .open(wal_of(&copy))
            .unwrap();
        f.set_len(cut).unwrap();
        drop(f);

        let db2 = open(&copy);
        let r = db2.begin_read().unwrap();
        let count = match r.count("c") {
            Ok(c) => c,
            Err(DxError::CollectionNotFound(_)) => 0,
            Err(e) => panic!("unexpected error {e}"),
        };
        assert_eq!(
            count % 10,
            0,
            "transactions are all-or-nothing (cut at {cut})"
        );
        assert!(count >= last_count, "a longer WAL never recovers less");
        last_count = count;
        // Every visible transaction is complete and intact.
        let mut out = Vec::new();
        for k in 0..count {
            assert!(r.get("c", &id(k), &mut out).unwrap());
            assert_eq!(out, vec![(k / 10) as u8; 300]);
        }
        drop(r);
        // The recovered database accepts new writes.
        let mut w = db2.begin_write().unwrap();
        w.create_collection("c", CollectionKind::Table).unwrap();
        w.put("c", &id(10_000), b"after", &[]).unwrap();
        w.commit().unwrap();
    }
}

#[test]
fn checkpoint_then_crash_and_wal_reuse() {
    let dir = crash("checkpoint_then_crash_and_wal_reuse", |path| {
        let db = open_with(path, |o| o.checkpoint_frames = 40);
        let mut w = db.begin_write().unwrap();
        w.create_collection("c", CollectionKind::Table).unwrap();
        w.commit().unwrap();
        write_txns(&db, 0, 100); // several automatic checkpoints, WAL reused in between
        assert!(db.checkpoint(true).unwrap());
        write_txns(&db, 100, 3); // a few frames in the new generation
        db
    });
    let r = open(&dir.db()).begin_read().unwrap().count("c").unwrap();
    assert_eq!(r, 1030);
}

#[test]
fn corrupted_page_is_detected() {
    let dir = TempDir::new("corrupt");
    {
        let db = open(&dir.db());
        let mut w = db.begin_write().unwrap();
        w.create_collection("c", CollectionKind::Table).unwrap();
        for i in 0..2000 {
            w.put("c", &id(i), &[9u8; 200], &[]).unwrap();
        }
        w.commit().unwrap();
    } // clean close checkpoints everything into the main file

    // Flip one byte in the middle of the file (a data page).
    let mut bytes = fs::read(dir.db()).unwrap();
    let mid = bytes.len() / 2 + 100;
    bytes[mid] ^= 0x55;
    fs::write(dir.db(), &bytes).unwrap();

    let db = open(&dir.db());
    let r = db.begin_read().unwrap();
    let mut out = Vec::new();
    let mut corrupt = false;
    for i in 0..2000 {
        match r.get("c", &id(i), &mut out) {
            Ok(_) => {}
            Err(DxError::Corrupt(_)) => {
                corrupt = true;
                break;
            }
            Err(e) => panic!("unexpected error {e}"),
        }
    }
    assert!(corrupt, "a flipped byte must be reported as corruption");
}

#[test]
fn not_a_database_and_foreign_wal() {
    let dir = TempDir::new("foreign");
    fs::write(dir.db(), b"definitely not a database").unwrap();
    assert!(matches!(
        Database::open(dir.db(), Options::default()),
        Err(DxError::NotADatabase)
    ));

    // A WAL from another database at the same path must not be replayed.
    let a = dir.path("a.dx");
    let b = dir.path("b.dx");
    {
        let db = open_with(&a, |o| o.checkpoint_frames = u64::MAX);
        let mut w = db.begin_write().unwrap();
        w.create_collection("c", CollectionKind::Table).unwrap();
        w.commit().unwrap();
        write_txns(&db, 0, 5);
        fs::copy(wal_of(&a), dir.path("a-wal-copy")).unwrap();
    }
    drop(open(&b));
    fs::copy(dir.path("a-wal-copy"), wal_of(&b)).unwrap();
    let db = open(&b);
    assert!(db.begin_read().unwrap().collection("c").unwrap().is_none());
}

#[test]
fn wal_of_another_version_is_refused_and_kept() {
    let dir = crash("wal_of_another_version_is_refused_and_kept", |path| {
        filled(path, Options::default().durability, 20)
    });
    let wal = wal_of(&dir.db());
    let original = fs::read(&wal).unwrap();
    let mut newer = original.clone();
    newer[8..12].copy_from_slice(&2u32.to_le_bytes());
    let crc = crc32fast::hash(&newer[..44]);
    newer[44..48].copy_from_slice(&crc.to_le_bytes());
    fs::write(&wal, &newer).unwrap();

    assert!(matches!(
        Database::open(dir.db(), Options::default()),
        Err(DxError::UnsupportedVersion(2))
    ));
    assert!(fs::read(&wal).unwrap() == newer, "the WAL is left alone");

    // The version that wrote it still finds every commit.
    fs::write(&wal, &original).unwrap();
    let db = open(&dir.db());
    assert_eq!(db.begin_read().unwrap().count("c").unwrap(), 200);
}

#[test]
fn checkpoint_waits_for_readers() {
    let dir = TempDir::new("ckpt-readers");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = u64::MAX);
    let mut w = db.begin_write().unwrap();
    w.create_collection("c", CollectionKind::Table).unwrap();
    w.commit().unwrap();
    write_txns(&db, 0, 5);
    let reader = db.begin_read().unwrap();
    assert!(
        !db.checkpoint(false).unwrap(),
        "skipped while a reader is active"
    );
    write_txns(&db, 5, 5);
    assert_eq!(
        reader.count("c").unwrap(),
        50,
        "the reader still sees its snapshot"
    );
    drop(reader);
    // That woke the checkpoint thread for the skipped one. This returns false when
    // the thread is at it right now; the work is done either way.
    db.checkpoint(false).unwrap();
    let start = std::time::Instant::now();
    while db.stats().unwrap().wal_frames > 0 {
        assert!(start.elapsed().as_secs() < 10, "never made up for");
        std::thread::sleep(std::time::Duration::from_millis(1));
    }
    assert_eq!(db.begin_read().unwrap().count("c").unwrap(), 100);
}
