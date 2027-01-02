#![allow(clippy::unwrap_used, clippy::expect_used)]

//! Damage inside the WAL and files that lost their end. What is opened afterwards is
//! a state that was committed; commits are only given up when that is unavoidable,
//! and never without a copy of the files.

mod common;

use std::collections::BTreeMap;
use std::fs;
use std::ops::Bound;
use std::path::{Path, PathBuf};

use common::*;
use data_x_engine::{
    CollectionKind, Database, DxError, EncryptionKey, Options, PAGE_SIZE, ReadOps, repair,
};

const HEADER: usize = 48;
const FRAME: usize = 32 + PAGE_SIZE;
const COMMITS: u64 = 40;
const RECORDS: u64 = 250;

fn key(encrypted: bool) -> Option<EncryptionKey> {
    encrypted.then(|| EncryptionKey::Raw([7; 32]))
}

fn try_open(path: &Path, encrypted: bool) -> Result<Database, DxError> {
    Database::open(
        path,
        Options {
            key: key(encrypted),
            checkpoint_frames: u64::MAX,
            ..Options::default()
        },
    )
}

/// Commit `n` changes some of `RECORDS` records, in no order, to the value `n`.
fn change(n: u64, mut put: impl FnMut(u64, u64)) {
    let mut rng = Rng::new(n);
    for _ in 0..1 + n % 3 {
        put(rng.below(RECORDS), n);
    }
}

fn commit(db: &Database, n: u64) {
    let mut w = db.begin_write().unwrap();
    change(n, |k, v| {
        w.put("c", &id(k), &value(v), &[]).unwrap();
    });
    // Tells which commit a state is.
    w.put("n", b"n", &n.to_be_bytes(), &[]).unwrap();
    w.commit().unwrap();
}

fn value(n: u64) -> Vec<u8> {
    let mut v = n.to_be_bytes().to_vec();
    v.resize(600, n as u8);
    v
}

fn create(path: &Path, encrypted: bool) -> Database {
    let db = try_open(path, encrypted).unwrap();
    let mut w = db.begin_write().unwrap();
    w.create_collection("c", CollectionKind::Table).unwrap();
    w.create_collection("n", CollectionKind::Box).unwrap();
    for k in 0..RECORDS {
        w.put("c", &id(k), &value(0), &[]).unwrap();
    }
    w.put("n", b"n", &0u64.to_be_bytes(), &[]).unwrap();
    w.commit().unwrap();
    assert!(db.checkpoint(true).unwrap());
    db
}

/// Checks that `db` holds exactly the state after one of the commits; which one.
fn state(db: &Database) -> u64 {
    let r = db.begin_read().unwrap();
    r.check_integrity().unwrap();
    let mut out = Vec::new();
    assert!(r.get("n", b"n", &mut out).unwrap());
    let n = u64::from_be_bytes(out[..].try_into().unwrap());
    let mut model: BTreeMap<u64, u64> = (0..RECORDS).map(|k| (k, 0)).collect();
    for i in 1..=n {
        change(i, |k, v| {
            model.insert(k, v);
        });
    }
    for (k, v) in model {
        assert!(r.get("c", &id(k), &mut out).unwrap());
        assert_eq!(out, value(v), "record {k} in state {n}");
    }
    n
}

/// Database and WAL of a process that died, to be damaged in many ways.
struct Files {
    dir: TempDir,
    main: Vec<u8>,
    wal: Vec<u8>,
    encrypted: bool,
}

impl Files {
    fn crashed(test: &str, encrypted: bool, work: impl FnOnce(&Database)) -> Self {
        let dir = crash(test, |path| {
            let db = create(path, encrypted);
            work(&db);
            db
        });
        let main = fs::read(dir.db()).unwrap();
        let wal = fs::read(wal_of(&dir.db())).unwrap();
        assert_eq!((wal.len() - HEADER) % FRAME, 0);
        Self {
            dir,
            main,
            wal,
            encrypted,
        }
    }

    fn frames(&self) -> usize {
        (self.wal.len() - HEADER) / FRAME
    }

    /// Puts the files back with this WAL, without what earlier tries kept.
    fn place(&self, wal: &[u8]) {
        for f in self.kept() {
            fs::remove_file(wal_of(&f)).unwrap();
            fs::remove_file(f).unwrap();
        }
        fs::write(self.dir.db(), &self.main).unwrap();
        fs::write(wal_of(&self.dir.db()), wal).unwrap();
    }

    fn open(&self) -> Result<Database, DxError> {
        try_open(&self.dir.db(), self.encrypted)
    }

    fn kept(&self) -> Vec<PathBuf> {
        fs::read_dir(&self.dir.0)
            .unwrap()
            .map(|e| e.unwrap().path())
            .filter(|p| {
                let name = p.file_name().unwrap().to_str().unwrap();
                name.starts_with("test.dx.damaged-") && !name.ends_with("-wal")
            })
            .collect()
    }

    fn page_of(&self, frame: usize) -> u32 {
        let o = HEADER + frame * FRAME;
        u32::from_le_bytes(self.wal[o..o + 4].try_into().unwrap())
    }

    fn txn_of(&self, frame: usize) -> u64 {
        let o = HEADER + frame * FRAME + 16;
        u64::from_le_bytes(self.wal[o..o + 8].try_into().unwrap())
    }
}

fn flip(wal: &mut [u8], at: usize, len: usize) {
    let end = wal.len().min(at + len);
    for b in &mut wal[at..end] {
        *b ^= 0x5a;
    }
}

/// Damages every `step`th frame in turn, `len` bytes from `at` within it.
fn each_frame(files: &Files, step: usize, at: usize, len: usize) -> (usize, usize) {
    // The copy of the page id is not part of the checksum.
    let harmless = at >= 28 && at + len <= 32;
    // The next frame is checked against the checksum in this one.
    let breaks_next = (at < 28 && at + len > 24) || at + len > FRAME;
    let n = files.frames();
    let last_txn = files.txn_of(n - 1);
    let (mut whole, mut lost) = (0, 0);
    for hit in (0..n).step_by(step) {
        let mut wal = files.wal.clone();
        flip(&mut wal, HEADER + hit * FRAME + at, len);
        files.place(&wal);
        let db = files.open().unwrap();
        let now = state(&db);
        if !harmless && (now == COMMITS || !files.kept().is_empty()) {
            // Commits that follow must not be written in front of the given up ones.
            let wal = fs::metadata(wal_of(&files.dir.db())).unwrap().len();
            assert_eq!(wal, HEADER as u64, "frame {hit}");
        }
        // It is told, once, what happened and how much is gone.
        match db.take_wal_recovery().unwrap() {
            Some(r) => {
                assert_eq!(r.original.as_ref(), files.kept().first());
                assert_eq!(r.lost_commits == 0, now == COMMITS, "frame {hit}");
                // Exact here, unless the damage also took the last commit.
                let lost = COMMITS - now;
                assert!(r.lost_commits == lost || (r.lost_commits + 1 == lost && breaks_next));
            }
            None => assert!(harmless || (now == COMMITS - 1 && files.kept().is_empty())),
        }
        assert_eq!(db.take_wal_recovery().unwrap(), None);
        drop(db);
        let newer = (hit + 1..n).any(|f| files.page_of(f) == files.page_of(hit));
        let only_the_last = files.txn_of(hit) == last_txn;
        if now == COMMITS {
            whole += 1;
            assert!(
                newer || harmless,
                "frame {hit}: nothing could replace its page"
            );
            assert!(files.kept().is_empty(), "frame {hit}: nothing was lost");
        } else if only_the_last {
            // The same as a commit that the crash cut short, unless its end is there.
            assert_eq!(now, COMMITS - 1);
            let end_is_there = hit != n - 1 && !(breaks_next && hit == n - 2);
            assert_eq!(files.kept().len(), usize::from(end_is_there), "frame {hit}");
        } else {
            lost += 1;
            let kept = files.kept();
            assert_eq!(kept.len(), 1, "frame {hit}: state {now}, files not kept");
            assert!(fs::read(&kept[0]).unwrap() == files.main);
            assert!(fs::read(wal_of(&kept[0])).unwrap() == wal);
        }
        // Whatever was given up stays so, and new commits follow.
        let db = files.open().unwrap();
        assert_eq!(db.take_wal_recovery().unwrap(), None, "already dealt with");
        assert_eq!(state(&db), now);
        commit(&db, now + 1);
        drop(db);
        assert_eq!(state(&files.open().unwrap()), now + 1);
    }
    (whole, lost)
}

fn written(test: &str, encrypted: bool) -> Files {
    Files::crashed(test, encrypted, |db| {
        (1..=COMMITS).for_each(|n| commit(db, n))
    })
}

#[test]
fn a_damaged_frame_costs_nothing_or_is_kept() {
    let files = written("a_damaged_frame_costs_nothing_or_is_kept", false);
    let (whole, lost) = each_frame(&files, 1, 5000, 60);
    assert!(whole > lost && lost > 0, "{whole} whole, {lost} lost");
}

#[test]
fn a_damaged_frame_of_an_encrypted_database() {
    let files = written("a_damaged_frame_of_an_encrypted_database", true);
    let (whole, lost) = each_frame(&files, 7, 5000, 60);
    assert!(whole > lost && lost > 0, "{whole} whole, {lost} lost");
}

#[test]
fn a_damaged_frame_header() {
    let files = written("a_damaged_frame_header", false);
    // The page, everything, the checksum, the copy of the page.
    for (at, len) in [(0, 4), (0, 32), (24, 4), (28, 4)] {
        each_frame(&files, 5, at, len);
    }
}

#[test]
fn a_frame_that_names_another_page() {
    // A page that has newer frames: the one that really lost its newest version
    // would be read as it once was.
    let files = written("a_frame_that_names_another_page", false);
    let n = files.frames();
    for hit in 0..n {
        if (hit + 1..n).any(|f| files.page_of(f) == files.page_of(hit)) {
            continue;
        }
        let Some(other) = (hit + 1..n).map(|f| files.page_of(f)).next() else {
            continue;
        };
        let mut wal = files.wal.clone();
        let at = HEADER + hit * FRAME;
        wal[at..at + 4].copy_from_slice(&other.to_le_bytes());
        files.place(&wal);
        assert!(state(&files.open().unwrap()) < COMMITS, "frame {hit}");
        assert_eq!(files.kept().len(), 1, "frame {hit}");
    }
}

#[test]
fn a_wal_from_before_the_page_copies() {
    // 0.5.0 wrote zeros there. Intact it opens as always; damaged it is kept.
    let mut files = written("a_wal_from_before_the_page_copies", false);
    for f in 0..files.frames() {
        let at = HEADER + f * FRAME + 28;
        files.wal[at..at + 4].fill(0);
    }
    files.place(&files.wal);
    assert_eq!(state(&files.open().unwrap()), COMMITS);
    for hit in (0..files.frames() - 10).step_by(20) {
        let mut wal = files.wal.clone();
        flip(&mut wal, HEADER + hit * FRAME + 5000, 60);
        files.place(&wal);
        assert!(state(&files.open().unwrap()) < COMMITS);
        assert_eq!(files.kept().len(), 1, "frame {hit}");
    }
}

#[test]
fn damage_from_one_frame_into_the_next() {
    let files = written("damage_from_one_frame_into_the_next", false);
    each_frame(&files, 2, FRAME - 30, 34);
}

#[test]
fn several_damaged_places() {
    let files = Files::crashed("several_damaged_places", false, |db| {
        (1..=COMMITS).for_each(|n| commit(db, n))
    });
    let mut rng = Rng::new(11);
    let mut newest = 0;
    for _ in 0..150 {
        let mut wal = files.wal.clone();
        for _ in 0..2 + rng.below(4) {
            // Lost blocks (zeros) as well as changed bytes.
            let at = HEADER + rng.below((wal.len() - HEADER) as u64) as usize;
            if rng.below(2) == 0 {
                let from = at / 4096 * 4096;
                let to = wal.len().min(from + 4096);
                wal[from.max(HEADER)..to].fill(0);
            } else {
                flip(&mut wal, at, 1 + rng.below(100) as usize);
            }
        }
        files.place(&wal);
        newest += u64::from(state(&files.open().unwrap()) == COMMITS);
    }
    assert!(newest > 0);
}

#[test]
fn frames_of_an_abandoned_history_are_not_used() {
    // What a version before 0.6.0 left behind: it opened a damaged WAL at the last
    // commit before the damage and went on writing over the frames behind it.
    let files = Files::crashed("frames_of_an_abandoned_history_are_not_used", false, |db| {
        (1..=COMMITS).for_each(|n| commit(db, n))
    });
    let other = files.dir.path("other.dx");
    let mut out = Vec::new();
    for hit in (1..files.frames()).step_by(3) {
        let mut damaged = files.wal.clone();
        flip(&mut damaged, HEADER + hit * FRAME + 5000, 60);
        // Where the commit begins that the damage is in.
        let txn = files.txn_of(hit);
        let first = (0..=hit).find(|&f| files.txn_of(f) == txn).unwrap();
        fs::write(&other, &files.main).unwrap();
        fs::write(wal_of(&other), &files.wal[..HEADER + first * FRAME]).unwrap();
        let live = try_open(&other, false).unwrap();
        for n in 1..=4u64 {
            let mut w = live.begin_write().unwrap();
            if n % 2 == 0 {
                w.put("c", &id(n * 50), &value(n), &[]).unwrap();
            }
            // No new key: the counts would give a mixture away.
            w.put("n", b"n", &(1000 + n).to_be_bytes(), &[]).unwrap();
            w.commit().unwrap();
            let mine = fs::read(wal_of(&other)).unwrap();
            if first == 0 || mine.len() > damaged.len() {
                break; // a WAL of its own, or nothing is left behind it
            }
            let mut wal = damaged.clone();
            wal[..mine.len()].copy_from_slice(&mine);
            files.place(&wal);
            let db = files.open().unwrap();
            let r = db.begin_read().unwrap();
            r.check_integrity().unwrap();
            assert!(r.get("n", b"n", &mut out).unwrap());
            assert_eq!(out, (1000 + n).to_be_bytes(), "frame {hit}, commit {n}");
        }
    }
}

#[test]
fn a_main_file_ahead_of_the_wal_is_never_mixed() {
    const COPIED: u64 = COMMITS - 6;
    // A reader keeps the WAL from being reset after everything was copied.
    let files = Files::crashed("a_main_file_ahead_of_the_wal_is_never_mixed", false, |db| {
        (1..=COPIED).for_each(|n| commit(db, n));
        let reader = db.begin_read().unwrap();
        assert!(!db.checkpoint(false).unwrap());
        (COPIED + 1..=COMMITS).for_each(|n| commit(db, n));
        std::mem::forget(reader);
    });
    let (mut ok, mut refused) = (0, 0);
    for hit in 0..files.frames() {
        let mut wal = files.wal.clone();
        flip(&mut wal, HEADER + hit * FRAME + 5000, 60);
        files.place(&wal);
        match files.open() {
            Ok(db) => {
                state(&db);
                ok += 1;
            }
            Err(DxError::Corrupt(_)) => {
                refused += 1;
                assert!(fs::read(files.dir.db()).unwrap() == files.main);
                assert!(fs::read(wal_of(&files.dir.db())).unwrap() == wal);
                // Only the records of the damaged page are missing, none is stale.
                let target = files.dir.path("repaired.dx");
                let report = repair(files.dir.db(), &target, None).unwrap();
                let cars = report.collections.iter().find(|c| c.name == "c").unwrap();
                assert!(cars.recovered + cars.lost == RECORDS && cars.recovered > 0);
                let mut model: BTreeMap<u64, u64> = (0..RECORDS).map(|k| (k, 0)).collect();
                (1..=COMMITS).for_each(|i| {
                    change(i, |k, v| {
                        model.insert(k, v);
                    });
                });
                let db = try_open(&target, false).unwrap();
                db.begin_read()
                    .unwrap()
                    .scan("c", Bound::Unbounded, Bound::Unbounded, false, |k, v| {
                        let k = u64::from_be_bytes(k.try_into().unwrap());
                        assert_eq!(v, value(model[&k]), "record {k}");
                        Ok(true)
                    })
                    .unwrap();
            }
            Err(e) => panic!("{e}"),
        }
    }
    assert!(
        ok > refused && refused > 0,
        "{ok} opened, {refused} refused"
    );
    // The end of the WAL is gone, but everything in it had been copied.
    let last = files.txn_of(files.frames() - 1);
    let copied = (0..files.frames())
        .position(|f| files.txn_of(f) == last - (COMMITS - COPIED) + 1)
        .unwrap();
    files.place(&files.wal[..HEADER + (copied - 1) * FRAME]);
    assert_eq!(state(&files.open().unwrap()), COPIED);
}

#[test]
fn old_frames_behind_a_half_written_generation() {
    // Power loss right after a reset: the new header never reached the disk, the
    // first new frames did. The main file holds everything the old frames say.
    let files = Files::crashed("old_frames_behind_a_half_written_generation", false, |db| {
        (1..=COMMITS).for_each(|n| commit(db, n))
    });
    files.place(&files.wal);
    drop(files.open().unwrap()); // copies everything into the main file
    let mut wal = files.wal.clone();
    Rng::new(5)
        .bytes(3 * FRAME)
        .iter()
        .enumerate()
        .for_each(|(i, b)| wal[HEADER + i] = *b);
    fs::write(wal_of(&files.dir.db()), &wal).unwrap();
    let db = files.open().unwrap();
    assert_eq!(state(&db), COMMITS);
    commit(&db, COMMITS + 1);
    drop(db);
    assert_eq!(state(&files.open().unwrap()), COMMITS + 1);
    assert!(files.kept().is_empty());
}

#[test]
fn a_file_without_its_end_does_not_open() {
    let dir = TempDir::new("short");
    drop(create(&dir.db(), false));
    let whole = fs::read(dir.db()).unwrap();
    let pages = whole.len() / PAGE_SIZE;
    for keep in 2..pages {
        fs::write(dir.db(), &whole[..keep * PAGE_SIZE + 100]).unwrap();
        let before = fs::read(dir.db()).unwrap();
        assert!(
            matches!(try_open(&dir.db(), false), Err(DxError::Corrupt(_))),
            "{keep} of {pages} pages"
        );
        assert!(fs::read(dir.db()).unwrap() == before);
    }
    fs::write(dir.db(), &whole).unwrap();
    assert_eq!(state(&try_open(&dir.db(), false).unwrap()), 0);
}

#[test]
fn a_file_may_lack_free_pages_and_pages_in_the_wal() {
    let dir = crash("a_file_may_lack_free_pages_and_pages_in_the_wal", |path| {
        let db = create(path, false);
        let mut w = db.begin_write().unwrap();
        w.put("n", b"large", &vec![1; 100_000], &[]).unwrap();
        w.commit().unwrap();
        // Pages added and freed by one transaction are never written.
        let mut w = db.begin_write().unwrap();
        w.delete("n", b"large").unwrap();
        w.put("n", b"large", &vec![1; 400_000], &[]).unwrap();
        w.delete("n", b"large").unwrap();
        w.commit().unwrap();
        db
    });
    for _ in 0..2 {
        // First with these pages in the WAL, then (after a checkpoint) without it.
        let db = try_open(&dir.db(), false).unwrap();
        assert_eq!(state(&db), 0);
        let in_file = fs::metadata(dir.db()).unwrap().len() / PAGE_SIZE as u64;
        assert!(in_file < u64::from(db.stats().unwrap().page_count));
    }
    assert_eq!(fs::read_dir(&dir.0).unwrap().count(), 2, "nothing was kept");
}
