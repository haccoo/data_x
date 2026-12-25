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

/// Two tables (one with indexes), a box with some large values, and free pages.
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
    for i in 1..=600u64 {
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
    model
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

fn every_page(encrypted: bool) {
    let dir = TempDir::new("repair");
    let model = {
        let db = open_as(&dir.db(), encrypted).unwrap();
        fill(&db)
    };
    let good = fs::read(dir.db()).unwrap();
    let pages = good.len() / PAGE_SIZE;
    let (damaged, target) = (dir.path("damaged.dx"), dir.path("repaired.dx"));
    let (mut unrepairable, mut without_loss, mut with_loss) = (vec![], 0, 0);
    for page in 0..pages {
        let mut bytes = good.clone();
        bytes[page * PAGE_SIZE + 90] ^= 0xff;
        fs::write(&damaged, &bytes).unwrap();
        match repair(&damaged, &target, key(encrypted).as_ref()) {
            Ok(report) => match check(&target, encrypted, &report, &model) {
                0 => without_loss += 1,
                _ => with_loss += 1,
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
    assert_eq!(unrepairable, [2], "only the catalog has no substitute");
    assert!(
        without_loss >= 5 && with_loss > 20,
        "{without_loss} {with_loss}"
    );
}

#[test]
fn any_damaged_page_costs_only_what_it_held() {
    every_page(false);
}

#[test]
fn any_damaged_page_of_an_encrypted_database() {
    every_page(true);
}

#[test]
fn many_damaged_pages() {
    let dir = TempDir::new("repair-many");
    let model = fill(&open_as(&dir.db(), false).unwrap());
    let good = fs::read(dir.db()).unwrap();
    let mut rng = Rng::new(11);
    for _ in 0..40 {
        let mut bytes = good.clone();
        for page in (0..good.len() / PAGE_SIZE).filter(|&p| p != 2) {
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
        let report = repair(&damaged, dir.path("repaired.dx"), None).unwrap();
        check(&dir.path("repaired.dx"), false, &report, &model);
    }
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
        if !contents(&db, "cars").contains_key(&id(600)[..]) {
            lost_the_last += 1;
        }
        let mut w = db.begin_write().unwrap();
        assert_eq!(w.next_ids("cars", 1).unwrap(), 601);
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
