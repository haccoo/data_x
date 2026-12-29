#![allow(clippy::unwrap_used, clippy::expect_used)]

//! Repair, checked against a model: whatever page is damaged, every record that
//! comes back is exactly the stored one, and every missing one is counted.

mod common;

use std::collections::BTreeMap;
use std::fs;
use std::ops::Bound;
use std::path::Path;

use common::*;
use data_x_engine::{
    CollectionKind, Database, DxError, EncryptionKey, Options, PAGE_SIZE, ReadOps, RepairReport,
    repair,
};

type Model = BTreeMap<&'static str, BTreeMap<Vec<u8>, Vec<u8>>>;

fn key(encrypted: bool) -> Option<EncryptionKey> {
    encrypted.then(|| EncryptionKey::Raw([7; 32]))
}

fn open_as(path: &Path, encrypted: bool) -> Result<Database, DxError> {
    Database::open(
        path,
        Options {
            key: key(encrypted),
            checkpoint_frames: u64::MAX,
            ..Options::default()
        },
    )
}

/// Two tables (one with indexes), a box with some large values, and free pages that
/// still hold records as they once were.
fn fill(db: &Database) -> Model {
    let mut model = Model::new();
    let mut rng = Rng::new(3);
    let mut w = db.begin_write().unwrap();
    w.create_collection("cars", CollectionKind::Table).unwrap();
    w.create_index("cars", 1, false).unwrap();
    w.create_index("cars", 2, true).unwrap();
    w.create_collection("cities", CollectionKind::Table)
        .unwrap();
    w.create_collection("cache", CollectionKind::Box).unwrap();
    for i in 1..=900u64 {
        let v = rng.bytes(300);
        let by = [i as u8 % 9 + 1];
        w.put("cars", &id(i), &v, &[(1, &by), (2, &id(i))]).unwrap();
        model.entry("cars").or_default().insert(id(i).to_vec(), v);
    }
    for i in 1..=50u64 {
        let v = rng.bytes(40);
        w.put("cities", &id(i), &v, &[]).unwrap();
        model.entry("cities").or_default().insert(id(i).to_vec(), v);
    }
    for i in 0..60u32 {
        let k = format!("key/{i:03}").into_bytes();
        let v = rng.bytes(if i % 10 == 0 { 40_000 } else { 200 });
        w.put("cache", &k, &v, &[]).unwrap();
        model.entry("cache").or_default().insert(k, v);
    }
    w.commit().unwrap();
    let mut w = db.begin_write().unwrap();
    for i in 200..=320u64 {
        w.delete("cars", &id(i)).unwrap();
        model.get_mut("cars").unwrap().remove(&id(i)[..]);
    }
    w.commit().unwrap();
    // Freed pages keep their content: old versions of records that still exist.
    let mut w = db.begin_write().unwrap();
    w.clear("cities").unwrap();
    for i in 321..=460u64 {
        w.delete("cars", &id(i)).unwrap();
    }
    w.commit().unwrap();
    let mut w = db.begin_write().unwrap();
    for i in 321..=460u64 {
        let v = rng.bytes(if i < 400 { 150 } else { 90 });
        w.put("cars", &id(i), &v, &[(1, &[5]), (2, &id(i))])
            .unwrap();
        model.get_mut("cars").unwrap().insert(id(i).to_vec(), v);
    }
    for i in 1..=50u64 {
        let v = rng.bytes(41);
        w.put("cities", &id(i), &v, &[]).unwrap();
        model.get_mut("cities").unwrap().insert(id(i).to_vec(), v);
    }
    w.commit().unwrap();
    model
}

/// Page kinds, read from an unencrypted file.
fn kinds(file: &[u8]) -> Vec<u8> {
    file.chunks(PAGE_SIZE).map(|p| p[0]).collect()
}
const LEAF: u8 = 3;
const INTERNAL: u8 = 4;
const OVERFLOW: u8 = 5;

/// The file as a version before 0.5.0 wrote it: no tags, no copy of the catalog.
fn as_before_tags(file: &mut [u8]) {
    for (id, p) in file.chunks_mut(PAGE_SIZE).enumerate().skip(1) {
        match p[0] {
            LEAF | INTERNAL => p[12..16].fill(0),
            2 => p[32..PAGE_SIZE - 32].fill(0),
            _ => continue,
        }
        let mut crc = crc32fast::Hasher::new();
        crc.update(&(id as u32).to_le_bytes());
        crc.update(&p[..PAGE_SIZE - 32]);
        p[PAGE_SIZE - 32..PAGE_SIZE - 28].copy_from_slice(&crc.finalize().to_le_bytes());
    }
}

fn contents(db: &Database, name: &str) -> BTreeMap<Vec<u8>, Vec<u8>> {
    let mut out = BTreeMap::new();
    let r = db.begin_read().unwrap();
    r.scan(name, Bound::Unbounded, Bound::Unbounded, false, |k, v| {
        out.insert(k.to_vec(), v.to_vec());
        Ok(true)
    })
    .unwrap();
    out
}

/// Checks the repaired file against the model and returns the number of lost records.
fn check(target: &Path, encrypted: bool, report: &RepairReport, model: &Model) -> u64 {
    let db = open_as(target, encrypted).unwrap();
    db.begin_read().unwrap().check_integrity().unwrap();
    let mut lost = 0;
    for c in &report.collections {
        let stored = &model[c.name.as_str()];
        let found = contents(&db, &c.name);
        assert_eq!(c.recovered, found.len() as u64, "{}", c.name);
        assert_eq!(c.recovered + c.lost, stored.len() as u64, "{}", c.name);
        for (k, v) in &found {
            assert_eq!(stored.get(k), Some(v), "{}: a changed record", c.name);
        }
        lost += c.lost;
    }
    assert_eq!(report.collections_missing, report.collections.len() < 3);
    lost
}

fn every_page(encrypted: bool, old: bool) {
    let dir = TempDir::new("repair");
    // The same work gives the same pages; only here can their kind be read.
    let kinds = {
        fill(&open_as(&dir.path("plain.dx"), false).unwrap());
        kinds(&fs::read(dir.path("plain.dx")).unwrap())
    };
    assert!(kinds.iter().filter(|&&k| k == INTERNAL).count() >= 2);
    let model = {
        let db = open_as(&dir.db(), encrypted).unwrap();
        fill(&db)
    };
    let mut good = fs::read(dir.db()).unwrap();
    if old {
        as_before_tags(&mut good);
    }
    let pages = good.len() / PAGE_SIZE;
    let (damaged, target) = (dir.path("damaged.dx"), dir.path("repaired.dx"));
    let (mut unrepairable, mut with_loss) = (vec![], 0);
    for page in 0..pages {
        let mut bytes = good.clone();
        bytes[page * PAGE_SIZE + 90] ^= 0xff;
        fs::write(&damaged, &bytes).unwrap();
        match repair(&damaged, &target, key(encrypted).as_ref()) {
            Ok(report) => match check(&target, encrypted, &report, &model) {
                0 => {}
                _ => {
                    assert!([LEAF, OVERFLOW].contains(&kinds[page]), "page {page}");
                    with_loss += 1;
                }
            },
            Err(DxError::Corrupt(_)) => unrepairable.push(page),
            Err(e) => panic!("page {page}: {e}"),
        }
        assert!(
            fs::read(&damaged).unwrap() == bytes,
            "the damaged file changed"
        );
        assert!(!wal_of(&damaged).exists());
    }
    let expected: &[usize] = if old { &[2] } else { &[] };
    assert_eq!(unrepairable, expected);
    assert!(with_loss > 20, "{with_loss}");
}

#[test]
fn any_damaged_page_costs_only_what_it_held() {
    every_page(false, false);
}

#[test]
fn any_damaged_page_of_an_encrypted_database() {
    every_page(true, false);
}

#[test]
fn any_damaged_page_of_a_file_from_before_the_tags() {
    every_page(false, true);
}

/// Damages the given pages of a filled database and repairs it.
fn lost_with(dir: &TempDir, good: &[u8], model: &Model, pages: &[usize]) -> u64 {
    let mut bytes = good.to_vec();
    for page in pages {
        bytes[page * PAGE_SIZE + 90] ^= 0xff;
    }
    fs::write(dir.path("damaged.dx"), &bytes).unwrap();
    let target = dir.path("repaired.dx");
    let report = repair(dir.path("damaged.dx"), &target, None).unwrap();
    check(&target, false, &report, model)
}

#[test]
fn every_page_above_the_records_damaged_at_once() {
    let dir = TempDir::new("repair-inner");
    let model = fill(&open_as(&dir.db(), false).unwrap());
    let good = fs::read(dir.db()).unwrap();
    let kinds = kinds(&good);
    let mut inner: Vec<usize> = (0..kinds.len()).filter(|&p| kinds[p] == INTERNAL).collect();
    assert_eq!(lost_with(&dir, &good, &model, &inner), 0);
    inner.push(2); // and the catalog
    assert_eq!(lost_with(&dir, &good, &model, &inner), 0);

    // Without the freelist an old record cannot be told from a current one, so
    // what no page leads to stays lost instead of coming back changed.
    let free: Vec<usize> = (0..kinds.len()).filter(|&p| kinds[p] == 6).collect();
    assert!(!free.is_empty());
    inner.extend(free);
    assert!(lost_with(&dir, &good, &model, &inner) > 500);
}

#[test]
fn a_catalog_of_many_pages() {
    let dir = TempDir::new("repair-catalog");
    let names: Vec<String> = (0..900).map(|i| format!("collection-{i:04}")).collect();
    {
        let db = open_as(&dir.db(), false).unwrap();
        let mut w = db.begin_write().unwrap();
        for n in &names {
            w.create_collection(n, CollectionKind::Box).unwrap();
        }
        w.put(&names[700], b"k", b"v", &[]).unwrap();
        w.commit().unwrap();
        let r = db.begin_read().unwrap().check_integrity().unwrap();
        assert_eq!(r.untagged_pages, 0);
    }
    let mut bytes = fs::read(dir.db()).unwrap();
    assert_eq!(kinds(&bytes)[2], INTERNAL);
    bytes[2 * PAGE_SIZE + 90] ^= 0xff;
    fs::write(dir.db(), &bytes).unwrap();
    let report = repair(dir.db(), dir.path("repaired.dx"), None).unwrap();
    assert_eq!(report.collections.len(), names.len());
    assert!(report.collections_missing, "there might have been others");
    assert_eq!(
        contents(&open(&dir.path("repaired.dx")), &names[700]).len(),
        1
    );
}

#[test]
fn every_tree_page_names_its_tree() {
    let dir = TempDir::new("repair-tags");
    let db = open_as(&dir.db(), false).unwrap();
    let untagged = || {
        let r = db.begin_read().unwrap().check_integrity().unwrap();
        r.untagged_pages
    };
    fill(&db);
    assert_eq!(untagged(), 0);
    let mut rng = Rng::new(5);
    for round in 0..60 {
        let mut w = db.begin_write().unwrap();
        for _ in 0..200 {
            let i = rng.below(5000) + 1;
            if rng.below(3) == 0 {
                w.delete("cars", &id(i)).unwrap();
            } else {
                let len = rng.below(400) as usize;
                let v = rng.bytes(len);
                w.put("cars", &id(i), &v, &[(1, &[i as u8 | 1]), (2, &id(i))])
                    .unwrap();
            }
        }
        if round % 20 == 19 {
            w.clear("cars").unwrap();
            w.drop_index("cars", 1).unwrap();
            w.create_index("cars", 1, false).unwrap();
        }
        w.commit().unwrap();
        assert_eq!(untagged(), 0, "round {round}");
    }
    fill_again(&db, &mut rng);
    db.compact().unwrap();
    assert_eq!(untagged(), 0);
    drop(db);

    // Pages from before the tags get theirs when they are written, or all at once
    // by a compaction.
    let mut bytes = fs::read(dir.db()).unwrap();
    as_before_tags(&mut bytes);
    fs::write(dir.db(), &bytes).unwrap();
    let db = open_as(&dir.db(), false).unwrap();
    let pages = |db: &Database| {
        let r = db.begin_read().unwrap().check_integrity().unwrap();
        (r.untagged_pages, r.tree_pages)
    };
    let (untagged, all) = pages(&db);
    assert_eq!(untagged, all);
    fill_again(&db, &mut rng);
    assert!(pages(&db).0 < untagged);
    db.compact().unwrap();
    // The catalog is not rebuilt, but its entries were written.
    assert_eq!(pages(&db).0, 0);
}

fn fill_again(db: &Database, rng: &mut Rng) {
    let mut w = db.begin_write().unwrap();
    for i in 1..=300u64 {
        w.put(
            "cars",
            &id(i * 7),
            &rng.bytes(200),
            &[(1, &[9]), (2, &id(i * 7))],
        )
        .unwrap();
    }
    w.commit().unwrap();
}

#[test]
fn many_damaged_pages() {
    let dir = TempDir::new("repair-many");
    let model = fill(&open_as(&dir.db(), false).unwrap());
    let good = fs::read(dir.db()).unwrap();
    let mut rng = Rng::new(11);
    let mut repaired = 0;
    for _ in 0..150 {
        let mut bytes = good.clone();
        for page in 0..good.len() / PAGE_SIZE {
            if rng.below(4) == 0 {
                let at = page * PAGE_SIZE + rng.below(PAGE_SIZE as u64) as usize;
                bytes[at..(page + 1) * PAGE_SIZE].fill(rng.next() as u8);
            }
        }
        if rng.below(3) == 0 {
            let cut = 3 * PAGE_SIZE as u64 + rng.below((good.len() - 3 * PAGE_SIZE) as u64);
            bytes.truncate(cut as usize);
        }
        let damaged = dir.path("damaged.dx");
        fs::write(&damaged, &bytes).unwrap();
        match repair(&damaged, dir.path("repaired.dx"), None) {
            Ok(report) => {
                check(&dir.path("repaired.dx"), false, &report, &model);
                repaired += 1;
            }
            // Both the catalog and the meta page that copies it.
            Err(DxError::Corrupt(_)) => {}
            Err(e) => panic!("{e}"),
        }
    }
    assert!(repaired > 100, "{repaired}");
}

#[test]
fn commits_that_are_only_in_the_wal_are_recovered() {
    let dir = crash("commits_that_are_only_in_the_wal_are_recovered", |path| {
        let db = open_as(path, false).unwrap();
        fill(&db);
        db
    });
    let model = fill(&open_as(&dir.path("model.dx"), false).unwrap());
    let wal = fs::read(wal_of(&dir.db())).unwrap();
    // As it is, then without a header: the WAL still says which file it is from.
    for damage in [false, true] {
        let mut bytes = fs::read(dir.db()).unwrap();
        if damage {
            bytes[..PAGE_SIZE].fill(0);
            fs::write(dir.db(), &bytes).unwrap();
            assert!(matches!(
                open_as(&dir.db(), false),
                Err(DxError::NotADatabase)
            ));
        }
        let report = repair(dir.db(), dir.path("repaired.dx"), None).unwrap();
        assert_eq!(check(&dir.path("repaired.dx"), false, &report, &model), 0);
        assert!(fs::read(wal_of(&dir.db())).unwrap() == wal, "WAL changed");
    }
}

#[test]
fn ids_of_lost_records_are_not_used_again() {
    let dir = TempDir::new("repair-ids");
    fill(&open_as(&dir.db(), false).unwrap());
    let good = fs::read(dir.db()).unwrap();
    let mut lost_the_last = 0;
    for page in 3..good.len() / PAGE_SIZE {
        let mut bytes = good.clone();
        bytes[page * PAGE_SIZE + 90] ^= 0xff;
        fs::write(dir.path("damaged.dx"), &bytes).unwrap();
        repair(dir.path("damaged.dx"), dir.path("repaired.dx"), None).unwrap();
        let db = open(&dir.path("repaired.dx"));
        if !contents(&db, "cars").contains_key(&id(900)[..]) {
            lost_the_last += 1;
        }
        let mut w = db.begin_write().unwrap();
        assert_eq!(w.next_ids("cars", 1).unwrap(), 901);
    }
    assert!(lost_the_last > 0);
}

#[test]
fn what_cannot_be_repaired_is_refused() {
    let dir = TempDir::new("repair-refused");
    let target = dir.path("repaired.dx");
    assert!(matches!(
        repair(dir.db(), &target, None),
        Err(DxError::Io(_))
    ));
    for bytes in [vec![], vec![9u8; 5 * PAGE_SIZE]] {
        fs::write(dir.db(), bytes).unwrap();
        assert!(matches!(
            repair(dir.db(), &target, None),
            Err(DxError::Corrupt(_))
        ));
    }
    fs::remove_file(dir.db()).unwrap();

    let db = open_as(&dir.db(), true).unwrap();
    fill(&db);
    assert!(matches!(
        repair(dir.db(), &target, key(true).as_ref()),
        Err(DxError::Locked)
    ));
    drop(db);
    let wrong = EncryptionKey::Raw([8; 32]);
    assert!(matches!(
        repair(dir.db(), &target, Some(&wrong)),
        Err(DxError::WrongKey)
    ));
    assert!(matches!(
        repair(dir.db(), &target, None),
        Err(DxError::KeyRequired)
    ));
    assert!(!target.exists());
}
