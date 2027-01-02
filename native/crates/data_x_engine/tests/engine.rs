#![allow(clippy::unwrap_used, clippy::expect_used)]

mod common;

use std::collections::BTreeMap;
use std::ops::Bound;

use common::*;
use data_x_engine::{CollectionKind, Database, Durability, DxError, Options, ReadOps};

fn all_entries(r: &impl ReadOps, coll: &str, reverse: bool) -> Vec<(Vec<u8>, Vec<u8>)> {
    let mut v = Vec::new();
    r.scan(coll, Bound::Unbounded, Bound::Unbounded, reverse, |k, p| {
        v.push((k.to_vec(), p.to_vec()));
        Ok(true)
    })
    .unwrap();
    v
}

#[test]
fn put_get_delete_and_reopen() {
    let dir = TempDir::new("basic");
    {
        let db = open(&dir.db());
        let mut w = db.begin_write().unwrap();
        w.create_collection("users", CollectionKind::Table).unwrap();
        for i in 1..=100u64 {
            w.put("users", &id(i), format!("user-{i}").as_bytes(), &[])
                .unwrap();
        }
        assert!(w.delete("users", &id(50)).unwrap());
        assert!(!w.delete("users", &id(50)).unwrap());
        w.commit().unwrap();
    }
    let db = open(&dir.db());
    let r = db.begin_read().unwrap();
    let mut out = Vec::new();
    assert!(r.get("users", &id(1), &mut out).unwrap());
    assert_eq!(out, b"user-1");
    assert!(!r.get("users", &id(50), &mut out).unwrap());
    assert_eq!(r.count("users").unwrap(), 99);
    assert_eq!(r.collection("users").unwrap().unwrap().next_id, 101);
}

#[test]
fn uncommitted_changes_are_discarded() {
    let dir = TempDir::new("rollback");
    let db = open(&dir.db());
    let mut w = db.begin_write().unwrap();
    w.create_collection("c", CollectionKind::Box).unwrap();
    w.put("c", b"a", b"1", &[]).unwrap();
    w.commit().unwrap();

    let mut w = db.begin_write().unwrap();
    w.put("c", b"b", b"2", &[]).unwrap();
    w.rollback();
    {
        let mut w = db.begin_write().unwrap();
        w.put("c", b"c", b"3", &[]).unwrap();
        // dropped without commit
    }
    let r = db.begin_read().unwrap();
    assert!(r.contains("c", b"a").unwrap());
    assert!(!r.contains("c", b"b").unwrap());
    assert!(!r.contains("c", b"c").unwrap());
}

/// Random operations checked against a BTreeMap model, across commits, rollbacks,
/// checkpoints and reopenings.
#[test]
fn randomized_model_check() {
    let dir = TempDir::new("model");
    let mut model: BTreeMap<Vec<u8>, Vec<u8>> = BTreeMap::new();
    let mut rng = Rng::new(42);
    let mut db = open_with(&dir.db(), |o| o.checkpoint_frames = 200);
    {
        let mut w = db.begin_write().unwrap();
        w.create_collection("m", CollectionKind::Box).unwrap();
        w.commit().unwrap();
    }

    for round in 0..60 {
        let mut w = db.begin_write().unwrap();
        let mut pending = model.clone();
        for _ in 0..300 {
            let span = if rng.below(10) == 0 { 900 } else { 24 };
            let key_len = 1 + rng.below(span) as usize;
            let key = if rng.below(3) == 0 && !pending.is_empty() {
                // reuse an existing key
                let n = rng.below(pending.len() as u64) as usize;
                pending.keys().nth(n).unwrap().clone()
            } else {
                rng.bytes(key_len)
            };
            match rng.below(10) {
                0..=5 => {
                    let vlen = match rng.below(20) {
                        0 => 20_000 + rng.below(70_000) as usize, // overflow chain
                        1..=3 => rng.below(4000) as usize,
                        _ => rng.below(120) as usize,
                    };
                    let v = rng.bytes(vlen);
                    let replaced = w.put("m", &key, &v, &[]).unwrap();
                    assert_eq!(replaced, pending.insert(key, v).is_some());
                }
                _ => {
                    let found = w.delete("m", &key).unwrap();
                    assert_eq!(found, pending.remove(&key).is_some());
                }
            }
        }
        // The writer sees its own changes.
        assert_eq!(
            all_entries(&w, "m", false),
            pending.clone().into_iter().collect::<Vec<_>>()
        );

        if rng.below(5) == 0 {
            w.rollback();
        } else {
            w.commit().unwrap();
            model = pending;
        }

        if round % 7 == 3 {
            drop(db);
            db = open_with(&dir.db(), |o| o.checkpoint_frames = 200);
        }

        let r = db.begin_read().unwrap();
        let expected: Vec<_> = model.clone().into_iter().collect();
        assert_eq!(
            all_entries(&r, "m", false),
            expected,
            "forward scan, round {round}"
        );
        let mut rev = expected.clone();
        rev.reverse();
        assert_eq!(
            all_entries(&r, "m", true),
            rev,
            "reverse scan, round {round}"
        );
        assert_eq!(r.count("m").unwrap(), model.len() as u64);
        r.check_integrity().unwrap();

        // Random range checks.
        for _ in 0..5 {
            let (la, lb) = (1 + rng.below(3) as usize, 1 + rng.below(3) as usize);
            let a = rng.bytes(la);
            let b = rng.bytes(lb);
            let (lo, hi) = if a <= b { (a, b) } else { (b, a) };
            let mut got = Vec::new();
            r.scan(
                "m",
                Bound::Included(&lo),
                Bound::Excluded(&hi),
                false,
                |k, _| {
                    got.push(k.to_vec());
                    Ok(true)
                },
            )
            .unwrap();
            let want: Vec<_> = model
                .range(lo.clone()..hi.clone())
                .map(|(k, _)| k.clone())
                .collect();
            assert_eq!(got, want);

            let mut got = Vec::new();
            r.scan(
                "m",
                Bound::Excluded(&lo),
                Bound::Included(&hi),
                true,
                |k, _| {
                    got.push(k.to_vec());
                    Ok(true)
                },
            )
            .unwrap();
            let mut want: Vec<_> = model
                .range((Bound::Excluded(lo.clone()), Bound::Included(hi.clone())))
                .map(|(k, _)| k.clone())
                .collect();
            want.reverse();
            assert_eq!(got, want);
        }
    }
}

#[test]
fn sequential_ids_fill_pages_densely() {
    let dir = TempDir::new("dense");
    let db = open(&dir.db());
    let mut w = db.begin_write().unwrap();
    w.create_collection("t", CollectionKind::Table).unwrap();
    for i in 1..=20_000u64 {
        w.put("t", &id(i), &[7u8; 100], &[]).unwrap();
    }
    w.commit().unwrap();
    let stats = db.stats().unwrap();
    // 20k × ~117 B ≈ 2.3 MB ≈ 143 full pages; allow a little slack for internals.
    assert!(
        stats.page_count < 170,
        "append splits should keep pages full, got {}",
        stats.page_count
    );
}

#[test]
fn freed_pages_are_reused() {
    let dir = TempDir::new("reuse");
    let db = open(&dir.db());
    let mut w = db.begin_write().unwrap();
    w.create_collection("b", CollectionKind::Box).unwrap();
    w.commit().unwrap();

    let big = vec![1u8; 500_000];
    let mut high_water = 0;
    for round in 0..10 {
        let mut w = db.begin_write().unwrap();
        w.put("b", b"blob", &big, &[]).unwrap();
        w.commit().unwrap();
        let pc = db.stats().unwrap().page_count;
        if round == 1 {
            high_water = pc;
        }
        if round > 1 {
            assert_eq!(pc, high_water, "overwriting a blob must reuse freed pages");
        }
    }

    let mut w = db.begin_write().unwrap();
    w.drop_collection("b").unwrap();
    w.commit().unwrap();
    let stats = db.stats().unwrap();
    assert!(stats.free_pages as u64 >= (500_000 / 16_000) as u64);
    db.begin_read().unwrap().check_integrity().unwrap();
}

/// Insert many records, then delete them all in random order: merges and root
/// collapses must free every page except the empty roots.
#[test]
fn delete_everything_frees_pages() {
    let dir = TempDir::new("drain");
    let db = open(&dir.db());
    let mut w = db.begin_write().unwrap();
    w.create_collection("d", CollectionKind::Box).unwrap();
    w.create_index("d", 1, false).unwrap();
    let mut rng = Rng::new(9);
    let mut keys: Vec<Vec<u8>> = (0..30_000u32)
        .map(|i| {
            let len = 4 + rng.below(40) as usize;
            let mut k = rng.bytes(len);
            k.extend_from_slice(&i.to_be_bytes());
            k
        })
        .collect();
    for k in &keys {
        let mut ik = k[..2].to_vec();
        ik.push(0);
        w.put("d", k, &[3u8; 150], &[(1, &ik)]).unwrap();
    }
    w.commit().unwrap();
    let full = db.stats().unwrap().page_count;
    db.begin_read().unwrap().check_integrity().unwrap();

    // Fisher-Yates shuffle, then delete in chunks with integrity checks in between.
    for i in (1..keys.len()).rev() {
        let j = rng.below(i as u64 + 1) as usize;
        keys.swap(i, j);
    }
    for chunk in keys.chunks(5000) {
        let mut w = db.begin_write().unwrap();
        for k in chunk {
            assert!(w.delete("d", k).unwrap());
        }
        w.commit().unwrap();
        db.begin_read().unwrap().check_integrity().unwrap();
    }
    let r = db.begin_read().unwrap();
    let report = r.check_integrity().unwrap();
    assert_eq!(report.records, 0);
    // header + meta + catalog root + collection root + index root are in use.
    assert_eq!(report.tree_pages, 3);
    assert_eq!(report.free_pages, full - 5);
}

#[test]
fn snapshot_isolation() {
    let dir = TempDir::new("snapshot");
    let db = open(&dir.db());
    let mut w = db.begin_write().unwrap();
    w.create_collection("c", CollectionKind::Box).unwrap();
    w.put("c", b"k", b"old", &[]).unwrap();
    w.commit().unwrap();

    let before = db.begin_read().unwrap();
    let mut w = db.begin_write().unwrap();
    w.put("c", b"k", b"new", &[]).unwrap();
    w.put("c", b"k2", b"x", &[]).unwrap();

    let mut out = Vec::new();
    before.get("c", b"k", &mut out).unwrap();
    assert_eq!(out, b"old", "uncommitted writes are invisible");
    w.commit().unwrap();

    before.get("c", b"k", &mut out).unwrap();
    assert_eq!(out, b"old", "an older snapshot keeps its view after commit");
    assert!(!before.contains("c", b"k2").unwrap());

    let after = db.begin_read().unwrap();
    after.get("c", b"k", &mut out).unwrap();
    assert_eq!(out, b"new");
}

#[test]
fn concurrent_readers_and_writer() {
    let dir = TempDir::new("concurrent");
    let db = open_with(&dir.db(), |o| {
        o.checkpoint_frames = 64;
        o.durability = Durability::Normal;
    });
    {
        let mut w = db.begin_write().unwrap();
        w.create_collection("c", CollectionKind::Table).unwrap();
        w.commit().unwrap();
    }

    let writer = {
        let db = db.clone();
        std::thread::spawn(move || {
            for batch in 0..200u64 {
                let mut w = db.begin_write().unwrap();
                for i in 0..50u64 {
                    let n = batch * 50 + i + 1;
                    // Each record stores the batch number; a batch is all-or-nothing.
                    w.put("c", &id(n), &batch.to_le_bytes(), &[]).unwrap();
                }
                w.commit().unwrap();
            }
        })
    };

    let readers: Vec<_> = (0..4)
        .map(|_| {
            let db = db.clone();
            std::thread::spawn(move || {
                for _ in 0..200 {
                    let r = db.begin_read().unwrap();
                    let count = r.count("c").unwrap();
                    assert_eq!(count % 50, 0, "a snapshot never sees half a transaction");
                    let mut seen = 0u64;
                    r.scan("c", Bound::Unbounded, Bound::Unbounded, false, |_, _| {
                        seen += 1;
                        Ok(true)
                    })
                    .unwrap();
                    assert_eq!(seen, count);
                }
            })
        })
        .collect();

    writer.join().unwrap();
    for r in readers {
        r.join().unwrap();
    }
    assert_eq!(db.begin_read().unwrap().count("c").unwrap(), 10_000);
    db.begin_read().unwrap().check_integrity().unwrap();
}

#[test]
fn second_open_is_rejected() {
    let dir = TempDir::new("lock");
    let _db = open(&dir.db());
    match Database::open(dir.db(), Options::default()) {
        Err(DxError::Locked) => {}
        other => panic!("expected Locked, got {:?}", other.map(|_| ())),
    }
}

#[test]
fn unique_and_multi_entry_indexes() {
    let dir = TempDir::new("index");
    let db = open(&dir.db());
    let mut w = db.begin_write().unwrap();
    w.create_collection("people", CollectionKind::Table)
        .unwrap();
    w.create_index("people", 1, true).unwrap(); // email
    w.create_index("people", 2, false).unwrap(); // tags (multi-entry)

    w.put(
        "people",
        &id(1),
        b"ada",
        &[(1, b"ada@x\0"), (2, b"math\0"), (2, b"code\0")],
    )
    .unwrap();
    w.put("people", &id(2), b"bob", &[(1, b"bob@x\0"), (2, b"code\0")])
        .unwrap();

    // Unique violation is reported before anything changes; the txn stays usable.
    let err = w
        .put("people", &id(3), b"eve", &[(1, b"ada@x\0")])
        .unwrap_err();
    assert!(matches!(err, DxError::UniqueViolation { index: 1, .. }));
    assert!(!w.is_poisoned());
    assert!(!w.contains("people", &id(3)).unwrap());

    // Re-putting a record with its own unique key is fine.
    w.put(
        "people",
        &id(1),
        b"ada2",
        &[(1, b"ada@x\0"), (2, b"math\0")],
    )
    .unwrap();
    w.commit().unwrap();

    let r = db.begin_read().unwrap();
    let tag = |t: &[u8]| {
        let mut ids = Vec::new();
        r.index_scan(
            "people",
            2,
            Bound::Included(t),
            Bound::Included(t),
            false,
            |_, pk| {
                ids.push(u64::from_be_bytes(pk.try_into().unwrap()));
                Ok(true)
            },
        )
        .unwrap();
        ids
    };
    assert_eq!(
        tag(b"code\0"),
        vec![2],
        "stale multi-entry key removed on update"
    );
    assert_eq!(tag(b"math\0"), vec![1]);

    let mut owner = Vec::new();
    r.index_scan(
        "people",
        1,
        Bound::Included(b"bob@x\0"),
        Bound::Included(b"bob@x\0"),
        false,
        |_, pk| {
            owner = pk.to_vec();
            Ok(false)
        },
    )
    .unwrap();
    assert_eq!(owner, id(2));
    drop(r);

    let mut w = db.begin_write().unwrap();
    assert!(w.delete("people", &id(2)).unwrap());
    w.put("people", &id(4), b"bea", &[(1, b"bob@x\0")]).unwrap(); // email is free again
    w.commit().unwrap();
    let r = db.begin_read().unwrap();
    let mut n = 0;
    r.index_scan(
        "people",
        2,
        Bound::Unbounded,
        Bound::Unbounded,
        false,
        |_, _| {
            n += 1;
            Ok(true)
        },
    )
    .unwrap();
    assert_eq!(n, 1);
    r.check_integrity().unwrap();
}

#[test]
fn table_sequences() {
    let dir = TempDir::new("seq");
    let db = open(&dir.db());
    let mut w = db.begin_write().unwrap();
    w.create_collection("t", CollectionKind::Table).unwrap();
    assert_eq!(w.next_ids("t", 10).unwrap(), 1);
    assert_eq!(w.next_ids("t", 1).unwrap(), 11);
    w.put("t", &id(100), b"x", &[]).unwrap();
    assert_eq!(w.next_ids("t", 1).unwrap(), 101);
    w.create_collection("b", CollectionKind::Box).unwrap();
    assert!(matches!(
        w.next_ids("b", 1),
        Err(DxError::CollectionKindMismatch(_))
    ));
    assert!(matches!(
        w.create_collection("t", CollectionKind::Box),
        Err(DxError::CollectionKindMismatch(_))
    ));
    w.commit().unwrap();
}

#[test]
fn clear_and_collections_listing() {
    let dir = TempDir::new("clear");
    let db = open(&dir.db());
    let mut w = db.begin_write().unwrap();
    w.create_collection("b", CollectionKind::Box).unwrap();
    w.create_collection("a", CollectionKind::Table).unwrap();
    for i in 0..5000u32 {
        w.put("b", &i.to_be_bytes(), &[0u8; 64], &[]).unwrap();
    }
    let names: Vec<_> = w
        .collections()
        .unwrap()
        .into_iter()
        .map(|c| c.name.to_string())
        .collect();
    assert_eq!(names, vec!["a", "b"]);
    w.commit().unwrap();

    let mut w = db.begin_write().unwrap();
    assert_eq!(w.clear("b").unwrap(), 5000);
    assert_eq!(w.count("b").unwrap(), 0);
    w.commit().unwrap();
    assert_eq!(all_entries(&db.begin_read().unwrap(), "b", false).len(), 0);
}

#[test]
fn key_validation() {
    let dir = TempDir::new("keys");
    let db = open(&dir.db());
    let mut w = db.begin_write().unwrap();
    w.create_collection("b", CollectionKind::Box).unwrap();
    assert!(matches!(w.put("b", b"", b"x", &[]), Err(DxError::EmptyKey)));
    assert!(matches!(
        w.put("b", &[1u8; 1025], b"x", &[]),
        Err(DxError::KeyTooLarge(1025))
    ));
    w.put("b", &[1u8; 1024], &[2u8; 100_000], &[]).unwrap();
    assert!(matches!(
        w.put("missing", b"k", b"x", &[]),
        Err(DxError::CollectionNotFound(_))
    ));
    w.commit().unwrap();
}

#[test]
fn catalog_cache_follows_changes_and_snapshots() {
    let dir = TempDir::new("catalog_cache");
    let db = open(&dir.db());
    {
        let mut w = db.begin_write().unwrap();
        w.create_collection("c", CollectionKind::Table).unwrap();
        w.put("c", &id(1), b"a", &[]).unwrap();
        w.commit().unwrap();
    }
    let old = db.begin_read().unwrap();
    assert_eq!(old.count("c").unwrap(), 1); // remembered by the reader

    let mut w = db.begin_write().unwrap();
    assert_eq!(w.count("c").unwrap(), 1); // remembered by the writer
    w.put("c", &id(2), b"b", &[]).unwrap();
    assert_eq!(
        w.count("c").unwrap(),
        2,
        "own change wins over the cached read"
    );
    w.create_index("c", 1, false).unwrap();
    assert_eq!(w.collection("c").unwrap().unwrap().indexes.len(), 1);
    assert!(w.drop_collection("c").unwrap());
    assert!(w.collection("c").unwrap().is_none());
    assert!(matches!(
        w.get("c", &id(1), &mut Vec::new()),
        Err(DxError::CollectionNotFound(_))
    ));
    w.create_collection("c", CollectionKind::Box).unwrap();
    assert_eq!(w.count("c").unwrap(), 0);
    w.commit().unwrap();

    // The old snapshot still sees the table as it was; a new one sees the box.
    let info = old.collection("c").unwrap().unwrap();
    assert_eq!((info.kind, info.count), (CollectionKind::Table, 1));
    let mut out = Vec::new();
    assert!(old.get("c", &id(1), &mut out).unwrap());
    let new = db.begin_read().unwrap();
    let info = new.collection("c").unwrap().unwrap();
    assert_eq!((info.kind, info.count), (CollectionKind::Box, 0));

    // A rolled-back writer leaves nothing behind.
    let mut w = db.begin_write().unwrap();
    w.drop_collection("c").unwrap();
    drop(w);
    assert!(db.begin_read().unwrap().collection("c").unwrap().is_some());
}

/// Fresh table ids take the append shortcut (compare with the last key first).
/// Keys of other lengths in the same collection can sort after them, so the
/// shortcut also meets keys that do not go last: results must match a model.
#[test]
fn append_shortcut_matches_a_model() {
    for seed in 1..=8u64 {
        let dir = TempDir::new("append");
        let db = open(&dir.db());
        let mut rng = Rng::new(seed);
        let mut model: BTreeMap<Vec<u8>, Vec<u8>> = BTreeMap::new();
        let mut w = db.begin_write().unwrap();
        w.create_collection("t", CollectionKind::Table).unwrap();
        w.commit().unwrap();
        let mut next = 1u64;
        for round in 0..40 {
            let mut w = db.begin_write().unwrap();
            for _ in 0..300 {
                let key = match rng.below(10) {
                    // Mostly ascending fresh ids, sometimes with gaps.
                    0..=5 => {
                        next += 1 + rng.below(3) * rng.below(2) * 50;
                        next.to_be_bytes().to_vec()
                    }
                    // An existing or older id.
                    6 => (1 + rng.below(next)).to_be_bytes().to_vec(),
                    // Keys that are not 8 bytes long; many sort after every id.
                    7 | 8 => {
                        let len = [1, 3, 9, 12, 20][rng.below(5) as usize];
                        let mut k = rng.bytes(len);
                        if rng.below(2) == 0 {
                            k[0] = 0xff;
                        }
                        k
                    }
                    _ => {
                        if let Some(k) = model
                            .keys()
                            .nth(rng.below(model.len().max(1) as u64) as usize)
                            .cloned()
                        {
                            assert!(w.delete("t", &k).unwrap());
                            model.remove(&k);
                        }
                        continue;
                    }
                };
                let len = if rng.below(20) == 0 {
                    20_000
                } else {
                    1 + rng.below(200) as usize
                };
                let value = rng.bytes(len);
                w.put("t", &key, &value, &[]).unwrap();
                model.insert(key, value);
            }
            w.commit().unwrap();
            let r = db.begin_read().unwrap();
            let expected: Vec<_> = model.iter().map(|(k, v)| (k.clone(), v.clone())).collect();
            assert_eq!(
                all_entries(&r, "t", false),
                expected,
                "seed {seed} round {round}"
            );
            r.check_integrity().unwrap();
        }
    }
}

/// A process that is being started holds the files of this one for a moment, and
/// with them the lock of a database that has just been closed.
#[cfg(unix)]
#[test]
fn starting_processes_does_not_lock_a_closed_database() {
    use std::sync::atomic::{AtomicBool, Ordering};
    let dir = TempDir::new("lock-fork");
    drop(open(&dir.db()));
    let stop = AtomicBool::new(false);
    let failed = std::thread::scope(|s| {
        for _ in 0..2 {
            s.spawn(|| {
                while !stop.load(Ordering::Relaxed) {
                    let _ = std::process::Command::new("true").status();
                }
            });
        }
        let start = std::time::Instant::now();
        let mut failed = None;
        while failed.is_none() && start.elapsed().as_millis() < 1000 {
            failed = Database::open(dir.db(), Options::default()).err();
        }
        stop.store(true, Ordering::Relaxed);
        failed
    });
    assert!(failed.is_none(), "{failed:?}");
}
