use crate::frb_generated::StreamSink;
use rusqlite::Connection;

/// Expected bundled SQLite version (rusqlite 0.31 -> libsqlite3-sys 0.28, SQLite 3.45.0).
const EXPECTED_SQLITE_VERSION: &str = "3.45.0";
/// Expected libheif version from the pinned HEIF manifest.
const EXPECTED_LIBHEIF_VERSION: &str = "1.23.1";

#[derive(Debug, Clone)]
pub struct SqliteProbe {
    pub engine_version: String,
    pub sqlite_version: String,
    pub schema_version: i64,
    pub roundtrip_value: String,
}

#[derive(Debug, Clone)]
pub struct HeifProbe {
    pub libheif_version: String,
    pub width: u32,
    pub height: u32,
    pub encoded_bytes: usize,
    pub decoded_bytes: usize,
    pub non_empty_pixels: usize,
    pub checksum: u64,
}

#[derive(Debug, Clone)]
pub struct Frame {
    pub index: u32,
    pub payload: String,
    pub checksum: u64,
}

fn frame_checksum(payload: &str) -> u64 {
    payload
        .as_bytes()
        .iter()
        .fold(1469598103934665603u64, |acc, byte| {
            (acc ^ u64::from(*byte)).wrapping_mul(1099511628211)
        })
}

/// Opens an in-memory SQLite database through rusqlite, writes/reads a row and
/// asserts the compiled SQLite version matches the pinned expectation.
pub fn probe_sqlite() -> Result<SqliteProbe, String> {
    let connection = Connection::open_in_memory().map_err(|e| format!("open sqlite failed: {e}"))?;
    let sqlite_version: String = connection
        .query_row("select sqlite_version()", [], |row| row.get(0))
        .map_err(|e| format!("query sqlite_version failed: {e}"))?;
    let engine_version = rusqlite::version().to_string();
    if sqlite_version != EXPECTED_SQLITE_VERSION || engine_version != EXPECTED_SQLITE_VERSION {
        return Err(format!(
            "unexpected sqlite version: sql={sqlite_version} engine={engine_version} expected={EXPECTED_SQLITE_VERSION}"
        ));
    }

    connection
        .execute_batch(
            "create table probe_items(id integer primary key, name text not null);
             pragma user_version = 42;",
        )
        .map_err(|e| format!("schema init failed: {e}"))?;
    connection
        .execute("insert into probe_items(name) values (?1)", ["茶馆-SQLite"])
        .map_err(|e| format!("insert failed: {e}"))?;
    let roundtrip_value: String = connection
        .query_row("select name from probe_items where id = 1", [], |row| row.get(0))
        .map_err(|e| format!("select failed: {e}"))?;
    let schema_version: i64 = connection
        .query_row("pragma user_version", [], |row| row.get(0))
        .map_err(|e| format!("pragma user_version failed: {e}"))?;
    if roundtrip_value != "茶馆-SQLite" || schema_version != 42 {
        return Err(format!(
            "sqlite roundtrip mismatch: value={roundtrip_value} schema_version={schema_version}"
        ));
    }

    Ok(SqliteProbe {
        engine_version,
        sqlite_version,
        schema_version,
        roundtrip_value,
    })
}

/// Encodes a synthetic gradient to HEIC through heif-rs (statically linked
/// libheif + x265) and decodes it back through libde265, asserting the decoded
/// pixels are non-empty.
pub fn probe_heif() -> Result<HeifProbe, String> {
    let libheif_version = heif::libheif_version();
    if libheif_version != EXPECTED_LIBHEIF_VERSION {
        return Err(format!(
            "unexpected libheif version: {libheif_version} expected={EXPECTED_LIBHEIF_VERSION}"
        ));
    }

    let (width, height) = (128u32, 96u32);
    let mut source = image::RgbaImage::new(width, height);
    for y in 0..height {
        for x in 0..width {
            let r = (x * 255 / (width - 1)) as u8;
            let g = (y * 255 / (height - 1)) as u8;
            let b = ((x + y) * 255 / (width + height - 2)) as u8;
            source.put_pixel(x, y, image::Rgba([r, g, b, 255]));
        }
    }

    let encoded = heif::encode_buffer(&source).map_err(|e| format!("heif encode failed: {e}"))?;
    if encoded.is_empty() {
        return Err("heif encode produced empty bytes".to_string());
    }
    let decoded = heif::decode(&encoded).map_err(|e| format!("heif decode failed: {e}"))?;
    let (decoded_width, decoded_height) = (decoded.width(), decoded.height());
    if decoded_width != width || decoded_height != height {
        return Err(format!(
            "heif decoded dimensions mismatch: {decoded_width}x{decoded_height} expected {width}x{height}"
        ));
    }
    let rgba = decoded.to_rgba8();
    let non_empty_pixels = rgba
        .pixels()
        .filter(|pixel| pixel.0[0] != 0 || pixel.0[1] != 0 || pixel.0[2] != 0 || pixel.0[3] != 0)
        .count();
    if non_empty_pixels == 0 {
        return Err("heif decoded image is entirely empty".to_string());
    }
    let checksum = rgba
        .as_raw()
        .iter()
        .fold(1469598103934665603u64, |acc, byte| {
            (acc ^ u64::from(*byte)).wrapping_mul(1099511628211)
        });

    Ok(HeifProbe {
        libheif_version,
        width: decoded_width,
        height: decoded_height,
        encoded_bytes: encoded.len(),
        decoded_bytes: rgba.as_raw().len(),
        non_empty_pixels,
        checksum,
    })
}

/// Always returns `Err` to prove flutter_rust_bridge 2.13.0 maps a Rust
/// `Result::Err(String)` branch into a Dart exception with the message intact.
pub fn probe_err(message: String) -> Result<String, String> {
    Err(format!("SPIKE_EXPECTED_ERR: {message}"))
}

/// Emits `count` sequentially numbered frames through the FRB `StreamSink`.
/// The function returns only after every `add` succeeded; Dart asserts that
/// all frames arrived in order with intact payload and checksum.
pub fn stream_frames(count: u32, sink: StreamSink<Frame>) -> Result<(), String> {
    let total = count.clamp(1, 100_000);
    for index in 0..total {
        let payload = format!("frame-{index:04}-茶馆");
        let frame = Frame {
            index,
            checksum: frame_checksum(&payload),
            payload,
        };
        sink.add(frame)
            .map_err(|e| format!("stream sink add failed at frame {index}: {e:?}"))?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sqlite_and_heif_probes_pass() {
        let sqlite = probe_sqlite().expect("sqlite probe");
        assert_eq!(sqlite.sqlite_version, EXPECTED_SQLITE_VERSION);
        let heif = probe_heif().expect("heif probe");
        assert_eq!(heif.width, 128);
        assert!(heif.non_empty_pixels > 0);
    }

    #[test]
    fn frame_checksum_is_stable() {
        assert_eq!(frame_checksum("frame-0000-茶馆"), frame_checksum("frame-0000-茶馆"));
        assert_ne!(frame_checksum("a"), frame_checksum("b"));
    }

    #[test]
    fn probe_err_returns_expected_message() {
        let error = probe_err("boom".to_string()).expect_err("probe_err must return Err");
        assert!(error.contains("SPIKE_EXPECTED_ERR: boom"));
    }
}
