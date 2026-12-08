use std::io;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncWrite, AsyncWriteExt};

/// Wire framing: `[1B channel][4B big-endian length][payload]`
/// Maximum single frame size: 16 MiB (plenty for keyframes & file chunks).
pub const MAX_FRAME_LEN: usize = 16 * 1024 * 1024;

#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Channel {
    Control = 0x01,
    Video = 0x02,
    Audio = 0x03,
    File = 0x04,
}

impl TryFrom<u8> for Channel {
    type Error = io::Error;
    fn try_from(v: u8) -> Result<Self, Self::Error> {
        match v {
            0x01 => Ok(Channel::Control),
            0x02 => Ok(Channel::Video),
            0x03 => Ok(Channel::Audio),
            0x04 => Ok(Channel::File),
            other => Err(io::Error::new(
                io::ErrorKind::InvalidData,
                format!("unknown channel byte: 0x{other:02x}"),
            )),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Frame {
    pub channel: Channel,
    pub payload: Vec<u8>,
}

/// Video frame payload layout inside `Channel::Video`:
/// `[8B big-endian pts_us][1B flags (bit0=keyframe, bit1=codec_config)][H.264 Annex-B bytes]`
pub const VIDEO_FLAG_KEYFRAME: u8 = 0x01;
pub const VIDEO_FLAG_CONFIG: u8 = 0x02;

pub fn encode_video_payload(pts_us: u64, flags: u8, nal_data: &[u8]) -> Vec<u8> {
    let mut buf = Vec::with_capacity(9 + nal_data.len());
    buf.extend_from_slice(&pts_us.to_be_bytes());
    buf.push(flags);
    buf.extend_from_slice(nal_data);
    buf
}

pub fn decode_video_payload(payload: &[u8]) -> Option<(u64, u8, &[u8])> {
    if payload.len() < 9 {
        return None;
    }
    let pts = u64::from_be_bytes(payload[0..8].try_into().ok()?);
    let flags = payload[8];
    Some((pts, flags, &payload[9..]))
}

/// Audio frame payload layout inside `Channel::Audio`:
/// `[8B big-endian pts_us][Opus or PCM bytes]`
pub fn encode_audio_payload(pts_us: u64, data: &[u8]) -> Vec<u8> {
    let mut buf = Vec::with_capacity(8 + data.len());
    buf.extend_from_slice(&pts_us.to_be_bytes());
    buf.extend_from_slice(data);
    buf
}

pub fn decode_audio_payload(payload: &[u8]) -> Option<(u64, &[u8])> {
    if payload.len() < 8 {
        return None;
    }
    let pts = u64::from_be_bytes(payload[0..8].try_into().ok()?);
    Some((pts, &payload[8..]))
}

/// File chunk payload layout inside `Channel::File`:
/// `[16B transfer_id utf8/ascii padded or raw 16B UUID][chunk bytes]`
pub fn encode_file_chunk(transfer_id: [u8; 16], chunk: &[u8]) -> Vec<u8> {
    let mut buf = Vec::with_capacity(16 + chunk.len());
    buf.extend_from_slice(&transfer_id);
    buf.extend_from_slice(chunk);
    buf
}

pub fn decode_file_chunk(payload: &[u8]) -> Option<([u8; 16], &[u8])> {
    if payload.len() < 16 {
        return None;
    }
    let id: [u8; 16] = payload[0..16].try_into().ok()?;
    Some((id, &payload[16..]))
}

pub async fn write_frame<W: AsyncWrite + Unpin>(
    w: &mut W,
    channel: Channel,
    payload: &[u8],
) -> io::Result<()> {
    if payload.len() > MAX_FRAME_LEN {
        return Err(io::Error::new(
            io::ErrorKind::InvalidInput,
            format!("frame too large: {} bytes", payload.len()),
        ));
    }
    let mut hdr = [0u8; 5];
    hdr[0] = channel as u8;
    hdr[1..5].copy_from_slice(&(payload.len() as u32).to_be_bytes());
    w.write_all(&hdr).await?;
    if !payload.is_empty() {
        w.write_all(payload).await?;
    }
    w.flush().await
}

pub async fn read_frame<R: AsyncRead + Unpin>(r: &mut R) -> io::Result<Frame> {
    let mut hdr = [0u8; 5];
    r.read_exact(&mut hdr).await?;
    let channel = Channel::try_from(hdr[0])?;
    let len = u32::from_be_bytes([hdr[1], hdr[2], hdr[3], hdr[4]]) as usize;
    if len > MAX_FRAME_LEN {
        return Err(io::Error::new(
            io::ErrorKind::InvalidData,
            format!("incoming frame exceeds limit: {len} bytes"),
        ));
    }
    let mut payload = vec![0u8; len];
    if len > 0 {
        r.read_exact(&mut payload).await?;
    }
    Ok(Frame { channel, payload })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn roundtrip_frames() {
        let (mut a, mut b) = tokio::io::duplex(4096);
        let vid = encode_video_payload(123456, VIDEO_FLAG_KEYFRAME, b"\x00\x00\x00\x01\x65abc");
        write_frame(&mut a, Channel::Video, &vid).await.unwrap();
        let f = read_frame(&mut b).await.unwrap();
        assert_eq!(f.channel, Channel::Video);
        let (pts, flags, data) = decode_video_payload(&f.payload).unwrap();
        assert_eq!(pts, 123456);
        assert_eq!(flags, VIDEO_FLAG_KEYFRAME);
        assert_eq!(data, b"\x00\x00\x00\x01\x65abc");
    }
}
