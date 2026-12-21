//! Packed write operations, shared by `dx_write` (sync) and `dx_write_async`.
//!
//! A batch is a sequence of operations; every name is `len u16 | utf8`:
//! ```text
//! DX_OP_OPEN_COLLECTION  name | kind u8                       → 0
//! DX_OP_DROP_COLLECTION  name                                 → existed (0/1)
//! DX_OP_CREATE_INDEX     name | index u8 | unique u8          → 0
//! DX_OP_DROP_INDEX       name | index u8                      → existed (0/1)
//! DX_OP_PUT              name | klen u32 | key | vlen u32 | value | n u16 | n × (id u8 | len u16 | key)
//!                                                             → replaced (0/1)
//! DX_OP_PUT_AUTO         name | vlen u32 | value | n u16 | index keys
//!                        (tables: assigns the next id, key = id big-endian) → id
//! DX_OP_DELETE           name | klen u32 | key                → existed (0/1)
//! DX_OP_CLEAR            name                                 → records removed
//! DX_OP_NEXT_IDS         name | n u64                         → first id
//! ```
//! The result holds one little-endian `u64` per operation.

use data_x_engine::WriteTxn;

use crate::{DX_ERR_FORMAT, FfiError, FfiResult, kind_from};

pub const DX_OP_OPEN_COLLECTION: u8 = 1;
pub const DX_OP_DROP_COLLECTION: u8 = 2;
pub const DX_OP_CREATE_INDEX: u8 = 3;
pub const DX_OP_DROP_INDEX: u8 = 4;
pub const DX_OP_PUT: u8 = 5;
pub const DX_OP_PUT_AUTO: u8 = 6;
pub const DX_OP_DELETE: u8 = 7;
pub const DX_OP_CLEAR: u8 = 8;
pub const DX_OP_NEXT_IDS: u8 = 9;

fn malformed(what: &str) -> FfiError {
    FfiError::new(DX_ERR_FORMAT, format!("malformed write batch: {what}"))
}

fn take<'a>(b: &mut &'a [u8], n: usize) -> FfiResult<&'a [u8]> {
    if b.len() < n {
        return Err(malformed("unexpected end"));
    }
    let (head, rest) = b.split_at(n);
    *b = rest;
    Ok(head)
}

fn take_u8(b: &mut &[u8]) -> FfiResult<u8> {
    Ok(take(b, 1)?[0])
}

fn take_u16(b: &mut &[u8]) -> FfiResult<u16> {
    let s = take(b, 2)?;
    Ok(u16::from_le_bytes([s[0], s[1]]))
}

fn take_u32(b: &mut &[u8]) -> FfiResult<u32> {
    let s = take(b, 4)?;
    Ok(u32::from_le_bytes([s[0], s[1], s[2], s[3]]))
}

fn take_u64(b: &mut &[u8]) -> FfiResult<u64> {
    let s = take(b, 8)?;
    let mut a = [0u8; 8];
    a.copy_from_slice(s);
    Ok(u64::from_le_bytes(a))
}

pub(crate) fn take_u32_prefixed<'a>(b: &mut &'a [u8]) -> FfiResult<&'a [u8]> {
    let n = take_u32(b)? as usize;
    take(b, n)
}

fn take_name<'a>(b: &mut &'a [u8]) -> FfiResult<&'a str> {
    let n = take_u16(b)? as usize;
    std::str::from_utf8(take(b, n)?).map_err(|_| malformed("collection name is not UTF-8"))
}

fn take_index_keys<'a>(b: &mut &'a [u8]) -> FfiResult<Vec<(u8, &'a [u8])>> {
    let n = take_u16(b)? as usize;
    let mut keys = Vec::with_capacity(n);
    for _ in 0..n {
        let id = take_u8(b)?;
        let len = take_u16(b)? as usize;
        keys.push((id, take(b, len)?));
    }
    Ok(keys)
}

/// Applies every operation of `ops` to `txn`, writing one u64 per op into `out`.
pub(crate) fn apply(txn: &mut WriteTxn, mut ops: &[u8], out: &mut Vec<u8>) -> FfiResult<()> {
    out.clear();
    while !ops.is_empty() {
        let op = take_u8(&mut ops)?;
        let name = take_name(&mut ops)?;
        let value: u64 = match op {
            DX_OP_OPEN_COLLECTION => {
                txn.create_collection(name, kind_from(take_u8(&mut ops)?)?)?;
                0
            }
            DX_OP_DROP_COLLECTION => u64::from(txn.drop_collection(name)?),
            DX_OP_CREATE_INDEX => {
                let id = take_u8(&mut ops)?;
                let unique = take_u8(&mut ops)? != 0;
                txn.create_index(name, id, unique)?;
                0
            }
            DX_OP_DROP_INDEX => u64::from(txn.drop_index(name, take_u8(&mut ops)?)?),
            DX_OP_PUT => {
                let key = take_u32_prefixed(&mut ops)?;
                let value = take_u32_prefixed(&mut ops)?;
                let keys = take_index_keys(&mut ops)?;
                u64::from(txn.put(name, key, value, &keys)?)
            }
            DX_OP_PUT_AUTO => {
                let value = take_u32_prefixed(&mut ops)?;
                let keys = take_index_keys(&mut ops)?;
                let id = txn.next_ids(name, 1)?;
                txn.put(name, &id.to_be_bytes(), value, &keys)?;
                id
            }
            DX_OP_DELETE => {
                let key = take_u32_prefixed(&mut ops)?;
                u64::from(txn.delete(name, key)?)
            }
            DX_OP_CLEAR => txn.clear(name)?,
            DX_OP_NEXT_IDS => {
                let n = take_u64(&mut ops)?;
                txn.next_ids(name, n)?
            }
            other => return Err(malformed(&format!("unknown op {other}"))),
        };
        out.extend_from_slice(&value.to_le_bytes());
    }
    Ok(())
}
