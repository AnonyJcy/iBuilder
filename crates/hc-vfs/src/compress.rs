//! On-device `.nsp` / `.xci` → block-compressed `.nsz` (`NCZBLOCK`, 256 KiB blocks) compressor.
//!
//! Aligns `NCZBLOCK` to `2^18 = 256 KiB` — matching [`crate::direct::Config::block`] 1:1 so
//! DirectArchive random reads suffer zero read amplification, ~0.2 ms decode on Apple Silicon,
//! and 4× smaller per-worker LRU memory compared to 1 MiB blocks.
//!
//! Safety guarantees:
//! * Never modifies the source `.nsp` / `.xci` — writes atomically to `<dest>.part`.
//! * Only compresses eligible `.nca` entries (`>= 1 MiB`, non-sparse, non-BKTR, encryption None /
//!   AesCtr / AesCtrSkipLayerHash with available key). All other entries (`.tik`, `.cert`, `.xml`,
//!   `.cnmt.nca`, small NCAs, BKTR updates, sparse NCAs, already-compressed `.ncz`) are copied
//!   verbatim.
//! * Rejects outputs that save less than `min_savings_pct` (default 5%), cleaning up `.part`.
//! * Validates every written `.ncz` entry with [`crate::ncz::Ncz::open_with`] before returning.

#![deny(unsafe_code)]

use std::fmt;
use std::fs::{self, File, OpenOptions};
use std::os::unix::fs::FileExt;
use std::path::{Path, PathBuf};

use hc_keys::Keys;

use crate::ctr::Ctr;
use crate::ctr_ex;
use crate::hierarchical_sha256::HierarchicalSha256;
use crate::nca::{self, EncryptionType, FS_HEADER_AT, FS_HEADER_STRIDE, Header};
use crate::ncz::{self, Ncz};
use crate::{Pfs0, container, hfs0, romfs};

/// Block size exponent aligned 1:1 with `DirectArchive::Config::block` (`2^18 = 256 KiB`).
pub const DEFAULT_BLOCK_EXP: u8 = 18;
/// Default minimum savings required (percentage of original size) to keep the compressed `.nsz`.
pub const DEFAULT_MIN_SAVINGS_PCT: u64 = 5;
/// Only compress `.nca` entries at least 1 MiB in size (smaller metadata/control NCAs stay raw).
const MIN_NCA_COMPRESS_BYTES: u64 = 1 << 20;
/// zstd compression level: fast on mobile CPUs, near-optimal ratio for 256 KiB blocks.
const ZSTD_LEVEL: i32 = 3;
/// Parallel batch size in bytes (16 MiB input -> ~32 MiB peak RAM across workers).
const BATCH_BYTES: usize = 16 << 20;
/// Copy chunk size for verbatim entries.
const COPY_CHUNK: usize = 4 << 20;
/// Maximum number of blocks in an NCZBLOCK table (64 MiB table).
const MAX_BLOCKS: u64 = 16 << 20;

const TICKET_TITLE_KEY_AT: u64 = 0x180;
const TICKET_TITLE_KEY_TYPE_AT: u64 = 0x281;
const TICKET_RIGHTS_ID_AT: u64 = 0x2A0;

/// Progress callback: `(bytes_processed, total_bytes) -> continue`. Return `false` to cancel.
pub type Progress<'a> = &'a mut dyn FnMut(u64, u64) -> bool;

#[derive(Debug, Clone)]
pub struct Options {
    /// Block size exponent (`12..=24`, default `18` = 256 KiB).
    pub block_exp: u8,
    /// Minimum percentage saved to accept the output (`0..=95`, default `5`).
    pub min_savings_pct: u64,
    /// zstd level (`1..=19`, default `3`).
    pub zstd_level: i32,
}

impl Default for Options {
    fn default() -> Self {
        Self {
            block_exp: DEFAULT_BLOCK_EXP,
            min_savings_pct: DEFAULT_MIN_SAVINGS_PCT,
            zstd_level: ZSTD_LEVEL,
        }
    }
}

/// Summary returned after writing and verifying `<dest>.part` (caller renames to final `.nsz`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Report {
    pub original_bytes: u64,
    pub compressed_bytes: u64,
    /// Pairs of `(old_nca_name, new_ncz_name)` for entries that were compressed.
    pub renamed_entries: Vec<(String, String)>,
}

#[derive(Debug)]
pub enum Error {
    Io(std::io::Error),
    Unsupported(String),
    NoKey(String),
    Bad(String),
    TooLittleSavings {
        original_bytes: u64,
        compressed_bytes: u64,
    },
    NothingCompressible,
    Cancelled,
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::Io(e) => write!(f, "{e}"),
            Error::Unsupported(s) => write!(f, "{s}"),
            Error::NoKey(s) => write!(f, "{s}"),
            Error::Bad(s) => write!(f, "{s}"),
            Error::TooLittleSavings {
                original_bytes,
                compressed_bytes,
            } => {
                let saved = original_bytes.saturating_sub(*compressed_bytes);
                let pct = if *original_bytes > 0 {
                    (saved as f64 * 100.0) / (*original_bytes as f64)
                } else {
                    0.0
                };
                write!(
                    f,
                    "compression gain too small ({pct:.1}%, {} -> {} bytes)",
                    original_bytes, compressed_bytes
                )
            }
            Error::NothingCompressible => {
                write!(f, "no compressible NCA entries found in container")
            }
            Error::Cancelled => write!(f, "cancelled"),
        }
    }
}

impl std::error::Error for Error {}

impl From<std::io::Error> for Error {
    fn from(e: std::io::Error) -> Self {
        Error::Io(e)
    }
}

impl From<crate::Error> for Error {
    fn from(e: crate::Error) -> Self {
        Error::Bad(e.to_string())
    }
}

impl From<ncz::Error> for Error {
    fn from(e: ncz::Error) -> Self {
        Error::Bad(e.to_string())
    }
}

#[derive(Clone)]
struct SrcEntry {
    name: String,
    offset: u64,
    size: u64,
}

#[derive(Clone, Copy)]
struct TicketSpan {
    offset: u64,
    size: u64,
}

#[derive(Clone)]
struct NczSpan {
    offset: u64,
    size: u64,
    crypto_type: u64,
    key: [u8; 16],
    upper: u64,
}

struct NcaPlan {
    nca_size: u64,
    spans: Vec<NczSpan>,
}

fn is_nca_name(name: &str) -> bool {
    Path::new(name)
        .extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| e.eq_ignore_ascii_case("nca"))
}

fn nca_to_ncz_name(name: &str) -> String {
    match name.rsplit_once('.') {
        Some((stem, _)) if !stem.is_empty() => format!("{stem}.ncz"),
        _ => format!("{name}.ncz"),
    }
}

fn read_pfs0(f: &File, at: u64, end: u64) -> Result<Pfs0, Error> {
    let mut h = [0u8; 0x10];
    f.read_exact_at(&mut h, at)?;
    let count = u32::from_le_bytes(h[4..8].try_into().unwrap()) as u64;
    let names = u32::from_le_bytes(h[8..12].try_into().unwrap()) as u64;
    let need = 0x10 + 0x18 * count + names;
    if need > 16 << 20 || count > Pfs0::MAX_ENTRIES as u64 {
        return Err(Error::Bad(format!("PFS0 table too large ({need} bytes)")));
    }
    let mut t = vec![0u8; need as usize];
    f.read_exact_at(&mut t, at)?;
    Ok(Pfs0::parse(&t, end)?)
}

fn read_hfs0(f: &File, at: u64, end: u64) -> Result<hfs0::Hfs0, Error> {
    let mut h = [0u8; 0x10];
    f.read_exact_at(&mut h, at)?;
    let count = u32::from_le_bytes(h[4..8].try_into().unwrap()) as u64;
    let names = u32::from_le_bytes(h[8..12].try_into().unwrap()) as u64;
    let need = 0x10 + 0x40 * count + names;
    if need > 16 << 20 || count > hfs0::Hfs0::MAX_ENTRIES as u64 {
        return Err(Error::Bad(format!("HFS0 table too large ({need} bytes)")));
    }
    let mut t = vec![0u8; need as usize];
    f.read_exact_at(&mut t, at)?;
    Ok(hfs0::Hfs0::parse(&t, end, at)?)
}

fn list_container_entries(f: &mut File, len: u64) -> Result<Vec<SrcEntry>, Error> {
    let kind = container::detect(f, len)?;
    match kind {
        container::Kind::Nsp => {
            let pfs = read_pfs0(f, 0, len)?;
            Ok(pfs
                .entries
                .into_iter()
                .map(|e| SrcEntry {
                    name: e.name,
                    offset: e.offset,
                    size: e.size,
                })
                .collect())
        }
        container::Kind::Xci { root } => {
            let top = read_hfs0(f, root, len)?;
            let sec = top
                .find(hfs0::secure_partition_name())
                .ok_or_else(|| Error::Bad("XCI missing secure partition".into()))?;
            let inner = read_hfs0(f, sec.offset, sec.offset + sec.size)?;
            if inner
                .partitions
                .iter()
                .any(|e| Path::new(&e.name).extension().and_then(|x| x.to_str()).is_some_and(|x| x.eq_ignore_ascii_case("ncz")))
            {
                return Err(Error::Unsupported("container is already compressed (.xcz)".into()));
            }
            Ok(inner
                .partitions
                .into_iter()
                .map(|e| SrcEntry {
                    name: e.name,
                    offset: e.offset,
                    size: e.size,
                })
                .collect())
        }
        container::Kind::Nsz { .. } | container::Kind::Ncz => {
            Err(Error::Unsupported("container is already compressed (.nsz/.ncz)".into()))
        }
        container::Kind::Unknown => Err(Error::Unsupported("unsupported container format".into())),
    }
}

fn parse_hex16(s: &str) -> Option<[u8; 16]> {
    if s.len() != 32 {
        return None;
    }
    let mut out = [0u8; 16];
    for (i, chunk) in s.as_bytes().chunks_exact(2).enumerate() {
        let hi = (chunk[0] as char).to_digit(16)?;
        let lo = (chunk[1] as char).to_digit(16)?;
        out[i] = ((hi << 4) | lo) as u8;
    }
    Some(out)
}

fn collect_tickets(f: &File, entries: &[SrcEntry]) -> Vec<([u8; 16], TicketSpan)> {
    let mut out = Vec::new();
    for e in entries {
        if !e.name.to_ascii_lowercase().ends_with(".tik") {
            continue;
        }
        let span = TicketSpan {
            offset: e.offset,
            size: e.size,
        };
        let mut rid = e
            .name
            .strip_suffix(".tik")
            .or_else(|| e.name.strip_suffix(".TIK"))
            .and_then(parse_hex16);
        if e.size >= TICKET_RIGHTS_ID_AT + 16 {
            let mut emb = [0u8; 16];
            if f.read_exact_at(&mut emb, e.offset + TICKET_RIGHTS_ID_AT)
                .is_ok()
                && emb != [0u8; 16]
            {
                rid = Some(emb);
            }
        }
        if let Some(id) = rid {
            out.push((id, span));
        }
    }
    out
}

fn read_title_key(
    f: &File,
    ticket: TicketSpan,
    keys: &Keys,
    revision: u8,
    rights_id: [u8; 16],
) -> Option<[u8; 16]> {
    if ticket.size < TICKET_RIGHTS_ID_AT + 16 {
        return None;
    }
    let mut kind = [0u8; 1];
    f.read_exact_at(&mut kind, ticket.offset + TICKET_TITLE_KEY_TYPE_AT)
        .ok()?;
    if kind[0] != 0 {
        return None; // personalized ticket
    }
    let mut emb = [0u8; 16];
    f.read_exact_at(&mut emb, ticket.offset + TICKET_RIGHTS_ID_AT)
        .ok()?;
    if emb != [0u8; 16] && emb != rights_id {
        return None;
    }
    let kek = keys.titlekek(revision).ok()?;
    let mut block = [0u8; 16];
    f.read_exact_at(&mut block, ticket.offset + TICKET_TITLE_KEY_AT)
        .ok()?;
    ibuilder_shadersplit::aes::Aes128::new(&kek).decrypt_block(&mut block);
    Some(block)
}

fn skip_layer_hash_boundary(fs: &[u8], section: nca::Section) -> Option<u64> {
    if section.encryption != EncryptionType::AES_CTR_SKIP_LAYER_HASH {
        return Some(0);
    }
    match section.fs_type {
        0 => {
            let ivfc = romfs::Ivfc::parse(&fs[8..8 + romfs::IVFC_SUPERBLOCK_LEN])?;
            Some(ivfc.data_start() as u64)
        }
        1 => {
            let h = HierarchicalSha256::parse(fs).ok()?;
            Some(h.layers[1].offset)
        }
        _ => None,
    }
}

/// Inspects an `.nca` entry and builds a contiguous `NCZSECTN` decryption plan over `[0x4000..size)`.
/// Returns `None` if the entry should be copied verbatim as `.nca` (too small, sparse, BKTR, XTS,
/// section starts before 0x4000, or missing key).
fn plan_nca(
    f: &File,
    entry: &SrcEntry,
    keys: &Keys,
    header_key: &[u8; 32],
    tickets: &[([u8; 16], TicketSpan)],
) -> Option<NcaPlan> {
    if !is_nca_name(&entry.name) || entry.size < MIN_NCA_COMPRESS_BYTES {
        return None;
    }
    let header = Header::read_at(f, entry.offset, header_key).ok()?;
    let nca_size = entry.size;
    let body_start = ncz::HEADER_LEN as u64;
    if nca_size <= body_start {
        return None;
    }

    let mut active_sections: Vec<nca::Section> = header
        .sections()
        .into_iter()
        .filter(|s| s.size() > 0)
        .collect();
    if active_sections.is_empty() {
        return None;
    }
    active_sections.sort_by_key(|s| s.offset());

    // Refuse overlapping sections, out-of-bounds sections, or sections starting before 0xC00.
    // DLC NCAs often start their first section at 0xC00 (inside the 0x4000-byte NCZ header):
    // `ncz.rs` handles Crypto::None and Crypto::Ctr spans starting in 0xC00..0x4000 automatically.
    let first_start = active_sections[0].offset();
    if first_start < 0xC00 {
        return None;
    }
    let mut prev_end = first_start.min(body_start);
    let mut raw_spans: Vec<NczSpan> = Vec::new();
    for s in active_sections {
        let start = s.offset();
        let len = s.size();
        let end = start.checked_add(len)?;
        if start < prev_end || end > nca_size {
            return None;
        }
        let fs = &header.raw[FS_HEADER_AT + s.index * FS_HEADER_STRIDE..][..FS_HEADER_STRIDE];
        // Skip sparse NCAs (copy verbatim as .nca for 100% safety).
        if ctr_ex::sparse_generation(fs).ok()? != 0 {
            return None;
        }
        if start > prev_end {
            raw_spans.push(NczSpan {
                offset: prev_end,
                size: start - prev_end,
                crypto_type: 1,
                key: [0u8; 16],
                upper: 0,
            });
        }
        match s.encryption {
            1 => {
                raw_spans.push(NczSpan {
                    offset: start,
                    size: len,
                    crypto_type: 1,
                    key: [0u8; 16],
                    upper: 0,
                });
            }
            3 | EncryptionType::AES_CTR_SKIP_LAYER_HASH => {
                let key = if let Some(k) = header.content_key(keys, 2) {
                    k
                } else if header.has_rights_id() {
                    let rid = header.rights_id();
                    let tik = tickets
                        .iter()
                        .find(|(id, _)| *id == rid)
                        .or_else(|| (tickets.len() == 1).then(|| &tickets[0]))?;
                    read_title_key(f, tik.1, keys, header.master_revision(), rid)?
                } else {
                    return None;
                };
                let upper = s.upper_counter(&header);
                let skip_end = skip_layer_hash_boundary(fs, s)?;
                if skip_end > len {
                    return None;
                }
                if start < body_start && skip_end > 0 {
                    return None;
                }
                if skip_end > 0 {
                    raw_spans.push(NczSpan {
                        offset: start,
                        size: skip_end,
                        crypto_type: 1,
                        key: [0u8; 16],
                        upper: 0,
                    });
                }
                if len > skip_end {
                    raw_spans.push(NczSpan {
                        offset: start + skip_end,
                        size: len - skip_end,
                        crypto_type: 3,
                        key,
                        upper,
                    });
                }
            }
            // Skip BKTR (4, 6), XTS (2), or unknown encryption: copy verbatim as .nca.
            _ => return None,
        }
        prev_end = end;
    }
    if prev_end < nca_size {
        raw_spans.push(NczSpan {
            offset: prev_end,
            size: nca_size - prev_end,
            crypto_type: 1,
            key: [0u8; 16],
            upper: 0,
        });
    }
    if raw_spans.is_empty() {
        return None;
    }
    Some(NcaPlan {
        nca_size,
        spans: raw_spans,
    })
}

/// Decrypts a contiguous NCA byte range `[nca_off..nca_off + buf.len())` in place according to `spans`.
fn decrypt_nca_window(spans: &[NczSpan], nca_off: u64, buf: &mut [u8]) {
    let win_end = nca_off + buf.len() as u64;
    for s in spans {
        if s.crypto_type != 3 {
            continue;
        }
        let s_end = s.offset + s.size;
        let lo = nca_off.max(s.offset);
        let hi = win_end.min(s_end);
        if lo >= hi {
            continue;
        }
        let buf_lo = (lo - nca_off) as usize;
        let buf_hi = (hi - nca_off) as usize;
        let slice = &mut buf[buf_lo..buf_hi];
        let aligned = (lo / 0x10) * 0x10;
        let skip = (lo - aligned) as usize;
        if skip == 0 {
            Ctr::decrypt(&s.key, s.upper, lo, slice);
        } else {
            let cipher = ibuilder_shadersplit::aes::Aes128::new(&s.key);
            let mut counter = [0u8; 16];
            counter[..8].copy_from_slice(&s.upper.to_be_bytes());
            counter[8..].copy_from_slice(&(aligned / 0x10).to_be_bytes());
            crate::ctr::xor_keystream_from(&cipher, &mut counter, skip, slice);
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn write_ncz_entry(
    src: &File,
    entry: &SrcEntry,
    plan: &NcaPlan,
    opts: &Options,
    out: &File,
    at: u64,
    done: &mut u64,
    total: u64,
    progress: Progress<'_>,
) -> Result<u64, Error> {
    // 1. Copy first 0x4000 bytes verbatim (encrypted NCA header).
    let mut header = vec![0u8; ncz::HEADER_LEN];
    src.read_exact_at(&mut header, entry.offset)?;
    out.write_all_at(&header, at)?;

    // 2. Write NCZSECTN table.
    let mut sectn = Vec::with_capacity(0x10 + 0x40 * plan.spans.len());
    sectn.extend_from_slice(b"NCZSECTN");
    sectn.extend_from_slice(&(plan.spans.len() as u64).to_le_bytes());
    for s in &plan.spans {
        sectn.extend_from_slice(&s.offset.to_le_bytes());
        sectn.extend_from_slice(&s.size.to_le_bytes());
        sectn.extend_from_slice(&s.crypto_type.to_le_bytes());
        sectn.extend_from_slice(&0u64.to_le_bytes());
        sectn.extend_from_slice(&s.key);
        let mut ctr = [0u8; 16];
        if s.crypto_type == 3 {
            ctr[..8].copy_from_slice(&s.upper.to_be_bytes());
        }
        sectn.extend_from_slice(&ctr);
    }
    let sectn_at = at + ncz::HEADER_LEN as u64;
    out.write_all_at(&sectn, sectn_at)?;

    // 3. Write NCZBLOCK header and reserve block-size table.
    let block_size = 1usize << opts.block_exp;
    let body_len = plan.nca_size - ncz::HEADER_LEN as u64;
    let blocks = body_len.div_ceil(block_size as u64);
    if blocks == 0 || blocks > MAX_BLOCKS {
        return Err(Error::Bad(format!(
            "{}: implausible block count ({blocks})",
            entry.name
        )));
    }
    let mut bh = Vec::with_capacity(24);
    bh.extend_from_slice(b"NCZBLOCK");
    bh.extend_from_slice(&[2, 1, 0, opts.block_exp]);
    bh.extend_from_slice(&(blocks as u32).to_le_bytes());
    bh.extend_from_slice(&body_len.to_le_bytes());
    let bh_at = sectn_at + sectn.len() as u64;
    out.write_all_at(&bh, bh_at)?;

    let sizes_at = bh_at + bh.len() as u64;
    let mut cursor = sizes_at + 4 * blocks;
    let mut sizes: Vec<u8> = Vec::with_capacity((blocks.min(1 << 16) as usize) * 4);

    let threads = std::thread::available_parallelism()
        .map(|n| n.get())
        .unwrap_or(2)
        .clamp(1, 6);
    let batch_blocks = (BATCH_BYTES / block_size).max(1);
    let mut input = vec![0u8; batch_blocks * block_size];
    let mut pos = 0u64;
    let level = opts.zstd_level;

    while pos < body_len {
        let n = ((body_len - pos) as usize).min(input.len());
        let nca_off = ncz::HEADER_LEN as u64 + pos;
        src.read_exact_at(&mut input[..n], entry.offset + nca_off)?;
        decrypt_nca_window(&plan.spans, nca_off, &mut input[..n]);

        let chunks: Vec<&[u8]> = input[..n].chunks(block_size).collect();
        let mut packed: Vec<Option<Vec<u8>>> = vec![None; chunks.len()];
        let per = chunks.len().div_ceil(threads);
        std::thread::scope(|s| {
            for (cs, outs) in chunks.chunks(per).zip(packed.chunks_mut(per)) {
                s.spawn(move || {
                    for (c, out_slot) in cs.iter().zip(outs.iter_mut()) {
                        *out_slot = zstd::bulk::compress(c, level)
                            .ok()
                            .filter(|zz| zz.len() < c.len());
                    }
                });
            }
        });

        for (c, p) in chunks.iter().zip(packed) {
            let data: &[u8] = p.as_deref().unwrap_or(c);
            out.write_all_at(data, cursor)?;
            cursor += data.len() as u64;
            sizes.extend_from_slice(&(data.len() as u32).to_le_bytes());
        }
        pos += n as u64;
        *done += n as u64;
        if !progress(*done, total) {
            return Err(Error::Cancelled);
        }
    }

    out.write_all_at(&sizes, sizes_at)?;
    *done += ncz::HEADER_LEN as u64;
    Ok(cursor)
}

#[allow(clippy::too_many_arguments)]
fn copy_verbatim(
    src: &File,
    src_off: u64,
    len: u64,
    out: &File,
    mut dst_off: u64,
    done: &mut u64,
    total: u64,
    progress: Progress<'_>,
) -> Result<(), Error> {
    let mut buf = vec![0u8; COPY_CHUNK.min(len as usize).max(1)];
    let mut rem = len;
    let mut pos = src_off;
    while rem > 0 {
        let n = (rem as usize).min(buf.len());
        src.read_exact_at(&mut buf[..n], pos)?;
        out.write_all_at(&buf[..n], dst_off)?;
        pos += n as u64;
        dst_off += n as u64;
        rem -= n as u64;
        *done += n as u64;
        if !progress(*done, total) {
            return Err(Error::Cancelled);
        }
    }
    Ok(())
}

/// Computes the `.nsz` destination path beside `src` (`.nsp` / `.xci` → `.nsz`).
pub fn output_nsz_path(src: &Path) -> Option<PathBuf> {
    let ext = src.extension()?.to_str()?.to_ascii_lowercase();
    if ext != "nsp" && ext != "xci" {
        return None;
    }
    Some(src.with_extension("nsz"))
}

/// Compresses a `.nsp` or `.xci` container into a block-compressed `.nsz` at `part_out`.
///
/// The caller owns renaming `part_out` to its final `.nsz` path (after optional sidecar rebinding).
/// On any error (including cancellation or insufficient savings), `part_out` is removed.
pub fn compress_to_nsz_part(
    src_path: &Path,
    part_out: &Path,
    keys: &Keys,
    opts: &Options,
    progress: Progress<'_>,
) -> Result<Report, Error> {
    if !(12..=24).contains(&opts.block_exp) {
        return Err(Error::Bad(format!("invalid block_exp {}", opts.block_exp)));
    }
    let hdr_key = keys
        .get("header_key")
        .and_then(|k| k.as32())
        .copied()
        .ok_or_else(|| Error::NoKey("prod.keys missing header_key".into()))?;

    let mut src = File::open(src_path)?;
    let original_bytes = src.metadata()?.len();
    let entries = list_container_entries(&mut src, original_bytes)?;
    let tickets = collect_tickets(&src, &entries);

    let mut plans: Vec<(SrcEntry, String, Option<NcaPlan>)> = Vec::with_capacity(entries.len());
    let mut renamed_entries = Vec::new();
    let mut total = 0u64;

    for e in entries {
        total = total.saturating_add(e.size);
        if let Some(plan) = plan_nca(&src, &e, keys, &hdr_key, &tickets) {
            let new_name = nca_to_ncz_name(&e.name);
            renamed_entries.push((e.name.clone(), new_name.clone()));
            plans.push((e, new_name, Some(plan)));
        } else {
            let name = e.name.clone();
            plans.push((e, name, None));
        }
    }

    if renamed_entries.is_empty() {
        return Err(Error::NothingCompressible);
    }

    let result = (|| -> Result<u64, Error> {
        let out = OpenOptions::new()
            .create(true)
            .truncate(true)
            .write(true)
            .open(part_out)?;

        let mut names = Vec::new();
        let mut name_off = Vec::with_capacity(plans.len());
        for (_, out_name, _) in &plans {
            name_off.push(names.len() as u32);
            names.extend_from_slice(out_name.as_bytes());
            names.push(0);
        }
        let table = 0x10 + 0x18 * plans.len();
        while !(table + names.len()).is_multiple_of(0x20) {
            names.push(0);
        }
        let data_start = (table + names.len()) as u64;

        let mut done = 0u64;
        let mut at = data_start;
        let mut sizes = Vec::with_capacity(plans.len());

        for (e, _, plan) in &plans {
            let start = at;
            match plan {
                Some(p) => {
                    at = write_ncz_entry(&src, e, p, opts, &out, at, &mut done, total, progress)?;
                }
                None => {
                    copy_verbatim(&src, e.offset, e.size, &out, at, &mut done, total, progress)?;
                    at += e.size;
                }
            }
            sizes.push(at - start);
        }

        let mut h = Vec::with_capacity(data_start as usize);
        h.extend_from_slice(b"PFS0");
        h.extend_from_slice(&(plans.len() as u32).to_le_bytes());
        h.extend_from_slice(&(names.len() as u32).to_le_bytes());
        h.extend_from_slice(&0u32.to_le_bytes());
        let mut rel = 0u64;
        for (i, sz) in sizes.iter().enumerate() {
            h.extend_from_slice(&rel.to_le_bytes());
            h.extend_from_slice(&sz.to_le_bytes());
            h.extend_from_slice(&name_off[i].to_le_bytes());
            h.extend_from_slice(&0u32.to_le_bytes());
            rel += sz;
        }
        h.extend_from_slice(&names);
        out.write_all_at(&h, 0)?;
        out.sync_all()?;
        Ok(at)
    })();

    let compressed_bytes = match result {
        Ok(n) => n,
        Err(e) => {
            let _ = fs::remove_file(part_out);
            return Err(e);
        }
    };

    // Enforce minimum savings threshold so already-compressed games aren't pointlessly churned.
    let saved = original_bytes.saturating_sub(compressed_bytes);
    if compressed_bytes >= original_bytes
        || (opts.min_savings_pct > 0
            && saved.saturating_mul(100) < original_bytes.saturating_mul(opts.min_savings_pct))
    {
        let _ = fs::remove_file(part_out);
        return Err(Error::TooLittleSavings {
            original_bytes,
            compressed_bytes,
        });
    }

    // Verify PFS0 table and every written .ncz entry opens cleanly with NCZBLOCK layout.
    if let Err(e) = verify_nsz(part_out, opts.block_exp) {
        let _ = fs::remove_file(part_out);
        return Err(e);
    }

    Ok(Report {
        original_bytes,
        compressed_bytes,
        renamed_entries,
    })
}

fn verify_nsz(path: &Path, expected_block_exp: u8) -> Result<(), Error> {
    let f = File::open(path)?;
    let len = f.metadata()?.len();
    let pfs = read_pfs0(&f, 0, len)?;
    let mut ncz_count = 0usize;
    for e in &pfs.entries {
        if Path::new(&e.name)
            .extension()
            .and_then(|x| x.to_str())
            .is_some_and(|x| x.eq_ignore_ascii_case("ncz"))
        {
            let z = Ncz::open_with(&f, e.offset, e.size, &e.name, ncz::Envelope::Pfs0, false)?;
            match z.layout() {
                ncz::Layout::Blocks { block_size, .. }
                    if block_size == (1u64 << expected_block_exp) => {}
                other => {
                    return Err(Error::Bad(format!(
                        "verification failed for {}: unexpected layout {other:?}",
                        e.name
                    )));
                }
            }
            // Spot-read start and end of the virtual NCA stream to confirm zstd blocks decode.
            let mut probe = [0u8; 64];
            let tail_at = z.len().saturating_sub(probe.len() as u64);
            z.read_at(ncz::HEADER_LEN as u64, &mut probe)?;
            z.read_at(tail_at, &mut probe)?;
            ncz_count += 1;
        }
    }
    if ncz_count == 0 {
        return Err(Error::Bad("verification found zero .ncz entries".into()));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::direct::{DirectRomFs, Spec};
    use crate::extract;
    use crate::testgen as g;
    use std::sync::Arc;
    use std::sync::atomic::{AtomicU64, Ordering};

    static SEQ: AtomicU64 = AtomicU64::new(0);

    fn tmpdir(tag: &str) -> PathBuf {
        let n = SEQ.fetch_add(1, Ordering::Relaxed);
        let d = std::env::temp_dir().join(format!(
            "hc-vfs-compress-{}-{tag}-{n}",
            std::process::id()
        ));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        d
    }

    /// Builds a compressible ~2 MiB RomFS image so the Program NCA exceeds MIN_NCA_COMPRESS_BYTES.
    fn big_romfs() -> Vec<u8> {
        let payload_a = vec![0x42u8; 1_200_000];
        let payload_b: Vec<u8> = (0..900_000).map(|i| ((i / 64) & 0xFF) as u8).collect();
        g::romfs(&[("data/a.bin", payload_a), ("data/b.bin", payload_b)], &[])
    }

    #[test]
    fn nsp_compresses_to_256k_block_nsz_and_extracts_and_mounts_identically() {
        let d = tmpdir("nsp-roundtrip");
        let romfs = big_romfs();
        let exefs = g::exefs(b"MAIN-PROGRAM-DATA");
        let prog = g::program_nca(exefs, &romfs);
        let small_meta = vec![0xAAu8; 8192];
        let nsp = d.join("game.nsp");
        fs::write(&nsp, g::pfs0(&[("prog.nca", prog), ("meta.cnmt.nca", small_meta)])).unwrap();

        let keys = g::keys();
        let part = d.join("game.nsz.part");
        let mut ticks = 0usize;
        let report = compress_to_nsz_part(&nsp, &part, &keys, &Options::default(), &mut |_, _| {
            ticks += 1;
            true
        })
        .unwrap();
        assert!(ticks > 0);
        assert!(report.compressed_bytes < report.original_bytes / 4, "{report:?}");
        assert_eq!(
            report.renamed_entries,
            vec![("prog.nca".to_string(), "prog.ncz".to_string())]
        );

        let nsz = d.join("game.nsz");
        fs::rename(&part, &nsz).unwrap();

        // 1. Full extraction matches byte-for-byte.
        let out_nsp = d.join("ex-nsp");
        let out_nsz = d.join("ex-nsz");
        extract::extract_to(&nsp, &keys, &out_nsp).unwrap();
        extract::extract_to(&nsz, &keys, &out_nsz).unwrap();
        assert_eq!(
            fs::read(out_nsp.join("RomFS.img")).unwrap(),
            fs::read(out_nsz.join("RomFS.img")).unwrap()
        );
        assert_eq!(
            fs::read(out_nsp.join("ExeFS/main")).unwrap(),
            fs::read(out_nsz.join("ExeFS/main")).unwrap()
        );

        // 2. DirectArchive mounts and reads identically from the compressed 256 KiB .nsz.
        let m_nsp = DirectRomFs::open(
            &Spec {
                container: nsp.clone(),
                update: None,
                aoc: None,
                title: None,
            },
            Arc::new(g::keys()),
        )
        .unwrap();
        let m_nsz = DirectRomFs::open(
            &Spec {
                container: nsz.clone(),
                update: None,
                aoc: None,
                title: None,
            },
            Arc::new(g::keys()),
        )
        .unwrap();
        assert_eq!(m_nsp.len(), m_nsz.len());
        assert!(!m_nsz.identity().source.solid_ncz);
        let mut a = vec![0u8; m_nsp.len() as usize];
        let mut b = vec![0u8; m_nsz.len() as usize];
        m_nsp.read_at(0, &mut a).unwrap();
        m_nsz.read_at(0, &mut b).unwrap();
        assert_eq!(a, b);
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn xci_compresses_to_256k_block_nsz_and_extracts_identically() {
        let d = tmpdir("xci-roundtrip");
        let romfs = big_romfs();
        let prog = g::program_nca(g::exefs(b"XCI-MAIN"), &romfs);
        let xci = d.join("cart.xci");
        fs::write(&xci, g::xci(&[("prog.nca", prog)])).unwrap();

        let keys = g::keys();
        let part = d.join("cart.nsz.part");
        let report =
            compress_to_nsz_part(&xci, &part, &keys, &Options::default(), &mut |_, _| true)
                .unwrap();
        assert!(report.compressed_bytes < report.original_bytes / 4);

        let nsz = d.join("cart.nsz");
        fs::rename(&part, &nsz).unwrap();

        let out_xci = d.join("ex-xci");
        let out_nsz = d.join("ex-nsz");
        extract::extract_to(&xci, &keys, &out_xci).unwrap();
        extract::extract_to(&nsz, &keys, &out_nsz).unwrap();
        assert_eq!(
            fs::read(out_xci.join("RomFS.img")).unwrap(),
            fs::read(out_nsz.join("RomFS.img")).unwrap()
        );
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn ticket_encrypted_dlc_nsp_compresses_cleanly() {
        let d = tmpdir("tik-roundtrip");
        let keys = Keys::parse(&g::keys_text_with_titlekek()).unwrap();
        let rid = [0x12u8; 16];
        let title_key = [0x34u8; 16];
        let payload_a = vec![0x42u8; 1_200_000];
        let payload_b: Vec<u8> = (0..900_000).map(|i| ((i / 64) & 0xFF) as u8).collect();
        let nca = g::data_nca_ticketed(
            5,
            0x0100_0000_0001_0001,
            rid,
            &title_key,
            &[("data/a.bin", payload_a), ("data/b.bin", payload_b)],
        );
        let tik = g::ticket(&keys, &title_key);
        let tik_name = format!("{}.tik", crate::hierarchical_sha256::hex(&rid));
        let nsp = d.join("dlc.nsp");
        fs::write(&nsp, g::pfs0(&[("dlc.nca", nca), (&tik_name, tik)])).unwrap();

        let part = d.join("dlc.nsz.part");
        let report =
            compress_to_nsz_part(&nsp, &part, &keys, &Options::default(), &mut |_, _| true)
                .unwrap();
        assert_eq!(
            report.renamed_entries,
            vec![("dlc.nca".to_string(), "dlc.ncz".to_string())]
        );
        let nsz = d.join("dlc.nsz");
        fs::rename(&part, &nsz).unwrap();

        let m_nsp = DirectRomFs::open(
            &Spec {
                container: nsp.clone(),
                update: None,
                aoc: Some(0x0100_0000_0001_0001),
                title: None,
            },
            Arc::new(Keys::parse(&g::keys_text_with_titlekek()).unwrap()),
        )
        .unwrap();
        let m_nsz = DirectRomFs::open(
            &Spec {
                container: nsz.clone(),
                update: None,
                aoc: Some(0x0100_0000_0001_0001),
                title: None,
            },
            Arc::new(Keys::parse(&g::keys_text_with_titlekek()).unwrap()),
        )
        .unwrap();
        let mut a = vec![0u8; m_nsp.len() as usize];
        let mut b = vec![0u8; m_nsz.len() as usize];
        m_nsp.read_at(0, &mut a).unwrap();
        m_nsz.read_at(0, &mut b).unwrap();
        assert_eq!(a, b);
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn incompressible_nsp_is_rejected_and_cleans_part() {
        let d = tmpdir("incompressible");
        // Deterministic pseudo-random incompressible payload (xorshift64).
        let mut state: u64 = 0xDEAD_BEEF_CAFE_BABE;
        let mut rand_data = vec![0u8; 1_500_000];
        for b in &mut rand_data {
            state ^= state << 13;
            state ^= state >> 7;
            state ^= state << 17;
            *b = (state & 0xFF) as u8;
        }
        let romfs = g::romfs(&[("rand.bin", rand_data)], &[]);
        let prog = g::program_nca(g::exefs(b"M"), &romfs);
        let nsp = d.join("rand.nsp");
        fs::write(&nsp, g::pfs0(&[("prog.nca", prog)])).unwrap();

        let part = d.join("rand.nsz.part");
        let err = compress_to_nsz_part(&nsp, &part, &g::keys(), &Options::default(), &mut |_, _| {
            true
        })
        .unwrap_err();
        assert!(matches!(err, Error::TooLittleSavings { .. }), "{err}");
        assert!(!part.exists(), ".part must be cleaned up when savings too small");
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn cancel_aborts_and_cleans_part() {
        let d = tmpdir("cancel");
        let romfs = big_romfs();
        let prog = g::program_nca(g::exefs(b"M"), &romfs);
        let nsp = d.join("c.nsp");
        fs::write(&nsp, g::pfs0(&[("prog.nca", prog)])).unwrap();

        let part = d.join("c.nsz.part");
        let err = compress_to_nsz_part(&nsp, &part, &g::keys(), &Options::default(), &mut |_, _| {
            false
        })
        .unwrap_err();
        assert!(matches!(err, Error::Cancelled), "{err}");
        assert!(!part.exists(), ".part must be cleaned up on cancel");
        let _ = fs::remove_dir_all(&d);
    }
}
