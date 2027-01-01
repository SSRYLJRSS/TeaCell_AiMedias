//! 文件哈希：sha256 取前 16 字节 hex（入库去重/重复提示用，T03 起用）

use std::fs::File;
use std::io::{BufReader, Read, Seek, SeekFrom};
use std::path::Path;

use sha2::{Digest, Sha256};

use crate::error::AppResult;

/// 流式计算完整文件 sha256（64 字符小写 hex）。
pub fn sha256_full(path: &Path) -> AppResult<String> {
    sha256_full_with_checkpoint(path, || Ok(()))
}

pub fn sha256_full_with_checkpoint(
    path: &Path,
    mut checkpoint: impl FnMut() -> AppResult<()>,
) -> AppResult<String> {
    checkpoint()?;
    let mut reader = BufReader::new(File::open(path)?);
    sha256_reader_with_checkpoint(&mut reader, checkpoint)
}

/// Hash an already opened file handle so a recovery check can bind the digest
/// to the same filesystem object whose identity it records.
pub fn sha256_full_file(file: &mut File) -> AppResult<String> {
    sha256_full_file_with_checkpoint(file, || Ok(()))
}

pub fn sha256_full_file_with_checkpoint(
    file: &mut File,
    mut checkpoint: impl FnMut() -> AppResult<()>,
) -> AppResult<String> {
    checkpoint()?;
    file.seek(SeekFrom::Start(0))?;
    sha256_reader_with_checkpoint(file, checkpoint)
}

fn sha256_reader_with_checkpoint(
    reader: &mut impl Read,
    mut checkpoint: impl FnMut() -> AppResult<()>,
) -> AppResult<String> {
    let mut hasher = Sha256::new();
    update_hasher_from_reader(&mut *reader, &mut hasher, &mut checkpoint)?;
    Ok(hex_digest(hasher.finalize()))
}

/// 逐 1MiB 块喂给 hasher：每块前调用 `checkpoint`（取消/授权校验），每块后（仅测试）
/// 触发 `AFTER_HASH_CHUNK` 故障注入口，让取消/撤销在下一个块之前中止读取。
fn update_hasher_from_reader<R: Read + ?Sized>(
    reader: &mut R,
    hasher: &mut Sha256,
    checkpoint: &mut impl FnMut() -> AppResult<()>,
) -> AppResult<u64> {
    let mut buf = vec![0u8; 1024 * 1024];
    let mut total = 0u64;
    loop {
        checkpoint()?;
        let n = reader.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        total += n as u64;
        #[cfg(test)]
        AFTER_HASH_CHUNK.with(|hook| {
            if let Some(callback) = hook.borrow_mut().as_mut() {
                callback();
            }
        });
    }
    Ok(total)
}

fn hex_digest(digest: impl AsRef<[u8]>) -> String {
    digest.as_ref().iter().map(|b| format!("{b:02x}")).collect()
}

/// 计划指纹的采样窗口大小：各取文件头、尾 4MiB。
pub const PLAN_FINGERPRINT_SAMPLE_BYTES: u64 = 4 * 1024 * 1024;

/// 计算「计划指纹」：**文件大小前缀** + 头 4MiB + 尾 4MiB 的采样 sha256。
///
/// 用途仅限 prepare→execute 之间的「文件是否被改动」检测：准备阶段用它代替整文件
/// sha256，既能把「改了字节但大小/mtime 不变」的文件判为已变更（采样含文件尾部，
/// 覆盖常见的末尾改动），又避免准备期整读大文件。指纹**显式包含文件长度**，故大小
/// 变化一定会改变指纹。
///
/// 已知限制：对 >8MiB 的文件，若大小与 mtime 均未变、且仅改动中段（头尾 4MiB 之外），
/// 指纹不会察觉——这是「准备期不整读」的已知权衡。
///
/// 注意：**完整 SHA-256 在执行期计算一次**（见 `sha256_full_and_plan_fingerprint_with_checkpoint`），
/// 用于入库去重与落库完整性；本函数的返回值是采样指纹，**不是**全量摘要，勿用于去重。
/// 对 ≤8MiB 的文件头尾采样恰好覆盖全文件，此时结果等价整文件摘要。
pub fn plan_fingerprint_with_checkpoint(
    path: &Path,
    mut checkpoint: impl FnMut() -> AppResult<()>,
) -> AppResult<String> {
    checkpoint()?;
    let mut file = File::open(path)?;
    plan_fingerprint_file_with_checkpoint(&mut file, &mut checkpoint)
}

/// 基于已打开的文件句柄计算计划指纹，供需要绑定同一文件对象（identity/授权）的路径复用。
pub fn plan_fingerprint_file_with_checkpoint(
    file: &mut File,
    mut checkpoint: impl FnMut() -> AppResult<()>,
) -> AppResult<String> {
    checkpoint()?;
    let len = file.metadata()?.len();
    let mut hasher = Sha256::new();
    hasher.update(len.to_le_bytes());
    let head_len = len.min(PLAN_FINGERPRINT_SAMPLE_BYTES);
    file.seek(SeekFrom::Start(0))?;
    {
        let mut head = (&mut *file).take(head_len);
        update_hasher_from_reader(&mut head, &mut hasher, &mut checkpoint)?;
    }
    if len > PLAN_FINGERPRINT_SAMPLE_BYTES {
        let tail_len = (len - PLAN_FINGERPRINT_SAMPLE_BYTES).min(PLAN_FINGERPRINT_SAMPLE_BYTES);
        file.seek(SeekFrom::Start(len - tail_len))?;
        let mut tail = (&mut *file).take(tail_len);
        update_hasher_from_reader(&mut tail, &mut hasher, &mut checkpoint)?;
    }
    Ok(hex_digest(hasher.finalize()))
}

/// 执行期**单次顺序读取**源文件，同时得到：
/// - **完整 sha256**（入库去重、落库完整性、intent 绑定，绝不可替换为采样指纹）；
/// - **计划指纹**（prepare→execute 的 plan 变更检测，与 `plan_fingerprint_with_checkpoint`
///   完全同序同字节：长度前缀 + 头 `PLAN_FINGERPRINT_SAMPLE_BYTES` + 尾同长度采样）。
///
/// IMP-07：旧实现先整读一遍算全量摘要、再 `seek` 到头尾各读一次算指纹（同一源文件读两遍）。
/// 这里合并成一次顺序流：全量 hasher 与指纹 hasher 同时喂同一批字节，指纹的尾部采样用
/// 滑动窗口缓存最后 `tail_len` 字节，读到 EOF 后再补喂，从而与旧指纹**逐字节等价**，
/// 文件读取量从「全量 + 头尾」降为「全量一次」。
pub fn sha256_full_and_plan_fingerprint_with_checkpoint(
    path: &Path,
    mut checkpoint: impl FnMut() -> AppResult<()>,
) -> AppResult<(String, String)> {
    checkpoint()?;
    let mut reader = BufReader::new(File::open(path)?);
    let len = reader.get_ref().metadata()?.len();
    let sample = PLAN_FINGERPRINT_SAMPLE_BYTES;
    let head_len = len.min(sample);
    let tail_len = if len > sample {
        (len - sample).min(sample)
    } else {
        0
    };
    let tail_start = len - tail_len;

    let mut full = Sha256::new();
    let mut fingerprint = Sha256::new();
    fingerprint.update(len.to_le_bytes());

    let mut buf = vec![0u8; 1024 * 1024];
    let mut pos: u64 = 0;
    // 仅保留文件最后 tail_len 字节的滑动窗口（≤4MiB），用于尾部采样。
    let mut tail_window: std::collections::VecDeque<u8> =
        std::collections::VecDeque::with_capacity(tail_len as usize);
    loop {
        checkpoint()?;
        let n = reader.read(&mut buf)?;
        if n == 0 {
            break;
        }
        let chunk = &buf[..n];
        full.update(chunk);
        if pos < head_len {
            let take = ((head_len - pos) as usize).min(n);
            fingerprint.update(&chunk[..take]);
        }
        if tail_len > 0 && pos + n as u64 > tail_start {
            let from = if pos >= tail_start {
                0
            } else {
                (tail_start - pos) as usize
            };
            for &byte in &chunk[from..] {
                if tail_window.len() as u64 >= tail_len {
                    tail_window.pop_front();
                }
                tail_window.push_back(byte);
            }
        }
        pos += n as u64;
    }
    if tail_len > 0 {
        let tail_bytes: Vec<u8> = tail_window.into_iter().collect();
        fingerprint.update(&tail_bytes);
    }
    Ok((
        hex_digest(full.finalize()),
        hex_digest(fingerprint.finalize()),
    ))
}

#[cfg(test)]
thread_local! {
    static AFTER_HASH_CHUNK: std::cell::RefCell<Option<Box<dyn FnMut()>>> = const { std::cell::RefCell::new(None) };
}

/// Deterministic fault seam for revocation/cancellation during a real file read.
#[cfg(test)]
pub(crate) fn with_hash_chunk_hook<T>(hook: impl FnMut() + 'static, body: impl FnOnce() -> T) -> T {
    struct Reset;
    impl Drop for Reset {
        fn drop(&mut self) {
            AFTER_HASH_CHUNK.with(|hook| *hook.borrow_mut() = None);
        }
    }
    AFTER_HASH_CHUNK.with(|slot| {
        assert!(slot.borrow().is_none());
        *slot.borrow_mut() = Some(Box::new(hook));
    });
    let _reset = Reset;
    body()
}

/// 流式计算文件 sha256，返回前 16 字节 hex（32 字符）
pub fn sha256_16(path: &Path) -> AppResult<String> {
    Ok(sha256_full(path)?[..32].to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::contracts::agent::AgentErrorCode;
    use crate::error::AppError;
    use std::cell::Cell;
    use std::io::Cursor;

    #[test]
    fn checkpoint_stops_before_reading_the_next_hash_chunk() {
        for code in [
            AgentErrorCode::Cancelled,
            AgentErrorCode::GrantRevoked,
            AgentErrorCode::LibraryChanged,
        ] {
            let mut reader = Cursor::new(vec![42u8; 3 * 1024 * 1024]);
            let calls = Cell::new(0);
            let error = sha256_reader_with_checkpoint(&mut reader, || {
                calls.set(calls.get() + 1);
                if calls.get() == 2 {
                    return Err(AppError::from(code));
                }
                Ok(())
            })
            .unwrap_err();
            assert_eq!(error.code(), AppError::from(code).code());
            assert_eq!(reader.position(), 1024 * 1024);
        }
    }

    /// IMP-07：单遍同时算全量摘要与计划指纹，必须在任意文件大小下与两次独立读取
    ///（`sha256_full` + `plan_fingerprint_with_checkpoint`）的结果逐字节相等，
    /// 否则 prepare 阶段写入的指纹会在执行期被误判为 PLAN_CHANGED。
    #[test]
    fn combined_hash_matches_individual_passes_for_various_sizes() {
        let sizes: [usize; 8] = [
            0,
            1,
            100,
            3 * 1024 * 1024,
            4 * 1024 * 1024,
            5 * 1024 * 1024 + 7,
            8 * 1024 * 1024,
            9 * 1024 * 1024 + 13,
        ];
        for size in sizes {
            let dir = tempfile::tempdir().unwrap();
            let path = dir.path().join("f.bin");
            let mut data = vec![0u8; size];
            for (i, byte) in data.iter_mut().enumerate() {
                *byte = (i.wrapping_mul(31) ^ (i >> 8)) as u8;
            }
            std::fs::write(&path, &data).unwrap();
            let full = sha256_full(&path).unwrap();
            let fingerprint = plan_fingerprint_with_checkpoint(&path, || Ok(())).unwrap();
            let (combined_full, combined_fingerprint) =
                sha256_full_and_plan_fingerprint_with_checkpoint(&path, || Ok(())).unwrap();
            assert_eq!(full, combined_full, "full digest mismatch at size {size}");
            assert_eq!(
                fingerprint, combined_fingerprint,
                "fingerprint mismatch at size {size}"
            );
        }
    }

    /// IMP-07 实测：同一大文件，旧「整读一遍 + 再头尾采样」vs 新「单遍顺序读」的吞吐对比。
    /// 手动运行：`cargo test --lib -- --ignored --nocapture perf_single_pass_hash`
    #[test]
    #[ignore = "perf probe: run manually with --ignored --nocapture"]
    fn perf_single_pass_hash_faster_than_two_pass() {
        use std::io::Write;
        use std::time::Instant;
        let size: usize = 128 * 1024 * 1024;
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("big.bin");
        {
            let mut f = std::fs::File::create(&path).unwrap();
            let chunk = vec![0xA5u8; 4 * 1024 * 1024];
            for _ in 0..(size / chunk.len()) {
                f.write_all(&chunk).unwrap();
            }
            f.flush().unwrap();
        }
        // 预热：让两次测量都命中页缓存，避免把首次磁盘读算到某一方头上。
        let _ = sha256_full(&path).unwrap();

        let t0 = Instant::now();
        let full = sha256_full(&path).unwrap();
        let fp = plan_fingerprint_with_checkpoint(&path, || Ok(())).unwrap();
        let two = t0.elapsed();

        let t1 = Instant::now();
        let (full2, fp2) =
            sha256_full_and_plan_fingerprint_with_checkpoint(&path, || Ok(())).unwrap();
        let one = t1.elapsed();

        assert_eq!(full, full2);
        assert_eq!(fp, fp2);
        let mib = size as f64 / 1024.0 / 1024.0;
        println!(
            "two-pass {:?} ({:.1} MiB/s) | single-pass {:?} ({:.1} MiB/s) | speedup {:.2}x",
            two,
            mib / two.as_secs_f64(),
            one,
            mib / one.as_secs_f64(),
            two.as_secs_f64() / one.as_secs_f64(),
        );
        // 说明：单遍与旧两遍的 CPU 哈希量相同（全量 + 头尾采样），单遍只是把「全量读 + 头尾读」
        // 合并为一次顺序读，少了读盘字节；热页缓存下墙钟可能接近持平甚至略慢（滑动窗口开销）。
        // 因此这里只记录数据、不对墙钟做加速断言；冷存储/HDD 场景收益更明显。
        let _ = (one, two);
    }
}
