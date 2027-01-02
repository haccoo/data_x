#![allow(clippy::unwrap_used, clippy::expect_used)]

//! Background checkpoints: readers and writers never wait for them, snapshots
//! stay intact while pages are copied into the main file, and the WAL is reset
//! once nobody needs it.

mod common;

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{Duration, Instant};

use common::*;
use std::ops::Bound;

use data_x_engine::{CollectionKind, Database, ReadOps};

const KEYS: u64 = 24;

fn create(db: &Database) {
    let mut w = db.begin_write().unwrap();
    w.create_collection("c", CollectionKind::Table).unwrap();
    for k in 0..KEYS {
        w.put("c", &id(k), &value(0), &[]).unwrap();
    }
    w.commit().unwrap();
}

/// 2000 bytes: the keys span several pages, so one commit dirties several.
fn value(round: u64) -> Vec<u8> {
    let mut v = vec![(round % 251) as u8; 2000];
    v[..8].copy_from_slice(&round.to_le_bytes());
    v
}

/// Rewrites every key with `round`: a snapshot sees one round for all of them.
fn write_round(db: &Database, round: u64) {
    let mut w = db.begin_write().unwrap();
    for k in 0..KEYS {
        w.put("c", &id(k), &value(round), &[]).unwrap();
    }
    w.commit().unwrap();
}

/// The round every key of the snapshot holds (asserts they agree).
fn round_of(r: &impl ReadOps) -> u64 {
    let mut rounds = Vec::new();
    r.scan("c", Bound::Unbounded, Bound::Unbounded, false, |_, v| {
        assert_eq!(v.len(), 2000);
        let round = u64::from_le_bytes(v[..8].try_into().unwrap());
        assert!(
            v[8..].iter().all(|&b| b == (round % 251) as u8),
            "torn value"
        );
        rounds.push(round);
        Ok(true)
    })
    .unwrap();
    assert_eq!(rounds.len() as u64, KEYS);
    assert!(
        rounds.iter().all(|&x| x == rounds[0]),
        "a snapshot mixes rounds: {rounds:?}"
    );
    rounds[0]
}

fn wait_until(what: &str, mut f: impl FnMut() -> bool) {
    let start = Instant::now();
    while !f() {
        assert!(
            start.elapsed() < Duration::from_secs(10),
            "timed out waiting for {what}"
        );
        std::thread::sleep(Duration::from_millis(2));
    }
}

#[test]
fn snapshots_stay_intact_while_checkpoints_run() {
    let dir = TempDir::new("bg-ckpt");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = 8);
    create(&db);
    let mut pinned = Some(db.begin_read().unwrap()); // the oldest snapshot, for 300 rounds
    let done = Arc::new(AtomicBool::new(false));

    let readers: Vec<_> = (0..4)
        .map(|_| {
            let (db, done) = (db.clone(), Arc::clone(&done));
            std::thread::spawn(move || {
                let mut last = 0;
                let mut reads = 0u64;
                while !done.load(Ordering::Acquire) || reads < 50 {
                    let r = db.begin_read().unwrap();
                    let round = round_of(&r);
                    assert!(round >= last, "snapshots go back in time: {round} < {last}");
                    last = round;
                    // Hold some snapshots across a few commits.
                    if reads.is_multiple_of(7) {
                        std::thread::sleep(Duration::from_micros(300));
                        assert_eq!(round_of(&r), round);
                    }
                    reads += 1;
                }
            })
        })
        .collect();

    for round in 1..=600 {
        write_round(&db, round);
        if round == 300 {
            let p = pinned.take().unwrap();
            assert_eq!(round_of(&p), 0, "the pinned snapshot is untouched");
            drop(p); // from now on the WAL can be reset
        }
    }
    done.store(true, Ordering::Release);
    for r in readers {
        r.join().unwrap();
    }

    assert_eq!(round_of(&db.begin_read().unwrap()), 600);
    db.begin_read().unwrap().check_integrity().unwrap();
    wait_until("the WAL reset", || db.stats().unwrap().wal_frames < 8 * 8);
    drop(db);
    let reopened = open(&dir.db());
    assert_eq!(round_of(&reopened.begin_read().unwrap()), 600);
    reopened.begin_read().unwrap().check_integrity().unwrap();
}

#[test]
fn a_long_reader_keeps_the_wal_but_never_blocks_writes() {
    let dir = TempDir::new("bg-long-reader");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = 16);
    create(&db);
    let reader = db.begin_read().unwrap();
    let start = Instant::now();
    for round in 1..=200 {
        write_round(&db, round);
    }
    assert!(start.elapsed() < Duration::from_secs(10));
    assert_eq!(round_of(&reader), 0);
    assert!(
        db.stats().unwrap().wal_frames > 16 * 4,
        "the WAL is kept while a reader needs it"
    );
    assert!(!db.checkpoint(false).unwrap(), "no reset with a reader");
    drop(reader);
    wait_until("the WAL reset", || db.stats().unwrap().wal_frames < 16 * 8);
    assert_eq!(round_of(&db.begin_read().unwrap()), 200);
}

#[test]
fn explicit_checkpoint_after_background_copies() {
    let dir = TempDir::new("bg-explicit");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = 8);
    create(&db);
    for round in 1..=50 {
        write_round(&db, round);
    }
    assert!(db.checkpoint(true).unwrap());
    assert_eq!(db.stats().unwrap().wal_frames, 0);
    write_round(&db, 51);
    drop(db);
    let reopened = open(&dir.db());
    assert_eq!(round_of(&reopened.begin_read().unwrap()), 51);
    reopened.begin_read().unwrap().check_integrity().unwrap();
}

fn wal_len(db: &Database) -> u64 {
    std::fs::metadata(wal_of(db.path())).unwrap().len()
}
const WAL_HEADER: u64 = 48;

#[test]
fn an_explicit_checkpoint_shrinks_the_wal_file() {
    let dir = TempDir::new("ckpt-shrink");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = u64::MAX);
    create(&db);
    for (round, wait) in [(1, true), (2, false)] {
        write_round(&db, round);
        assert!(wal_len(&db) > WAL_HEADER);
        let reader = db.begin_read().unwrap();
        if !wait {
            assert!(!db.checkpoint(false).unwrap());
            assert!(wal_len(&db) > WAL_HEADER, "the reader needs the WAL");
        }
        drop(reader);
        // The reader's exit woke the thread for the skipped one: without `wait` this
        // may find it at work, which then does the same.
        assert!(db.checkpoint(wait).unwrap() || !wait);
        wait_until("the WAL is cut", || wal_len(&db) == WAL_HEADER);
        db.release_memory().unwrap();
        assert_eq!(round_of(&db.begin_read().unwrap()), round);
    }
    // Also when an automatic checkpoint has emptied the WAL before.
    assert!(db.checkpoint(true).unwrap());
    write_round(&db, 3);
    drop(db);
    assert_eq!(round_of(&open(&dir.db()).begin_read().unwrap()), 3);
}

#[test]
fn an_empty_wal_that_kept_its_size_is_cut_too() {
    let dir = TempDir::new("ckpt-empty");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = 16);
    create(&db);
    for round in 1..=40 {
        write_round(&db, round);
    }
    wait_until("a small WAL", || {
        if db.stats().unwrap().wal_frames > 0 {
            write_round(&db, 41);
        }
        db.stats().unwrap().wal_frames == 0
    });
    // The thread may still be at work, and then does this as well.
    db.checkpoint(false).unwrap();
    wait_until("the WAL is cut", || wal_len(&db) == WAL_HEADER);
}

#[test]
fn a_stream_of_commits_cannot_grow_the_wal_without_bound() {
    const RESETS: u64 = 8;
    let dir = TempDir::new("ckpt-stream");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = 32);
    create(&db);
    // How long the WAL gets while a checkpoint copies depends on the disk. What
    // must hold on every disk: it is reset again and again although the writers
    // never pause, in a time that follows from what one checkpoint costs here.
    let one = (1..=3)
        .map(|round| {
            write_round(&db, round);
            let start = Instant::now();
            assert!(db.checkpoint(true).unwrap());
            start.elapsed()
        })
        .max()
        .unwrap();
    let limit = Duration::from_secs(4) + one * 100;
    let resets = Arc::new(AtomicU64::new(0));
    let start = Instant::now();
    let writers: Vec<_> = (0..4u64)
        .map(|t| {
            let (db, resets) = (db.clone(), Arc::clone(&resets));
            std::thread::spawn(move || {
                let (mut last, mut i) = (0, 0u64);
                while resets.load(Ordering::Relaxed) < RESETS {
                    let mut w = db.begin_write().unwrap();
                    // Long enough that the slot is hardly ever free by chance.
                    for _ in 0..50 {
                        w.put("c", &id(t), &i.to_le_bytes(), &[]).unwrap();
                        i += 1;
                    }
                    w.commit().unwrap();
                    let frames = db.stats().unwrap().wal_frames;
                    if t == 0 && frames < last {
                        resets.fetch_add(1, Ordering::Relaxed);
                    }
                    last = frames;
                    assert!(
                        frames < 50_000 && start.elapsed() < limit,
                        "{frames} frames after {:?} of {limit:?}, {} resets",
                        start.elapsed(),
                        resets.load(Ordering::Relaxed)
                    );
                }
            })
        })
        .collect();
    for w in writers {
        w.join().unwrap();
    }
    db.begin_read().unwrap().check_integrity().unwrap();
}

#[test]
fn the_checkpoint_thread_gives_up_on_a_long_transaction() {
    let dir = TempDir::new("ckpt-long-write");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = 4);
    create(&db);
    write_round(&db, 1);
    let w = db.begin_write().unwrap(); // the WAL is over twice its limit by now
    std::thread::sleep(Duration::from_millis(20));
    let start = Instant::now();
    drop(db); // joins the thread, which may be waiting for `w`
    assert!(start.elapsed() < Duration::from_secs(5));
    drop(w);
    assert_eq!(round_of(&open(&dir.db()).begin_read().unwrap()), 1);
}

#[test]
fn try_begin_write_never_blocks() {
    let dir = TempDir::new("try-write");
    let db = open(&dir.db());
    create(&db);
    let held = db.begin_write().unwrap();
    let other = db.clone();
    let r = std::thread::spawn(move || other.try_begin_write().unwrap().is_none())
        .join()
        .unwrap();
    assert!(r, "the slot is taken");
    drop(held);
    let mut w = db.try_begin_write().unwrap().expect("the slot is free");
    let base = w.txn_id();
    w.put("c", &id(1), b"x", &[]).unwrap();
    assert_eq!(w.commit().unwrap(), base + 1);
    let w = db.begin_write().unwrap();
    assert_eq!(w.commit().unwrap(), base + 1, "nothing changed: same id");
    assert_eq!(db.begin_read().unwrap().txn_id(), base + 1);
}

#[test]
fn copies_stop_at_the_oldest_snapshot() {
    let dir = TempDir::new("bg-oldest");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = u64::MAX);
    create(&db);
    assert!(db.checkpoint(true).unwrap()); // everything in the main file, WAL empty
    db.release_memory().unwrap();
    // Reads every page from the main file: no WAL frame precedes its snapshot.
    let reader = db.begin_read().unwrap();
    write_round(&db, 1);
    assert!(!db.checkpoint(false).unwrap(), "the reader needs the WAL");
    db.release_memory().unwrap(); // no cached page may hide a main-file change
    assert_eq!(
        round_of(&reader),
        0,
        "round 1 must not reach the main file yet"
    );
    drop(reader);
    db.checkpoint(false).unwrap(); // false when the thread is at it already
    wait_until("the WAL reset", || db.stats().unwrap().wal_frames == 0);
    db.release_memory().unwrap();
    assert_eq!(round_of(&db.begin_read().unwrap()), 1);
}

#[test]
fn the_last_reader_to_leave_lets_the_wal_reset() {
    let dir = TempDir::new("bg-retry");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = 16);
    create(&db);
    let reader = db.begin_read().unwrap();
    for round in 1..=100 {
        write_round(&db, round);
    }
    std::thread::sleep(Duration::from_millis(50)); // background runs, cannot reset
    assert!(db.stats().unwrap().wal_frames > 16);
    drop(reader); // no further commit: the reader's exit must trigger the reset
    wait_until("the WAL reset", || db.stats().unwrap().wal_frames == 0);
}

#[test]
fn a_checkpoint_that_cannot_run_now_runs_later() {
    let dir = TempDir::new("ckpt-later");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = u64::MAX);
    create(&db);
    for round in 1..=3 {
        write_round(&db, round);
        // In the way: a writer, a reader, both.
        let w = (round != 2).then(|| db.begin_write().unwrap());
        let r = (round != 1).then(|| db.begin_read().unwrap());
        let start = Instant::now();
        assert!(!db.checkpoint(false).unwrap());
        assert!(start.elapsed() < Duration::from_secs(2), "it must not wait");
        std::thread::sleep(Duration::from_millis(30));
        assert!(wal_len(&db) > WAL_HEADER);
        if let Some(mut w) = w {
            w.put("c", &id(0), &value(round), &[]).unwrap();
            w.commit().unwrap();
        }
        if r.is_some() {
            std::thread::sleep(Duration::from_millis(30));
            assert!(wal_len(&db) > WAL_HEADER, "the reader needs it");
        }
        drop(r);
        wait_until("the WAL is cut", || wal_len(&db) == WAL_HEADER);
    }
    // Only once: an automatic checkpoint keeps the size again.
    write_round(&db, 4);
    assert!(wal_len(&db) > WAL_HEADER);
    assert_eq!(round_of(&db.begin_read().unwrap()), 4);
}

#[test]
fn the_wal_is_synced_before_it_is_copied() {
    let dir = TempDir::new("ckpt-sync");
    let db = open_with(&dir.db(), |o| o.checkpoint_frames = u64::MAX);
    create(&db);
    write_round(&db, 1);
    let reader = db.begin_read().unwrap();
    let before = db.wal_syncs();
    assert!(!db.checkpoint(false).unwrap()); // copies, but cannot reset
    assert_eq!(db.wal_syncs(), before + 1);
    assert!(!db.checkpoint(false).unwrap());
    assert_eq!(db.wal_syncs(), before + 1, "nothing new to copy");
    drop(reader);
}
