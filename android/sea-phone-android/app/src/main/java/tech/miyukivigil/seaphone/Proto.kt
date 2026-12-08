package tech.miyukivigil.seaphone

import org.json.JSONObject
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.nio.ByteBuffer

object Proto {
    const val DEFAULT_PORT = 17160
    const val PROTOCOL_VERSION = 1
    const val MAX_FRAME_LEN = 16 * 1024 * 1024

    const val CH_CONTROL: Byte = 0x01
    const val CH_VIDEO: Byte = 0x02
    const val CH_AUDIO: Byte = 0x03
    const val CH_FILE: Byte = 0x04

    const val VIDEO_FLAG_KEYFRAME: Byte = 0x01
    const val VIDEO_FLAG_CONFIG: Byte = 0x02

    data class Frame(val channel: Byte, val payload: ByteArray)

    fun readFrame(input: DataInputStream): Frame {
        val ch = input.readByte()
        val len = input.readInt()
        if (len < 0 || len > MAX_FRAME_LEN) {
            throw IOException("Invalid frame length: $len")
        }
        val buf = ByteArray(len)
        if (len > 0) input.readFully(buf)
        return Frame(ch, buf)
    }

    fun writeFrame(output: DataOutputStream, channel: Byte, payload: ByteArray) {
        synchronized(output) {
            output.writeByte(channel.toInt())
            output.writeInt(payload.size)
            if (payload.isNotEmpty()) output.write(payload)
            output.flush()
        }
    }

    fun writeControl(output: DataOutputStream, json: JSONObject) {
        writeFrame(output, CH_CONTROL, json.toString().toByteArray(Charsets.UTF_8))
    }

    fun encodeVideo(ptsUs: Long, flags: Byte, nal: ByteArray): ByteArray {
        val buf = ByteBuffer.allocate(9 + nal.size)
        buf.putLong(ptsUs)
        buf.put(flags)
        buf.put(nal)
        return buf.array()
    }

    fun encodeAudio(ptsUs: Long, pcm: ByteArray): ByteArray {
        val buf = ByteBuffer.allocate(8 + pcm.size)
        buf.putLong(ptsUs)
        buf.put(pcm)
        return buf.array()
    }

    fun encodeFileChunk(transferId: ByteArray, data: ByteArray, len: Int): ByteArray {
        val out = ByteArray(16 + len)
        System.arraycopy(transferId, 0, out, 0, 16)
        System.arraycopy(data, 0, out, 16, len)
        return out
    }

    fun hexToBytes(hex: String): ByteArray {
        val clean = hex.trim()
        val out = ByteArray(clean.length / 2)
        for (i in out.indices) {
            out[i] = clean.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
        return out
    }

    fun bytesToHex(bytes: ByteArray): String =
        bytes.joinToString("") { "%02x".format(it) }
}
