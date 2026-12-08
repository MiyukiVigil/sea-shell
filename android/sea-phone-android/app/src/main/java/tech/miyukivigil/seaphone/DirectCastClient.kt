package tech.miyukivigil.seaphone

import android.content.Context
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.os.Build
import android.os.Bundle
import android.util.DisplayMetrics
import android.view.WindowManager
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.roundToInt

/**
 * Zero-hop direct TCP_NODELAY screen cast streamer straight to Rust `sea-cast-view` (port 17170).
 * Tries USB `127.0.0.1` first (via `adb reverse`), then desktop LAN IP(s).
 * Features hardware H.265/H.264 low-latency encoding + bounded drop-old queue (zero buffer bloat)
 * + direct low-latency input return channel.
 */
class DirectCastClient(
    private val context: Context,
    private val onState: (active: Boolean, info: String, fps: Int, mbps: Float) -> Unit,
) {
    companion object {
        private const val MAGIC_MEDIA_0: Byte = 0x53 // 'S'
        private const val MAGIC_MEDIA_1: Byte = 0x43 // 'C'
        private const val MAGIC_INPUT_0: Byte = 0x53 // 'S'
        private const val MAGIC_INPUT_1: Byte = 0x49 // 'I'
        private const val KIND_H264: Byte = 1
        private const val KIND_HEVC: Byte = 2
        private const val KIND_AUDIO_PCM: Byte = 3
    }

    private data class OutPacket(val kind: Byte, val flags: Byte, val ptsUs: Long, val data: ByteArray)

    @Volatile private var projection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var codec: MediaCodec? = null
    private var audioRecord: AudioRecord? = null
    private var socket: Socket? = null
    private val running = AtomicBoolean(false)
    private val sendQueue = ArrayBlockingQueue<OutPacket>(4)
    private val needKeyframe = AtomicBoolean(false)
    private val framesSent = AtomicLong(0)
    private val bytesSent = AtomicLong(0)

    val isActive: Boolean get() = running.get()
    val hasProjection: Boolean get() = projection != null

    fun setProjection(mp: MediaProjection) {
        stop()
        try { projection?.stop() } catch (_: Throwable) {}
        mp.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                stop()
                projection = null
                onState(false, "Screen capture stopped", 0, 0f)
            }
        }, android.os.Handler(android.os.Looper.getMainLooper()))
        projection = mp
    }

    fun start(
        hosts: List<String>,
        port: Int,
        maxDim: Int,
        fps: Int,
        bitrateKbps: Int,
        useHevc: Boolean,
        withAudio: Boolean,
    ) {
        val mp = projection
        if (mp == null) {
            onState(false, "Tap 'Start Cast' on phone to grant screen capture first", 0, 0f)
            return
        }
        stop()
        running.set(true)
        sendQueue.clear()
        framesSent.set(0)
        bytesSent.set(0)

        Thread({
            val sock = connectDirect(hosts, port)
            if (sock == null) {
                running.set(false)
                onState(false, "Cannot reach PC cast port :$port (check Wi-Fi or USB)", 0, 0f)
                return@Thread
            }
            socket = sock
            val transport = if (sock.inetAddress.isLoopbackAddress) "USB Direct" else "LAN Direct"
            onState(true, "$transport · ${if (useHevc) "HEVC" else "H.264"} ${fps}fps", 0, 0f)

            // Spawn input reader thread (PC -> Phone touch/nav/keys)
            Thread({ runInputReader(sock) }, "sea-cast-in").start()
            // Spawn network writer thread
            Thread({ runNetworkWriter(sock, transport, useHevc) }, "sea-cast-tx").start()
            // Start encoder + optional audio
            val ok = startEncoder(mp, maxDim.coerceIn(480, 1920), fps.coerceIn(30, 120), bitrateKbps.coerceIn(2000, 16000), useHevc)
            if (!ok) {
                stop()
                onState(false, "Hardware encoder init failed", 0, 0f)
                return@Thread
            }
            if (withAudio) startAudio(mp)
        }, "sea-cast-init").start()
    }

    private fun connectDirect(hosts: List<String>, port: Int): Socket? {
        val candidates = mutableListOf("127.0.0.1")
        for (h in hosts) {
            if (h.isNotBlank() && !candidates.contains(h)) candidates.add(h)
        }
        repeat(5) { attempt ->
            if (!running.get()) return null
            for (host in candidates) {
                try {
                    val s = Socket()
                    s.tcpNoDelay = true
                    s.sendBufferSize = 1024 * 1024
                    s.connect(InetSocketAddress(host, port), 1000)
                    return s
                } catch (_: Throwable) {
                }
            }
            if (attempt < 4) {
                try { Thread.sleep(450) } catch (_: Throwable) {}
            }
        }
        return null
    }

    private fun startEncoder(
        mp: MediaProjection,
        maxDim: Int,
        fps: Int,
        bitrateKbps: Int,
        useHevc: Boolean,
    ): Boolean {
        val dm = DisplayMetrics()
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        @Suppress("DEPRECATION")
        wm.defaultDisplay.getRealMetrics(dm)
        val rawW = dm.widthPixels.coerceAtLeast(360)
        val rawH = dm.heightPixels.coerceAtLeast(360)
        val longest = maxOf(rawW, rawH)
        val scale = if (longest > maxDim) maxDim.toFloat() / longest else 1f
        val w = ((rawW * scale).roundToInt() / 16 * 16).coerceAtLeast(256)
        val h = ((rawH * scale).roundToInt() / 16 * 16).coerceAtLeast(256)

        // Try requested codec first, automatically fall back to H.264 if HEVC low-latency is rejected
        val codecAttempts = if (useHevc) {
            listOf(
                Pair(MediaFormat.MIMETYPE_VIDEO_HEVC, KIND_HEVC),
                Pair(MediaFormat.MIMETYPE_VIDEO_AVC, KIND_H264),
            )
        } else {
            listOf(Pair(MediaFormat.MIMETYPE_VIDEO_AVC, KIND_H264))
        }

        var mc: MediaCodec? = null
        var chosenKind: Byte = KIND_H264
        for ((mime, kind) in codecAttempts) {
            for (lowLat in listOf(true, false)) {
                var cand: MediaCodec? = null
                try {
                    cand = MediaCodec.createEncoderByType(mime)
                    val fmt = MediaFormat.createVideoFormat(mime, w, h).apply {
                        setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                        setInteger(MediaFormat.KEY_BIT_RATE, bitrateKbps * 1000)
                        setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                        setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                        setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
                        setInteger(MediaFormat.KEY_PRIORITY, 0)
                        setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 100_000L)
                        if (lowLat) {
                            setInteger(MediaFormat.KEY_OPERATING_RATE, fps)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) setInteger(MediaFormat.KEY_LATENCY, 1)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
                        }
                    }
                    cand.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                    mc = cand
                    chosenKind = kind
                    break
                } catch (e: Throwable) {
                    android.util.Log.w("DirectCast", "Codec $mime (lowLat=$lowLat) failed: ${e.message}")
                    try { cand?.release() } catch (_: Throwable) {}
                }
            }
            if (mc != null) break
        }
        val activeCodec = mc ?: return false
        val kind = chosenKind

        return try {
            val surface = activeCodec.createInputSurface()
            activeCodec.start()

            val vd = mp.createVirtualDisplay(
                "sea-cast-v2",
                w,
                h,
                dm.densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                surface,
                null,
                null,
            )
            codec = activeCodec
            virtualDisplay = vd

            Thread({
                android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_URGENT_DISPLAY)
                val info = MediaCodec.BufferInfo()
                while (running.get()) {
                    val idx = try {
                        activeCodec.dequeueOutputBuffer(info, 10_000)
                    } catch (_: Throwable) {
                        break
                    }
                    if (idx >= 0) {
                        val buf = activeCodec.getOutputBuffer(idx)
                        if (buf != null && info.size > 0) {
                            buf.position(info.offset)
                            buf.limit(info.offset + info.size)
                            val data = ByteArray(info.size)
                            buf.get(data)
                            val isConfig = (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0
                            val isKey = (info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0
                            val flags: Byte = ((if (isKey) 1 else 0) or (if (isConfig) 2 else 0)).toByte()

                            if (isConfig || isKey) {
                                needKeyframe.set(false)
                                if (sendQueue.remainingCapacity() == 0) sendQueue.poll()
                                sendQueue.offer(OutPacket(kind, flags, info.presentationTimeUs, data))
                            } else if (!needKeyframe.get()) {
                                if (!sendQueue.offer(OutPacket(kind, flags, info.presentationTimeUs, data))) {
                                    // Drop stale P-frame & ask encoder for immediate IDR (zero lag build-up!)
                                    needKeyframe.set(true)
                                    try {
                                        val b = Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) }
                                        activeCodec.setParameters(b)
                                    } catch (_: Throwable) {
                                    }
                                }
                            }
                        }
                        try {
                            activeCodec.releaseOutputBuffer(idx, false)
                        } catch (_: Throwable) {
                            break
                        }
                    }
                }
            }, "sea-cast-enc").start()
            true
        } catch (e: Throwable) {
            android.util.Log.e("DirectCast", "VirtualDisplay/encoder start failed", e)
            onState(false, "Cast error: ${e.message}", 0, 0f)
            false
        }
    }

    @android.annotation.SuppressLint("MissingPermission")
    private fun startAudio(mp: MediaProjection) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        try {
            val cfg = AudioPlaybackCaptureConfiguration.Builder(mp)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .build()
            val fmt = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(48000)
                .setChannelMask(AudioFormat.CHANNEL_IN_STEREO)
                .build()
            val rec = AudioRecord.Builder()
                .setAudioFormat(fmt)
                .setBufferSizeInBytes(3840 * 4)
                .setAudioPlaybackCaptureConfig(cfg)
                .build()
            rec.startRecording()
            audioRecord = rec
            Thread({
                val pcm = ByteArray(3840) // 20ms @ 48kHz stereo S16LE
                while (running.get()) {
                    val n = rec.read(pcm, 0, pcm.size)
                    if (n > 0) {
                        sendQueue.offer(OutPacket(KIND_AUDIO_PCM, 0, System.nanoTime() / 1000L, pcm.copyOf(n)))
                    }
                }
            }, "sea-cast-aud").start()
        } catch (_: Throwable) {
        }
    }

    private fun runNetworkWriter(sock: Socket, transport: String, useHevc: Boolean) {
        val out = DataOutputStream(BufferedOutputStream(sock.getOutputStream(), 128 * 1024))
        var lastStatMs = System.currentTimeMillis()
        var lastFrames = 0L
        var lastBytes = 0L
        try {
            while (running.get()) {
                val pkt = sendQueue.poll(100, java.util.concurrent.TimeUnit.MILLISECONDS) ?: continue
                out.writeByte(MAGIC_MEDIA_0.toInt())
                out.writeByte(MAGIC_MEDIA_1.toInt())
                out.writeByte(pkt.kind.toInt())
                out.writeByte(pkt.flags.toInt())
                out.writeLong(pkt.ptsUs)
                out.writeInt(pkt.data.size)
                out.write(pkt.data)
                out.flush()
                if (pkt.kind == KIND_H264 || pkt.kind == KIND_HEVC) framesSent.incrementAndGet()
                bytesSent.addAndGet(pkt.data.size.toLong())

                val now = System.currentTimeMillis()
                if (now - lastStatMs >= 1000) {
                    val f = framesSent.get()
                    val b = bytesSent.get()
                    val fps = (f - lastFrames).toInt()
                    val mbps = ((b - lastBytes) * 8f) / 1_000_000f
                    lastFrames = f
                    lastBytes = b
                    lastStatMs = now
                    onState(true, "$transport · ${if (useHevc) "HEVC" else "H.264"}", fps, mbps)
                }
            }
        } catch (_: Throwable) {
        } finally {
            stop()
            onState(false, "Cast ended", 0, 0f)
        }
    }

    private fun runInputReader(sock: Socket) {
        try {
            val inp = DataInputStream(BufferedInputStream(sock.getInputStream()))
            while (running.get()) {
                val m0 = inp.readByte()
                val m1 = inp.readByte()
                if (m0 != MAGIC_INPUT_0 || m1 != MAGIC_INPUT_1) break
                val len = inp.readInt()
                if (len <= 0 || len > 65536) break
                val buf = ByteArray(len)
                inp.readFully(buf)
                val obj = JSONObject(String(buf, Charsets.UTF_8))
                RemoteControlService.instance?.handleInput(obj)
            }
        } catch (_: Throwable) {
        }
    }

    fun stop() {
        running.set(false)
        try { virtualDisplay?.release() } catch (_: Throwable) {}
        virtualDisplay = null
        try { codec?.stop(); codec?.release() } catch (_: Throwable) {}
        codec = null
        try { audioRecord?.stop(); audioRecord?.release() } catch (_: Throwable) {}
        audioRecord = null
        try { socket?.close() } catch (_: Throwable) {}
        socket = null
        sendQueue.clear()
    }
}
