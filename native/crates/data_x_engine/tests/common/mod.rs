#![allow(dead_code, clippy::unwrap_used, clippy::expect_used)]

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use data_x_engine::{Database, Options};

/// Deterministic xorshift64* generator (no external crates).
pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Self {
        Self(seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) | 1)
    }

    pub fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.0 = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    pub fn below(&mut self, n: u64) -> u64 {
        self.next() % n
    }

    pub fn bytes(&mut self, len: usize) -> Vec<u8> {
        (0..len).map(|_| self.next() as u8).collect()
    }
}

/// A unique scratch directory removed on drop.
pub struct TempDir(pub PathBuf);

static COUNTER: AtomicU64 = AtomicU64::new(0);

impl TempDir {
    pub fn new(tag: &str) -> Self {
        let n = COUNTER.fetch_add(1, Ordering::Relaxed);
        let dir = std::env::temp_dir().join(format!("dx-test-{tag}-{}-{n}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        Self(dir)
    }

    pub fn db(&self) -> PathBuf {
        self.0.join("test.dx")
    }

    pub fn path(&self, name: &str) -> PathBuf {
        self.0.join(name)
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

pub fn open(path: &Path) -> Database {
    Database::open(path, Options::default()).unwrap()
}

pub fn open_with(path: &Path, f: impl FnOnce(&mut Options)) -> Database {
    let mut o = Options::default();
    f(&mut o);
    Database::open(path, o).unwrap()
}

pub fn wal_of(path: &Path) -> PathBuf {
    let mut p = path.as_os_str().to_owned();
    p.push("-wal");
    PathBuf::from(p)
}

pub fn id(n: u64) -> [u8; 8] {
    n.to_be_bytes()
}

const CRASHED: i32 = 77;

/// Runs `work` on a new database in a child process that dies right after it, with
/// the database still open (no checkpoint, no clean close), and returns the
/// directory it leaves behind. The child is this test binary running only `test`,
/// the calling test, which must call `crash` first and once.
pub fn crash(test: &str, work: impl FnOnce(&Path) -> Database) -> TempDir {
    if let Some(path) = std::env::var_os("DX_CRASH_DB") {
        let _open = work(Path::new(&path));
        std::process::exit(CRASHED); // runs no destructors
    }
    let dir = TempDir::new("crash");
    let out = std::process::Command::new(std::env::current_exe().unwrap())
        .args([test, "--exact", "--nocapture"])
        .env("DX_CRASH_DB", dir.db())
        .output()
        .unwrap();
    assert_eq!(
        out.status.code(),
        Some(CRASHED),
        "{test} did not crash as planned: {}",
        String::from_utf8_lossy(&out.stderr)
    );
    dir
}
