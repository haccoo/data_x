use thiserror::Error;

/// Every failure the engine can report. The FFI layer maps each variant to a
/// stable negative status code through [`DxError::code`].
#[derive(Debug, Error)]
pub enum DxError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("database file is corrupted: {0}")]
    Corrupt(String),
    #[error("file is not a data_x database")]
    NotADatabase,
    #[error("unsupported database format version {0}")]
    UnsupportedVersion(u32),
    #[error("database is already opened by another process or handle")]
    Locked,
    #[error("wrong encryption key")]
    WrongKey,
    #[error("database is encrypted; a key is required")]
    KeyRequired,
    #[error("database is not encrypted, but a key was given")]
    NotEncrypted,
    #[error("key is too large ({0} bytes, max {max})", max = crate::page::MAX_KEY_LEN)]
    KeyTooLarge(usize),
    #[error("key must not be empty")]
    EmptyKey,
    #[error("value is too large ({0} bytes)")]
    ValueTooLarge(usize),
    #[error("collection not found: {0}")]
    CollectionNotFound(String),
    #[error("collection already exists: {0}")]
    CollectionExists(String),
    #[error("collection {0} has a different kind")]
    CollectionKindMismatch(String),
    #[error("index {index} not found in collection {collection}")]
    IndexNotFound { collection: String, index: u8 },
    #[error("unique index {index} of collection {collection} already contains this key")]
    UniqueViolation { collection: String, index: u8 },
    #[error("invalid argument: {0}")]
    InvalidArgument(String),
    #[error("encryption error")]
    Crypto,
    #[error("database is closed")]
    Closed,
    /// The file itself is intact as of its last successful fsync.
    #[error("an earlier fsync failed, so nothing more is written; close and reopen the database")]
    SyncFailed,
}

impl DxError {
    /// Stable status code for the C ABI. `0` is reserved for success.
    pub fn code(&self) -> i32 {
        match self {
            DxError::Io(_) => -1,
            DxError::Corrupt(_) => -2,
            DxError::NotADatabase => -3,
            DxError::UnsupportedVersion(_) => -4,
            DxError::Locked => -5,
            DxError::WrongKey => -6,
            DxError::KeyRequired => -7,
            DxError::NotEncrypted => -8,
            DxError::KeyTooLarge(_) => -9,
            DxError::EmptyKey => -10,
            DxError::ValueTooLarge(_) => -11,
            DxError::CollectionNotFound(_) => -12,
            DxError::CollectionExists(_) => -13,
            DxError::CollectionKindMismatch(_) => -14,
            DxError::IndexNotFound { .. } => -15,
            DxError::UniqueViolation { .. } => -16,
            DxError::InvalidArgument(_) => -17,
            DxError::Crypto => -18,
            DxError::Closed => -19,
            DxError::SyncFailed => -20,
        }
    }

    pub(crate) fn corrupt(msg: impl Into<String>) -> Self {
        DxError::Corrupt(msg.into())
    }
}

pub type Result<T> = std::result::Result<T, DxError>;
