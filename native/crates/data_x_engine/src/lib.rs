//! data_x storage engine.
//!
//! A single-file, page-based NoSQL store: byte-key B+Trees for collections and
//! secondary indexes, a write-ahead log for atomic, crash-safe commits, a single
//! writer with snapshot readers, and optional page encryption.
//!
//! ```no_run
//! use data_x_engine::{CollectionKind, Database, Options, ReadOps};
//!
//! let db = Database::open("app.dx", Options::default())?;
//! let mut w = db.begin_write()?;
//! w.create_collection("users", CollectionKind::Table)?;
//! w.put("users", &1u64.to_be_bytes(), b"{...}", &[])?;
//! w.commit()?;
//!
//! let r = db.begin_read()?;
//! let mut out = Vec::new();
//! assert!(r.get("users", &1u64.to_be_bytes(), &mut out)?);
//! # Ok::<(), data_x_engine::DxError>(())
//! ```

mod backup;
mod btree;
mod cache;
mod catalog;
mod cipher;
mod compact;
mod crypto;
mod db;
mod error;
mod header;
mod integrity;
mod node;
mod page;
mod pio;
mod repair;
mod txn;
mod util;
mod wal;

pub use backup::{replace, set_aside};
pub use catalog::{CollectionInfo, CollectionKind, IndexInfo, IndexKeys, ReadOps};
pub use compact::Compaction;
pub use crypto::EncryptionKey;
pub use db::{Database, Durability, Options, Stats, WalRecovery};
pub use error::{DxError, Result};
pub use integrity::IntegrityReport;
pub use page::{MAX_KEY_LEN, PAGE_SIZE};
pub use repair::{RepairReport, RepairedCollection, repair};
pub use txn::{ReadTxn, WriteTxn};
