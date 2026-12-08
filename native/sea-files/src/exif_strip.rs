//! Lossless pure-Rust EXIF / GPS / text metadata stripper for JPEG and PNG files.
use std::fs;
use std::path::Path;

pub fn is_supported(path: &Path) -> bool {
    matches!(
        path.extension().and_then(|e| e.to_str()).map(|s| s.to_ascii_lowercase()).as_deref(),
        Some("jpg" | "jpeg" | "png")
    )
}

/// Strip JPEG APP1..APP15 (except APP0/JFIF and APP2/ICC_PROFILE) and COM segments losslessly.
pub fn strip_jpeg(data: &[u8]) -> Result<Vec<u8>, String> {
    if data.len() < 4 || data[0] != 0xFF || data[1] != 0xD8 {
        return Err("Not a valid JPEG file".into());
    }
    let mut out = Vec::with_capacity(data.len());
    out.extend_from_slice(&data[0..2]); // SOI
    let mut i = 2;
    while i < data.len() {
        if data[i] != 0xFF {
            return Err("Malformed JPEG marker".into());
        }
        while i < data.len() && data[i] == 0xFF {
            i += 1;
        }
        if i >= data.len() {
            break;
        }
        let marker = data[i];
        i += 1;
        // Start of Scan (0xDA) -> copy rest verbatim (compressed image stream + EOI)
        if marker == 0xDA {
            out.push(0xFF);
            out.push(marker);
            out.extend_from_slice(&data[i..]);
            return Ok(out);
        }
        if marker == 0xD9 {
            out.push(0xFF);
            out.push(0xD9);
            return Ok(out);
        }
        if (0xD0..=0xD7).contains(&marker) || marker == 0x01 {
            out.push(0xFF);
            out.push(marker);
            continue;
        }
        if i + 2 > data.len() {
            return Err("Truncated JPEG segment".into());
        }
        let seg_len = u16::from_be_bytes([data[i], data[i + 1]]) as usize;
        if seg_len < 2 || i + seg_len > data.len() {
            return Err("Invalid JPEG segment length".into());
        }
        let seg = &data[i..i + seg_len];
        let keep = match marker {
            0xFE => false, // COM comment
            0xE1 => false, // APP1 (EXIF / XMP / GPS)
            0xE2 => seg.len() >= 14 && &seg[2..14] == b"ICC_PROFILE\0", // keep color profile only
            0xE3..=0xEF => false, // APP3..APP15 (IPTC, Adobe, etc.)
            _ => true,
        };
        if keep {
            out.push(0xFF);
            out.push(marker);
            out.extend_from_slice(seg);
        }
        i += seg_len;
    }
    Ok(out)
}

/// Strip PNG ancillary metadata chunks (eXIf, tEXt, zTXt, iTXt, tIME) losslessly.
pub fn strip_png(data: &[u8]) -> Result<Vec<u8>, String> {
    const SIG: &[u8; 8] = b"\x89PNG\r\n\x1a\n";
    if data.len() < 8 || &data[..8] != SIG {
        return Err("Not a valid PNG file".into());
    }
    let mut out = Vec::with_capacity(data.len());
    out.extend_from_slice(SIG);
    let mut i = 8;
    while i + 12 <= data.len() {
        let len = u32::from_be_bytes([data[i], data[i + 1], data[i + 2], data[i + 3]]) as usize;
        let kind = &data[i + 4..i + 8];
        let total = 12 + len;
        if i + total > data.len() {
            return Err("Truncated PNG chunk".into());
        }
        let drop_chunk = matches!(kind, b"eXIf" | b"tEXt" | b"zTXt" | b"iTXt" | b"tIME");
        if !drop_chunk {
            out.extend_from_slice(&data[i..i + total]);
        }
        i += total;
        if kind == b"IEND" {
            break;
        }
    }
    Ok(out)
}

/// Strip metadata in-place atomically, returning how many bytes were removed.
pub fn strip_file(path: &Path) -> Result<usize, String> {
    let raw = fs::read(path).map_err(|e| e.to_string())?;
    let ext = path.extension().and_then(|e| e.to_str()).unwrap_or("").to_ascii_lowercase();
    let cleaned = match ext.as_str() {
        "jpg" | "jpeg" => strip_jpeg(&raw)?,
        "png" => strip_png(&raw)?,
        _ => return Err("Only JPEG and PNG files are supported".into()),
    };
    let removed = raw.len().saturating_sub(cleaned.len());
    if removed > 0 {
        let tmp = path.with_extension(format!("{ext}.seastrip.tmp"));
        fs::write(&tmp, &cleaned).map_err(|e| e.to_string())?;
        fs::rename(&tmp, path).map_err(|e| {
            let _ = fs::remove_file(&tmp);
            e.to_string()
        })?;
    }
    Ok(removed)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strips_jpeg_exif_and_preserves_scan() {
        let mut jpg = vec![0xFF, 0xD8];
        // APP1 EXIF segment (length 8: 2 len bytes + 6 payload)
        jpg.extend_from_slice(&[0xFF, 0xE1, 0x00, 0x08, b'E', b'x', b'i', b'f', 0, 0]);
        // COM segment
        jpg.extend_from_slice(&[0xFF, 0xFE, 0x00, 0x05, b'h', b'i', 0]);
        // SOS + image bytes + EOI
        jpg.extend_from_slice(&[0xFF, 0xDA, 0x01, 0x02, 0x03, 0xFF, 0xD9]);
        let clean = strip_jpeg(&jpg).unwrap();
        assert_eq!(clean, vec![0xFF, 0xD8, 0xFF, 0xDA, 0x01, 0x02, 0x03, 0xFF, 0xD9]);
    }

    #[test]
    fn strips_png_text_and_exif_chunks() {
        let mut png = b"\x89PNG\r\n\x1a\n".to_vec();
        // Fake tEXt chunk (len 3 + 4 type + 3 data + 4 crc)
        png.extend_from_slice(&[0, 0, 0, 3, b't', b'E', b'X', b't', b'a', b'b', b'c', 0, 0, 0, 0]);
        // IEND chunk
        png.extend_from_slice(&[0, 0, 0, 0, b'I', b'E', b'N', b'D', 0, 0, 0, 0]);
        let clean = strip_png(&png).unwrap();
        assert_eq!(clean.len(), 8 + 12);
    }
}
