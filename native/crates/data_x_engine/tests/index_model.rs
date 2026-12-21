#![allow(clippy::unwrap_used, clippy::expect_used)]

//! Randomized model test for index maintenance: after every step the engine's
//! records and index entries must match a plain in-memory model exactly. Covers
//! explicit, reserved and string ids, identical re-puts, unique violations,
//! deletes, clears, rollbacks and indexes dropped and recreated under the same
//! id (records then still carry keys of the old index), which is how the Dart
//! layer rebuilds a changed index.

mod common;

use std::collections::btree_map::Entry;
use std::collections::{BTreeMap, BTreeSet};
use std::ops::Bound;

use common::*;
use data_x_engine::{CollectionKind, DxError, ReadOps, WriteTxn};

const COLL: &str = "t";
const UNIQUE: u8 = 1;
const AGE: u8 = 2;
const TAGS: u8 = 3;

#[derive(Clone, Debug, PartialEq)]
struct Rec {
    payload: Vec<u8>,
    keys: Vec<(u8, Vec<u8>)>,
}

type Model = BTreeMap<Vec<u8>, Rec>;

/// Index ids that currently exist, with their uniqueness.
type Indexes = BTreeMap<u8, bool>;

fn int_key(k: u8, n: u64) -> Vec<u8> {
    let mut v = vec![k];
    v.extend_from_slice(&n.to_be_bytes());
    v
}

fn random_keys(rng: &mut Rng, indexes: &Indexes) -> Vec<(u8, Vec<u8>)> {
    let mut keys = Vec::new();
    for &id in indexes.keys() {
        match id {
            // Small pool so collisions (violations and replacements) are common.
            UNIQUE if rng.below(5) != 0 => keys.push((UNIQUE, int_key(0x05, rng.below(40)))),
            AGE => keys.push((AGE, int_key(0x03, rng.below(6)))),
            TAGS => {
                for _ in 0..rng.below(3) {
                    keys.push((TAGS, int_key(0x07, rng.below(4))));
                }
            }
            _ => {}
        }
    }
    keys
}

fn random_pk(rng: &mut Rng, model: &Model) -> Vec<u8> {
    match rng.below(10) {
        // An existing record (update / identical re-put).
        0..=3 if !model.is_empty() => {
            let i = rng.below(model.len() as u64) as usize;
            model.keys().nth(i).unwrap().clone()
        }
        // Text ids, some exactly 8 bytes long like int ids.
        4 => {
            let len = if rng.below(2) == 0 {
                8
            } else {
                1 + rng.below(12) as usize
            };
            (0..len).map(|_| b'a' + rng.below(3) as u8).collect()
        }
        // Int ids, including far-away ones that advance the sequence.
        5 => id(1_000 + rng.below(3) * 1_000_000).to_vec(),
        _ => id(1 + rng.below(120)).to_vec(),
    }
}

fn unique_owner<'a>(model: &'a Model, key: &[u8]) -> Option<&'a Vec<u8>> {
    model.iter().find_map(|(pk, r)| {
        r.keys
            .iter()
            .any(|(id, k)| *id == UNIQUE && k == key)
            .then_some(pk)
    })
}

/// Applies a put to the model the way the engine must (Err = unique violation).
fn model_put(model: &mut Model, indexes: &Indexes, pk: &[u8], rec: Rec) -> Result<(), ()> {
    if indexes.contains_key(&UNIQUE) {
        for (id, k) in &rec.keys {
            if *id == UNIQUE
                && let Some(owner) = unique_owner(model, k)
                && owner.as_slice() != pk
            {
                return Err(());
            }
        }
    }
    model.insert(pk.to_vec(), rec);
    Ok(())
}

fn verify(w: &WriteTxn, model: &Model, indexes: &Indexes, step: usize) {
    let mut records = Vec::new();
    w.scan(COLL, Bound::Unbounded, Bound::Unbounded, false, |k, p| {
        records.push((k.to_vec(), p.to_vec()));
        Ok(true)
    })
    .unwrap();
    let want: Vec<(Vec<u8>, Vec<u8>)> = model
        .iter()
        .map(|(k, r)| (k.clone(), r.payload.clone()))
        .collect();
    assert_eq!(records, want, "records differ at step {step}");
    assert_eq!(
        w.count(COLL).unwrap(),
        model.len() as u64,
        "count at step {step}"
    );

    for &index in indexes.keys() {
        let mut got = BTreeSet::new();
        w.index_scan(
            COLL,
            index,
            Bound::Unbounded,
            Bound::Unbounded,
            false,
            |ik, pk| {
                got.insert((ik.to_vec(), pk.to_vec()));
                Ok(true)
            },
        )
        .unwrap();
        let expected: BTreeSet<(Vec<u8>, Vec<u8>)> = model
            .iter()
            .flat_map(|(pk, r)| {
                r.keys
                    .iter()
                    .filter(move |(id, _)| *id == index)
                    .map(move |(_, k)| (k.clone(), pk.clone()))
            })
            .collect();
        assert_eq!(got, expected, "index {index} differs at step {step}");
    }
}

fn run(seed: u64, steps: usize) {
    let dir = TempDir::new("index_model");
    let db = open(&dir.db());
    let mut rng = Rng::new(seed);
    let mut indexes: Indexes = [(UNIQUE, true), (AGE, false), (TAGS, false)].into();
    {
        let mut w = db.begin_write().unwrap();
        w.create_collection(COLL, CollectionKind::Table).unwrap();
        for (&i, &u) in &indexes {
            w.create_index(COLL, i, u).unwrap();
        }
        w.commit().unwrap();
    }
    let mut committed = Model::new();
    let mut committed_indexes = indexes.clone();
    let mut model = committed.clone();
    let mut w = db.begin_write().unwrap();

    for step in 0..steps {
        match rng.below(100) {
            // Put (insert, update, or a unique violation that changes nothing).
            0..=54 => {
                let pk = random_pk(&mut rng, &model);
                let rec = Rec {
                    payload: {
                        let len = rng.below(40) as usize;
                        rng.bytes(len)
                    },
                    keys: random_keys(&mut rng, &indexes),
                };
                let refs: Vec<(u8, &[u8])> =
                    rec.keys.iter().map(|(i, k)| (*i, k.as_slice())).collect();
                let got = w.put(COLL, &pk, &rec.payload, &refs);
                match model_put(&mut model, &indexes, &pk, rec.clone()) {
                    Ok(()) => {
                        got.unwrap();
                    }
                    Err(()) => assert!(
                        matches!(got, Err(DxError::UniqueViolation { .. })),
                        "expected a unique violation at step {step}, got {got:?}"
                    ),
                }
            }
            // Identical re-put of an existing record.
            55..=64 if !model.is_empty() => {
                let i = rng.below(model.len() as u64) as usize;
                let (pk, rec) = model
                    .iter()
                    .nth(i)
                    .map(|(k, r)| (k.clone(), r.clone()))
                    .unwrap();
                let refs: Vec<(u8, &[u8])> =
                    rec.keys.iter().map(|(i, k)| (*i, k.as_slice())).collect();
                w.put(COLL, &pk, &rec.payload, &refs).unwrap();
            }
            // Put under an id reserved from the sequence.
            65..=72 => {
                let first = w.next_ids(COLL, 1 + rng.below(3)).unwrap();
                let pk = id(first).to_vec();
                let rec = Rec {
                    payload: rng.bytes(8),
                    keys: random_keys(&mut rng, &indexes),
                };
                let refs: Vec<(u8, &[u8])> =
                    rec.keys.iter().map(|(i, k)| (*i, k.as_slice())).collect();
                let got = w.put(COLL, &pk, &rec.payload, &refs);
                match model_put(&mut model, &indexes, &pk, rec.clone()) {
                    Ok(()) => {
                        got.unwrap();
                    }
                    Err(()) => assert!(matches!(got, Err(DxError::UniqueViolation { .. }))),
                }
            }
            73..=84 => {
                let pk = random_pk(&mut rng, &model);
                let existed = w.delete(COLL, &pk).unwrap();
                assert_eq!(
                    existed,
                    model.remove(&pk).is_some(),
                    "delete at step {step}"
                );
            }
            85 => {
                w.clear(COLL).unwrap();
                model.clear();
            }
            // Drop an index and recreate it under the same id, then rebuild it by
            // re-putting every record (as the Dart layer does). Half the time the
            // rebuilt keys equal the ones the records already carry.
            86..=88 => {
                let index = [UNIQUE, AGE, TAGS][rng.below(3) as usize];
                let unique = index == UNIQUE;
                w.drop_index(COLL, index).unwrap();
                indexes.remove(&index);
                if rng.below(4) != 0 {
                    w.create_index(COLL, index, unique).unwrap();
                    indexes.insert(index, unique);
                    let same = rng.below(2) == 0;
                    // The new index starts empty: take the keys out of the model
                    // and add them back record by record, as the rebuild does.
                    let mut old: BTreeMap<Vec<u8>, Vec<(u8, Vec<u8>)>> = BTreeMap::new();
                    for (pk, rec) in model.iter_mut() {
                        old.insert(
                            pk.clone(),
                            rec.keys
                                .iter()
                                .filter(|(i, _)| *i == index)
                                .cloned()
                                .collect(),
                        );
                        rec.keys.retain(|(i, _)| *i != index);
                    }
                    let pks: Vec<Vec<u8>> = model.keys().cloned().collect();
                    for pk in pks {
                        let mut rec = model[&pk].clone();
                        if same {
                            rec.keys.extend(old[&pk].iter().cloned());
                        } else {
                            for (i, k) in random_keys(&mut rng, &indexes) {
                                if i == index {
                                    rec.keys.push((i, k));
                                }
                            }
                        }
                        let refs: Vec<(u8, &[u8])> =
                            rec.keys.iter().map(|(i, k)| (*i, k.as_slice())).collect();
                        let got = w.put(COLL, &pk, &rec.payload, &refs);
                        match model_put(&mut model, &indexes, &pk, rec) {
                            Ok(()) => {
                                got.unwrap();
                            }
                            Err(()) => assert!(matches!(got, Err(DxError::UniqueViolation { .. }))),
                        }
                    }
                } else {
                    // Records keep keys for the dropped index: they must be ignored.
                    for rec in model.values_mut() {
                        rec.keys.retain(|(i, _)| *i != index);
                    }
                }
            }
            // A dropped index comes back (empty) and is rebuilt.
            89..=90 => {
                for (index, unique) in [(UNIQUE, true), (AGE, false), (TAGS, false)] {
                    if let Entry::Vacant(slot) = indexes.entry(index) {
                        slot.insert(unique);
                        w.create_index(COLL, index, unique).unwrap();
                        let pks: Vec<Vec<u8>> = model.keys().cloned().collect();
                        for pk in pks {
                            let mut rec = model[&pk].clone();
                            for (i, k) in random_keys(&mut rng, &indexes) {
                                if i == index {
                                    rec.keys.push((i, k));
                                }
                            }
                            let refs: Vec<(u8, &[u8])> =
                                rec.keys.iter().map(|(i, k)| (*i, k.as_slice())).collect();
                            let got = w.put(COLL, &pk, &rec.payload, &refs);
                            match model_put(&mut model, &indexes, &pk, rec) {
                                Ok(()) => {
                                    got.unwrap();
                                }
                                Err(()) => {
                                    assert!(matches!(got, Err(DxError::UniqueViolation { .. })))
                                }
                            }
                        }
                    }
                }
            }
            91..=96 => {
                w.commit().unwrap();
                committed = model.clone();
                committed_indexes = indexes.clone();
                w = db.begin_write().unwrap();
            }
            _ => {
                w.rollback();
                model = committed.clone();
                indexes = committed_indexes.clone();
                w = db.begin_write().unwrap();
            }
        }
        verify(&w, &model, &indexes, step);
    }
    w.commit().unwrap();
    let r = db.begin_read().unwrap();
    r.check_integrity().unwrap();
}

#[test]
fn indexes_always_match_their_records() {
    for seed in 1..=12 {
        run(seed, 1_500);
    }
}
