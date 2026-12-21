#![allow(clippy::unwrap_used, clippy::expect_used)]

//! Compaction: the file shrinks to the pages in use, every record and index
//! entry survives unchanged (in memory and after reopening), encrypted files
//! included, and the database keeps working afterwards.

mod common;

use std::collections::BTreeMap;
use std::ops::Bound;
use std::time::Duration;

use common::*;
use data_x_engine::{CollectionKind, Database, EncryptionKey, Options, PAGE_SIZE, ReadOps};

/// Everything a snapshot holds: per collection its records and, per index,
/// its (index key, primary key) entries.
type Dump = BTreeMap<
    String,
    (
        Vec<(Vec<u8>, Vec<u8>)>,
        BTreeMap<u8, Vec<(Vec<u8>, Vec<u8>)>>,
    ),
>;

fn dump(db: &Database) -> Dump {
    let r = db.begin_read().unwrap();
    r.check_integrity().unwrap();
    let mut out = Dump::new();
    for info in r.collections().unwrap() {
        let mut records = Vec::new();
        r.scan(
            &info.name,
            Bound::Unbounded,
            Bound::Unbounded,
            false,
            |k, v| {
                records.push((k.to_vec(), v.to_vec()));
                Ok(true)
            },
        )
        .unwrap();
        let mut indexes = BTreeMap::new();
        for idx in info.indexes.iter() {
            let mut entries = Vec::new();
            r.index_scan(
                &info.name,
                idx.id,
                Bound::Unbounded,
                Bound::Unbounded,
                false,
                |ik, pk| {
                    entries.push((ik.to_vec(), pk.to_vec()));
                    Ok(true)
                },
            )
            .unwrap();
            indexes.insert(idx.id, entries);
        }
        out.insert(info.name.to_string(), (records, indexes));
    }
    out
}

fn file_len(db: &Database) -> u64 {
    std::fs::metadata(db.path()).unwrap().len()
}

/// Random contents: two tables with indexes (one unique), a box, values from
/// a few bytes to several overflow pages, then random deletes.
fn fill(db: &Database, rng: &mut Rng, records: u64, keep_one_in: u64) {
    let mut w = db.begin_write().unwrap();
    w.create_collection("users", CollectionKind::Table).unwrap();
    w.create_index("users", 1, true).unwrap();
    w.create_index("users", 2, false).unwrap();
    w.create_collection("blobs", CollectionKind::Table).unwrap();
    w.create_collection("kv", CollectionKind::Box).unwrap();
    for n in 0..records {
        let email = format!("user{n}@x");
        let age = [(n % 90) as u8];
        let len = 20 + rng.below(400) as usize;
        let v = rng.bytes(len);
        w.put("users", &id(n), &v, &[(1, email.as_bytes()), (2, &age)])
            .unwrap();
        if n % 7 == 0 {
            let len = rng.below(3 * PAGE_SIZE as u64) as usize + 1;
            let v = rng.bytes(len);
            w.put("blobs", &id(n), &v, &[]).unwrap();
        }
        let k = format!("k{n}");
        let len = rng.below(64) as usize;
        let v = rng.bytes(len);
        w.put("kv", k.as_bytes(), &v, &[]).unwrap();
    }
    w.commit().unwrap();

    let mut w = db.begin_write().unwrap();
    for n in 0..records {
        if rng.below(keep_one_in) != 0 {
            w.delete("users", &id(n)).unwrap();
            w.delete("blobs", &id(n)).unwrap();
            if n % 2 == 0 {
                w.delete("kv", format!("k{n}").as_bytes()).unwrap();
            }
        }
    }
    w.commit().unwrap();
    db.checkpoint(true).unwrap();
}

fn assert_tight(db: &Database) {
    let s = db.stats().unwrap();
    assert_eq!(s.free_pages, 0);
    assert_eq!(file_len(db), s.page_count as u64 * PAGE_SIZE as u64);
    // The WAL holds no frame: cut to its 48-byte header.
    assert_eq!(std::fs::metadata(wal_of(db.path())).unwrap().len(), 48);
    let report = db.begin_read().unwrap().check_integrity().unwrap();
    assert_eq!(report.free_pages, 0);
    assert_eq!(report.pages, s.page_count);
}

#[test]
fn compaction_shrinks_the_file_and_keeps_every_entry() {
    for seed in 1..=6 {
        let dir = TempDir::new("compact");
        let db = open(&dir.db());
        let mut rng = Rng::new(seed);
        fill(&db, &mut rng, 3000, 5);
        let before = dump(&db);
        let len_before = file_len(&db);

        let c = db.compact().unwrap();
        assert!(c.pages_after < c.pages_before, "seed {seed}: {c:?}");
        assert!(file_len(&db) < len_before / 2, "seed {seed}");
        assert_tight(&db);
        assert_eq!(dump(&db), before, "seed {seed}");

        // Compacting a compact file changes nothing.
        let again = db.compact().unwrap();
        assert_eq!(again.pages_before, again.pages_after);
        assert_eq!(dump(&db), before);

        drop(db);
        let db = open(&dir.db());
        assert_eq!(dump(&db), before, "seed {seed} after reopening");
        assert_tight(&db);
    }
}

#[test]
fn the_database_keeps_working_after_compaction() {
    let dir = TempDir::new("compact-reuse");
    let mut db = open(&dir.db());
    let mut rng = Rng::new(42);
    fill(&db, &mut rng, 2000, 4);
    for round in 0..4u64 {
        db.compact().unwrap();
        assert_tight(&db);
        // Writes after compaction append pages again and reuse freed ones.
        let mut w = db.begin_write().unwrap();
        for n in 0..500 {
            let len = rng.below(2 * PAGE_SIZE as u64) as usize + 1;
            let v = rng.bytes(len);
            w.put("blobs", &id(10_000 * (round + 1) + n), &v, &[])
                .unwrap();
            if n % 3 == 0 {
                w.delete("blobs", &id(10_000 * round + n)).unwrap();
            }
        }
        w.commit().unwrap();
        let expected = dump(&db);
        drop(db);
        db = open(&dir.db());
        assert_eq!(dump(&db), expected, "round {round}");
    }
}

#[test]
fn encrypted_databases_compact_and_reopen() {
    let dir = TempDir::new("compact-enc");
    let options = || Options {
        key: Some(EncryptionKey::Raw([7u8; 32])),
        ..Options::default()
    };
    let db = Database::open(dir.db(), options()).unwrap();
    let mut rng = Rng::new(9);
    fill(&db, &mut rng, 1500, 3);
    let before = dump(&db);
    let c = db.compact().unwrap();
    assert!(c.pages_after < c.pages_before);
    assert_tight(&db);
    drop(db);
    let db = Database::open(dir.db(), options()).unwrap();
    assert_eq!(dump(&db), before);
}

#[test]
fn compaction_waits_for_readers_and_their_snapshot_stays_intact() {
    let dir = TempDir::new("compact-reader");
    let db = open(&dir.db());
    let mut rng = Rng::new(3);
    fill(&db, &mut rng, 1500, 4);
    let before = dump(&db);

    let r = db.begin_read().unwrap();
    let reader = std::thread::spawn(move || {
        std::thread::sleep(Duration::from_millis(150));
        // Compaction is waiting for this snapshot: it still reads the old layout.
        let mut n = 0;
        r.scan(
            "users",
            Bound::Unbounded,
            Bound::Unbounded,
            false,
            |_, _| {
                n += 1;
                Ok(true)
            },
        )
        .unwrap();
        r.check_integrity().unwrap();
        n
    });
    db.compact().unwrap();
    let users = reader.join().unwrap();
    assert_eq!(users, before["users"].0.len());
    assert_tight(&db);
    assert_eq!(dump(&db), before);
}

#[test]
fn closing_cuts_the_wal_to_its_header() {
    let dir = TempDir::new("compact-wal");
    let db = open(&dir.db());
    let mut rng = Rng::new(11);
    fill(&db, &mut rng, 1500, 2);
    let mut w = db.begin_write().unwrap();
    w.put("blobs", &id(1), &rng.bytes(4 * PAGE_SIZE), &[])
        .unwrap();
    w.commit().unwrap();
    assert!(std::fs::metadata(wal_of(&dir.db())).unwrap().len() > 48);
    let expected = dump(&db);
    drop(db);
    assert_eq!(std::fs::metadata(wal_of(&dir.db())).unwrap().len(), 48);
    let db = open(&dir.db());
    assert_eq!(dump(&db), expected);
}

#[test]
fn an_empty_database_compacts() {
    let dir = TempDir::new("compact-empty");
    let db = open(&dir.db());
    let c = db.compact().unwrap();
    assert_eq!(c.pages_before, c.pages_after);
    assert_tight(&db);

    // Everything deleted: back to the size of a new database.
    let mut rng = Rng::new(5);
    fill(&db, &mut rng, 1000, 1_000_000);
    let mut w = db.begin_write().unwrap();
    for name in ["users", "blobs", "kv"] {
        w.clear(name).unwrap();
    }
    w.commit().unwrap();
    db.compact().unwrap();
    assert_tight(&db);
    // One empty root page per collection (3) and index (2) remains.
    assert_eq!(db.stats().unwrap().page_count, c.pages_after + 5);
}

#[test]
fn compaction_packs_half_empty_pages() {
    let dir = TempDir::new("compact-dense");
    let db = open(&dir.db());
    let mut w = db.begin_write().unwrap();
    w.create_collection("c", CollectionKind::Table).unwrap();
    w.create_index("c", 1, false).unwrap();
    for n in 0..20_000u64 {
        // Index keys in random order: their pages split half full.
        let ik = (n.wrapping_mul(0x9E37_79B9_7F4A_7C15) >> 40).to_be_bytes();
        w.put("c", &id(n), &[7u8; 60], &[(1, &ik)]).unwrap();
    }
    w.commit().unwrap();
    // Every second record gone: pages stay in use, half empty.
    let mut w = db.begin_write().unwrap();
    for n in (0..20_000u64).step_by(2) {
        w.delete("c", &id(n)).unwrap();
    }
    w.commit().unwrap();
    let before = dump(&db);
    let c = db.compact().unwrap();
    assert!(
        (c.pages_after as f64) < c.pages_before as f64 * 0.6,
        "{c:?}"
    );
    assert_tight(&db);
    assert_eq!(dump(&db), before);
}
