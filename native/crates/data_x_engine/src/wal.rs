//! Write-ahead log.
//!
//! File layout:
//! ```text
//! header (48 B): magic[8] | version u32 | page_size u32 | checkpoint_seq u32 | salt1 u32 | salt2 u32 | pad u32
//!                 | db_id u64 | reserved u32 | crc u32
//! ```
//! `db_id` binds the WAL to its database file: a WAL left behind by another database
//! (e.g. the file was deleted and recreated) is discarded instead of replayed.
//! `magic`, `version`, `db_id` and `crc` keep their place in every version, so that
//! a WAL of another version is refused instead of taken for a torn one.
//! ```text
//! frame  (32 B + PAGE_SIZE): page_id u32 | commit u32 | salt1 u32 | salt2 u32 | txn_id u64 | crc u32 | !page_id u32 | page
//! ```
//! `commit != 0` marks the last frame of a transaction and holds the database page
//! count after it. `crc` chains every frame to the previous one
//! (`crc32(prev_crc || frame_header[0..24] || page)`, the first frame chains to the
//! header crc), so recovery stops at the first torn or stale frame. The salts change
//! on every checkpoint, which invalidates leftover frames when the file is reused.
//!
//! Commits behind such a frame (see [`Beyond`]) mean damage, or a power loss before
//! the WAL was synced. `!page_id` (0 before 0.6.0, ignored by older versions) then
//! tells whether the header of a damaged frame can be believed: it lies on the
//! other side of the salts, so one damaged stretch cannot change both unnoticed.
//!
//! Frames are numbered globally (never reset); `base` is the global number of the
//! frame before the first frame in the file. Frame number 0 means "main file".

use std::fs::File;
use std::ops::Range;

use crate::error::{DxError, Result};
use crate::page::{PAGE_SIZE, PageId, get_u32, get_u64, put_u32, put_u64};
use crate::pio;
use crate::util::IdMap;

pub const WAL_MAGIC: &[u8; 8] = b"DATAXWAL";
const WAL_VERSION: u32 = 1;
pub const WAL_HEADER: usize = 48;
pub const FRAME_HEADER: usize = 32;
pub const FRAME_SIZE: usize = FRAME_HEADER + PAGE_SIZE;

/// Page id → global frame numbers holding committed versions, ascending.
#[derive(Default, Clone)]
pub struct WalIndex {
    frames: IdMap<PageId, Vec<u64>>,
}

impl WalIndex {
    /// Latest frame of `id` visible to a snapshot that ends at `max_frame`.
    pub fn lookup(&self, id: PageId, max_frame: u64) -> Option<u64> {
        let versions = self.frames.get(&id)?;
        match versions.binary_search(&max_frame) {
            Ok(i) => Some(versions[i]),
            Err(0) => None,
            Err(i) => Some(versions[i - 1]),
        }
    }

    pub fn insert(&mut self, id: PageId, frame: u64) {
        self.frames.entry(id).or_default().push(frame);
    }

    /// For every page, its latest frame at or before `limit`, when that frame
    /// is newer than `after` (the frames a checkpoint still has to copy).
    pub fn backfill_set(&self, after: u64, limit: u64) -> Vec<(PageId, u64)> {
        self.frames
            .keys()
            .filter_map(|&id| self.lookup(id, limit).map(|f| (id, f)))
            .filter(|&(_, f)| f > after)
            .collect()
    }

    /// Latest version of every page (used by checkpoints).
    pub fn latest(&self) -> impl Iterator<Item = (PageId, u64)> + '_ {
        self.frames
            .iter()
            .filter_map(|(&id, v)| v.last().map(|&f| (id, f)))
    }

    pub fn clear(&mut self) {
        self.frames.clear();
    }
}

/// Mutable WAL write position, owned by the single writer.
pub struct WalWriter {
    salt1: u32,
    salt2: u32,
    checkpoint_seq: u32,
    /// Crc of the last committed frame (or of the header).
    last_crc: u32,
    /// Committed frames in the current file generation.
    frames: u64,
    /// Global number of the frame preceding the first frame of this generation.
    base: u64,
    db_id: u64,
}

/// What recovery found in an existing WAL.
pub struct Recovered {
    pub writer: WalWriter,
    pub index: WalIndex,
    /// Global number of the last committed frame (== `writer.base` when empty).
    pub max_frame: u64,
    /// Highest committed transaction id found, if any.
    pub last_txn: Option<u64>,
    /// Commits behind a frame that is not intact.
    pub beyond: Option<Beyond>,
}

/// Commits that the chain of checksums does not reach, because a frame before them
/// is not intact. Every frame holds a whole page, so the newest state is complete
/// all the same when each damaged frame was followed by a newer one of its page.
pub struct Beyond {
    /// Transaction of the first intact frame behind the damage.
    pub first_txn: u64,
    /// Transaction of the last intact commit frame, and its number.
    pub last_txn: u64,
    pub max_frame: u64,
    /// Every intact frame up to `max_frame`.
    pub index: WalIndex,
    /// The pages whose newest version was in a damaged frame; `None` when a frame
    /// does not even tell its page.
    pub missing: Option<Vec<PageId>>,
}

/// The header fields of a frame that place it among the others.
#[derive(Clone, Copy)]
struct FrameHead {
    page: PageId,
    commit: bool,
    txn: u64,
}

impl FrameHead {
    fn of(fh: &[u8]) -> Self {
        Self {
            page: get_u32(fh, 0),
            commit: get_u32(fh, 4) != 0,
            txn: get_u64(fh, 16),
        }
    }
}

fn header_crc(h: &[u8]) -> u32 {
    crc32fast::hash(&h[..44])
}

fn frame_crc(prev: u32, frame_header: &[u8], page: &[u8]) -> u32 {
    let mut h = crc32fast::Hasher::new();
    h.update(&prev.to_le_bytes());
    h.update(&frame_header[..24]);
    h.update(page);
    h.finalize()
}

impl WalWriter {
    pub fn base(&self) -> u64 {
        self.base
    }

    /// Byte offset of the page payload of global frame `frame`.
    pub fn payload_offset(base: u64, frame: u64) -> u64 {
        WAL_HEADER as u64 + (frame - base - 1) * FRAME_SIZE as u64 + FRAME_HEADER as u64
    }

    fn header_bytes(&self) -> [u8; WAL_HEADER] {
        let mut h = [0u8; WAL_HEADER];
        h[0..8].copy_from_slice(WAL_MAGIC);
        put_u32(&mut h, 8, WAL_VERSION);
        put_u32(&mut h, 12, PAGE_SIZE as u32);
        put_u32(&mut h, 16, self.checkpoint_seq);
        put_u32(&mut h, 20, self.salt1);
        put_u32(&mut h, 24, self.salt2);
        put_u64(&mut h, 32, self.db_id);
        let crc = header_crc(&h);
        put_u32(&mut h, 44, crc);
        h
    }

    fn write_header(&self, file: &File) -> Result<()> {
        pio::write_all_at(file, &self.header_bytes(), 0)?;
        Ok(())
    }

    /// Opens (recovering committed frames) or initializes the WAL file.
    pub fn recover(file: &File, db_id: u64) -> Result<Recovered> {
        if let Some(recovered) = Self::read(file, db_id)? {
            return Ok(recovered);
        }
        // Missing or torn header: a header is only rewritten after the main file
        // has been synced, so there is nothing to recover. Start a new generation.
        let writer = WalWriter::fresh(0, 0, db_id);
        writer.write_header(file)?;
        file.sync_data()?;
        Ok(Recovered {
            writer,
            index: WalIndex::default(),
            max_frame: 0,
            last_txn: None,
            beyond: None,
        })
    }

    /// The header, when it is intact. A read that fails is reported, not taken for
    /// a torn WAL: starting a new one would drop commits.
    fn read_header(file: &File) -> Result<Option<[u8; WAL_HEADER]>> {
        if file.metadata()?.len() < WAL_HEADER as u64 {
            return Ok(None);
        }
        let mut h = [0u8; WAL_HEADER];
        pio::read_exact_at(file, &mut h, 0)?;
        Ok((&h[0..8] == WAL_MAGIC && get_u32(&h, 44) == header_crc(&h)).then_some(h))
    }

    /// Id of the database this WAL belongs to, when its header is intact.
    pub fn stored_db_id(file: &File) -> Result<Option<u64>> {
        Ok(Self::read_header(file)?.map(|h| get_u64(&h, 32)))
    }

    /// The committed frames of the WAL of database `db_id`, without changing the
    /// file; `None` when it is missing, torn or another database's.
    pub fn read(file: &File, db_id: u64) -> Result<Option<Recovered>> {
        let Some(h) = Self::read_header(file)?.filter(|h| get_u64(h, 32) == db_id) else {
            return Ok(None);
        };
        let version = get_u32(&h, 8);
        if version != WAL_VERSION {
            // This database's own WAL: it may hold commits this version cannot read.
            return Err(DxError::UnsupportedVersion(version));
        }
        if get_u32(&h, 12) as usize != PAGE_SIZE {
            return Ok(None);
        }
        let len = file.metadata()?.len();

        let mut writer = WalWriter {
            salt1: get_u32(&h, 20),
            salt2: get_u32(&h, 24),
            checkpoint_seq: get_u32(&h, 16),
            last_crc: get_u32(&h, 44),
            frames: 0,
            base: 0,
            db_id,
        };

        let mut index = WalIndex::default();
        let mut pending: Vec<(PageId, u64)> = Vec::new();
        let mut last_txn = None;
        let mut crc = writer.last_crc;
        let mut frame_buf = vec![0u8; FRAME_SIZE];
        let total_frames = (len - WAL_HEADER as u64) / FRAME_SIZE as u64;
        let mut intact = 0;
        let mut last: Option<FrameHead> = None;

        for i in 0..total_frames {
            let off = WAL_HEADER as u64 + i * FRAME_SIZE as u64;
            pio::read_exact_at(file, &mut frame_buf, off)?;
            let (fh, page) = frame_buf.split_at(FRAME_HEADER);
            if get_u32(fh, 8) != writer.salt1 || get_u32(fh, 12) != writer.salt2 {
                break;
            }
            let c = frame_crc(crc, fh, page);
            if c != get_u32(fh, 24) {
                break;
            }
            crc = c;
            intact = i + 1;
            last = Some(FrameHead::of(fh));
            let global = i + 1; // base is 0 for a recovered generation
            pending.push((get_u32(fh, 0), global));
            if get_u32(fh, 4) != 0 {
                for (id, f) in pending.drain(..) {
                    index.insert(id, f);
                }
                writer.frames = i + 1;
                writer.last_crc = c;
                last_txn = Some(get_u64(fh, 16));
            }
        }

        let max_frame = writer.frames;
        let beyond = writer.beyond(file, intact..total_frames, crc, last, &index, pending)?;
        Ok(Some(Recovered {
            writer,
            index,
            max_frame,
            last_txn,
            beyond,
        }))
    }

    /// Looks for commits in `frames`, whose first one is not intact. `crc` and `last`
    /// belong to the frame before it; `pending` holds the frames between the last
    /// commit in `index` and that one.
    fn beyond(
        &self,
        file: &File,
        frames: Range<u64>,
        mut crc: u32,
        last: Option<FrameHead>,
        index: &WalIndex,
        mut pending: Vec<(PageId, u64)>,
    ) -> Result<Option<Beyond>> {
        let mut found: Option<Beyond> = None;
        let mut first_txn = None;
        let mut damaged: Vec<(PageId, u64)> = Vec::new();
        // The first frame whose header cannot be believed.
        let mut unknown = None;
        // Transaction of the frame before, and whether it ended there (if known).
        let mut before = last.map(|h| (h.txn, Some(h.commit)));
        let mut buf = vec![0u8; FRAME_SIZE];
        for i in frames {
            let global = i + 1;
            let off = WAL_HEADER as u64 + i * FRAME_SIZE as u64;
            pio::read_exact_at(file, &mut buf[..FRAME_HEADER], off)?;
            if get_u32(&buf, 8) != self.salt1 || get_u32(&buf, 12) != self.salt2 {
                // Left over from an earlier generation, or overwritten.
                unknown.get_or_insert(global);
                before = None;
                continue;
            }
            pio::read_exact_at(file, &mut buf[FRAME_HEADER..], off + FRAME_HEADER as u64)?;
            let (fh, page) = buf.split_at(FRAME_HEADER);
            let head = FrameHead::of(fh);
            let intact = frame_crc(crc, fh, page) == get_u32(fh, 24);
            crc = get_u32(fh, 24);
            // Commits are numbered without a gap. Frames that a version before 0.6.0
            // abandoned (it went on writing in front of them) break that order.
            let follows = match before {
                Some((txn, Some(true))) => head.txn == txn.wrapping_add(1),
                Some((txn, Some(false))) => head.txn == txn,
                Some((txn, None)) => head.txn.wrapping_sub(txn) <= 1,
                None => true,
            };
            if get_u32(fh, 28) != !head.page || !follows {
                unknown.get_or_insert(global);
            }
            before = Some((head.txn, intact.then_some(head.commit)));
            if !intact {
                damaged.push((head.page, global));
                continue;
            }
            let first_txn = *first_txn.get_or_insert(head.txn);
            pending.push((head.page, global));
            if head.commit {
                let b = found.get_or_insert_with(|| Beyond {
                    first_txn,
                    last_txn: 0,
                    max_frame: 0,
                    index: index.clone(),
                    missing: None,
                });
                for (id, f) in pending.drain(..) {
                    b.index.insert(id, f);
                }
                b.last_txn = head.txn;
                b.max_frame = global;
            }
        }
        if let Some(b) = &mut found
            && unknown.is_none_or(|f| f > b.max_frame)
        {
            damaged.retain(|&(id, f)| {
                f <= b.max_frame
                    && b.index
                        .lookup(id, b.max_frame)
                        .is_none_or(|newer| newer < f)
            });
            b.missing = Some(damaged.into_iter().map(|(id, _)| id).collect());
        }
        Ok(found)
    }

    /// Leaves everything up to frame `frame` behind: the next generation starts
    /// after it. Nothing may be appended before that.
    pub fn skip_to(&mut self, frame: u64) {
        self.frames = self.frames.max(frame - self.base);
    }

    fn fresh(checkpoint_seq: u32, base: u64, db_id: u64) -> Self {
        let mut w = WalWriter {
            salt1: crate::util::random_u64() as u32,
            salt2: crate::util::random_u64() as u32,
            checkpoint_seq,
            last_crc: 0,
            frames: 0,
            base,
            db_id,
        };
        w.last_crc = get_u32(&w.header_bytes(), 44);
        w
    }

    /// Appends one transaction. `pages` hold sealed page images; the last one becomes
    /// the commit frame. Returns the global frame number of each page, in order.
    /// Nothing in `self` changes unless the write succeeds.
    pub fn append(
        &mut self,
        file: &File,
        buf: &mut Vec<u8>,
        pages: &[(PageId, &[u8; PAGE_SIZE])],
        seal: impl Fn(PageId, &mut [u8; PAGE_SIZE]) -> Result<()>,
        commit_page_count: u32,
        txn_id: u64,
    ) -> Result<Vec<u64>> {
        if pages.is_empty() {
            return Err(DxError::InvalidArgument("empty transaction".into()));
        }
        buf.clear();
        buf.resize(pages.len() * FRAME_SIZE, 0);
        let mut crc = self.last_crc;
        let mut numbers = Vec::with_capacity(pages.len());
        for (i, (id, page)) in pages.iter().enumerate() {
            let frame = &mut buf[i * FRAME_SIZE..(i + 1) * FRAME_SIZE];
            let (fh, payload) = frame.split_at_mut(FRAME_HEADER);
            let payload: &mut [u8; PAGE_SIZE] = payload
                .try_into()
                .map_err(|_| DxError::corrupt("WAL frame size mismatch"))?;
            payload.copy_from_slice(&page[..]);
            seal(*id, payload)?;
            put_u32(fh, 0, *id);
            put_u32(
                fh,
                4,
                if i + 1 == pages.len() {
                    commit_page_count
                } else {
                    0
                },
            );
            put_u32(fh, 8, self.salt1);
            put_u32(fh, 12, self.salt2);
            put_u64(fh, 16, txn_id);
            crc = frame_crc(crc, fh, payload);
            put_u32(fh, 24, crc);
            put_u32(fh, 28, !*id);
            numbers.push(self.base + self.frames + i as u64 + 1);
        }
        let offset = WAL_HEADER as u64 + self.frames * FRAME_SIZE as u64;
        pio::write_all_at(file, buf, offset)?;
        self.frames += pages.len() as u64;
        self.last_crc = crc;
        Ok(numbers)
    }

    /// The writer of the next generation, used once a checkpoint copied every
    /// frame into the main file (which must already be synced).
    pub fn next_generation(&self) -> WalWriter {
        WalWriter::fresh(
            self.checkpoint_seq.wrapping_add(1),
            self.base + self.frames,
            self.db_id,
        )
    }

    /// Writes this generation's header over the old one, truncating the file
    /// when it grew past `max_len` bytes (otherwise it is reused). Frames of the
    /// old generation left behind fail the salt check, so the header needs no
    /// fsync of its own before new frames follow: the commit or checkpoint
    /// that makes those frames durable syncs it too.
    pub fn start(&self, file: &File, max_len: u64) -> Result<()> {
        self.write_header(file)?;
        if file.metadata()?.len() > max_len {
            file.set_len(WAL_HEADER as u64)?;
        }
        Ok(())
    }
}
