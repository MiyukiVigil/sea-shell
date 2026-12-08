package tech.miyukivigil.seaphone

import android.annotation.SuppressLint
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
import android.os.Handler
import android.os.Looper
import android.util.DisplayMetrics
import android.view.Display
import android.view.WindowManager
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.roundToInt

class ScreenShareManager(
    private val context: Context,
    private val onVideo: (ptsUs: Long, flags: Byte, nal: ByteArray) -> Unit,
    private val onAudio: (ptsUs: Long, pcm: ByteArray) -> Unit,
    private val onStatus: (active: Boolean, width: Int, height: Int, audio: Boolean, error: String?) -> Unit,
) {
    private var projection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var codec: MediaCodec? = null
    private var audioRecord: AudioRecord? = null
    private var videoThread: Thread? = null
    private var audioThread: Thread? = null
    private val running = AtomicBoolean(false)

    private val mainHandler = Handler(Looper.getMainLooper())
    private var displayListener: DisplayManager.DisplayListener? = null
    private var pendingReconfig: Runnable? = null

    @Volatile private var curMaxDim: Int = 1280
    @Volatile private var curFps: Int = 60
    @Volatile private var curBitrateKbps: Int = 8000
    @Volatile private var curWithAudio: Boolean = false
    @Volatile private var encWidth: Int = 0
    @Volatile private var encHeight: Int = 0
    @Volatile private var lastRotation: Int = -1

    val isActive: Boolean get() = running.get()
    val hasProjection: Boolean get() = projection != null

    fun setProjection(mp: MediaProjection) {
        stop()
        projection?.stop()
        mp.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                stop()
                projection = null
            }
        }, mainHandler)
        projection = mp
    }

    private fun readDisplayMetrics(): Triple<Int, Int, Pair<Int, Int>> {
        val dm = DisplayMetrics()
        val wm = context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        @Suppress("DEPRECATION")
        val disp = wm.defaultDisplay
        @Suppress("DEPRECATION")
        disp.getRealMetrics(dm)
        val rot = disp.rotation
        return Triple(
            dm.widthPixels.coerceAtLeast(360),
            dm.heightPixels.coerceAtLeast(360),
            Pair(dm.densityDpi, rot)
        )
    }

    fun start(maxDim: Int, fps: Int, bitrateKbps: Int, withAudio: Boolean) {
        val mp = projection
        if (mp == null) {
            onStatus(false, 0, 0, false, "Tap 'Allow' on Screen Mirror in the Sea Phone app first.")
            return
        }
        curMaxDim = maxDim.coerceIn(480, 1920)
        curFps = fps.coerceIn(24, 90)
        curBitrateKbps = bitrateKbps.coerceIn(2000, 20000)
        curWithAudio = withAudio

        stopInternal(emitStopped = false)
        registerOrientationWatcher()
        startVideoPipeline(mp)
        val audioStarted = if (curWithAudio) startAudioCapture(mp) else false
        if (running.get()) {
            onStatus(true, encWidth, encHeight, audioStarted, null)
        }
    }

    private fun buildEncoderFormat(w: Int, h: Int, fps: Int, bitrateKbps: Int, forceBaseline: Boolean): MediaFormat {
        return MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, w, h).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, bitrateKbps * 1000)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            // Zero B-frames = zero frame-reordering latency!
            setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
            // Realtime priority + target operating rate prevents hardware clock throttling
            setInteger(MediaFormat.KEY_PRIORITY, 0)
            setInteger(MediaFormat.KEY_OPERATING_RATE, fps)
            // Repeat frame every 100ms on static screens so decoder pipeline stays warm
            setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 100_000L)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                setInteger(MediaFormat.KEY_LATENCY, 1)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
            }
            if (forceBaseline) {
                setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline)
                setInteger(MediaFormat.KEY_LEVEL, MediaCodecInfo.CodecProfileLevel.AVCLevel41)
            }
        }
    }

    private fun configureCodec(w: Int, h: Int): MediaCodec {
        // Try Baseline low-latency first; fall back if device encoder dislikes explicit profile
        val attempts = listOf(true, false)
        var lastEx: Exception? = null
        for (baseline in attempts) {
            var mc: MediaCodec? = null
            try {
                mc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
                val fmt = buildEncoderFormat(w, h, curFps, curBitrateKbps, baseline)
                mc.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                return mc
            } catch (e: Exception) {
                lastEx = e
                try { mc?.release() } catch (_: Exception) {}
            }
        }
        throw lastEx ?: IllegalStateException("Unable to configure H.264 encoder")
    }

    private fun startVideoPipeline(mp: MediaProjection) {
        val (rawW, rawH, dpiRot) = readDisplayMetrics()
        val (dpi, rot) = dpiRot
        lastRotation = rot

        val longest = maxOf(rawW, rawH)
        val scale = if (longest > curMaxDim) curMaxDim.toFloat() / longest else 1f
        val w = ((rawW * scale).roundToInt() / 16 * 16).coerceAtLeast(256)
        val h = ((rawH * scale).roundToInt() / 16 * 16).coerceAtLeast(256)
        encWidth = w
        encHeight = h

        try {
            val mc = configureCodec(w, h)
            val surface = mc.createInputSurface()
            mc.start()

            val vd = mp.createVirtualDisplay(
                "sea-phone-mirror",
                w,
                h,
                dpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                surface,
                null,
                null
            )
            codec = mc
            virtualDisplay = vd
            running.set(true)

            videoThread = Thread({
                android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_URGENT_DISPLAY)
                val info = MediaCodec.BufferInfo()
                while (running.get()) {
                    val idx = try {
                        mc.dequeueOutputBuffer(info, 10_000)
                    } catch (_: Exception) {
                        break
                    }
                    if (idx >= 0) {
                        val outBuf = mc.getOutputBuffer(idx)
                        if (outBuf != null && info.size > 0) {
                            outBuf.position(info.offset)
                            outBuf.limit(info.offset + info.size)
                            val data = ByteArray(info.size)
                            outBuf.get(data)
                            var flags: Byte = 0
                            if ((info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0) {
                                flags = (flags.toInt() or Proto.VIDEO_FLAG_KEYFRAME.toInt()).toByte()
                            }
                            if ((info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                                flags = (flags.toInt() or Proto.VIDEO_FLAG_CONFIG.toInt()).toByte()
                            }
                            onVideo(info.presentationTimeUs, flags, data)
                        }
                        try {
                            mc.releaseOutputBuffer(idx, false)
                        } catch (_: Exception) {
                            break
                        }
                    }
                }
            }, "sea-phone-h264").apply { start() }
        } catch (e: Exception) {
            stopInternal(emitStopped = false)
            onStatus(false, 0, 0, false, "Encoder error: ${e.message}")
        }
    }

    private fun registerOrientationWatcher() {
        unregisterOrientationWatcher()
        val dm = context.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager ?: return
        val listener = object : DisplayManager.DisplayListener {
            override fun onDisplayAdded(displayId: Int) {}
            override fun onDisplayRemoved(displayId: Int) {}
            override fun onDisplayChanged(displayId: Int) {
                if (displayId != Display.DEFAULT_DISPLAY || !running.get()) return
                val (rawW, rawH, dpiRot) = readDisplayMetrics()
                val rot = dpiRot.second
                val nowLandscape = rawW > rawH
                val wasLandscape = encWidth > encHeight
                if (nowLandscape != wasLandscape || rot != lastRotation) {
                    lastRotation = rot
                    if (nowLandscape != wasLandscape) {
                        scheduleOrientationReconfig()
                    }
                }
            }
        }
        displayListener = listener
        dm.registerDisplayListener(listener, mainHandler)
    }

    private fun unregisterOrientationWatcher() {
        pendingReconfig?.let { mainHandler.removeCallbacks(it) }
        pendingReconfig = null
        val dm = context.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager ?: return
        displayListener?.let {
            try { dm.unregisterDisplayListener(it) } catch (_: Exception) {}
        }
        displayListener = null
    }

    private fun scheduleOrientationReconfig() {
        pendingReconfig?.let { mainHandler.removeCallbacks(it) }
        val task = Runnable {
            val mp = projection ?: return@Runnable
            if (!running.get()) return@Runnable
            // Tear down video encoder + VirtualDisplay cleanly (keep audio & MediaProjection alive)
            running.set(false)
            try { videoThread?.join(250) } catch (_: Exception) {}
            videoThread = null
            try { virtualDisplay?.release() } catch (_: Exception) {}
            virtualDisplay = null
            try { codec?.stop(); codec?.release() } catch (_: Exception) {}
            codec = null

            // Rebuild at new landscape / portrait resolution
            startVideoPipeline(mp)
            if (running.get()) {
                onStatus(true, encWidth, encHeight, audioRecord != null, null)
            }
        }
        pendingReconfig = task
        mainHandler.postDelayed(task, 120L)
    }

    @SuppressLint("MissingPermission")
    private fun startAudioCapture(mp: MediaProjection): Boolean {
        return try {
            val cfg = AudioPlaybackCaptureConfiguration.Builder(mp)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .build()
            val fmt = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(48000)
                .setChannelMask(AudioFormat.CHANNEL_IN_STEREO)
                .build()
            val minBuf = AudioRecord.getMinBufferSize(
                48000,
                AudioFormat.CHANNEL_IN_STEREO,
                AudioFormat.ENCODING_PCM_16BIT
            ).coerceAtLeast(3840)
            val rec = AudioRecord.Builder()
                .setAudioFormat(fmt)
                .setBufferSizeInBytes(minBuf * 2)
                .setAudioPlaybackCaptureConfig(cfg)
                .build()
            rec.startRecording()
            audioRecord = rec
            audioThread = Thread({
                val buf = ByteArray(1920) // 10ms @ 48kHz stereo S16LE for lower audio latency
                while (running.get()) {
                    val n = try {
                        rec.read(buf, 0, buf.size)
                    } catch (_: Exception) {
                        break
                    }
                    if (n > 0) {
                        onAudio(System.nanoTime() / 1000L, buf.copyOf(n))
                    }
                }
            }, "sea-phone-audio").apply { start() }
            true
        } catch (_: Exception) {
            false
        }
    }

    fun requestKeyframe() {
        try {
            val b = Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) }
            codec?.setParameters(b)
        } catch (_: Exception) {}
    }

    fun stop() {
        stopInternal(emitStopped = true)
    }

    private fun stopInternal(emitStopped: Boolean) {
        unregisterOrientationWatcher()
        val was = running.getAndSet(false)
        try { videoThread?.join(300) } catch (_: Exception) {}
        try { audioThread?.join(300) } catch (_: Exception) {}
        videoThread = null
        audioThread = null
        try { audioRecord?.stop(); audioRecord?.release() } catch (_: Exception) {}
        audioRecord = null
        try { virtualDisplay?.release() } catch (_: Exception) {}
        virtualDisplay = null
        try { codec?.stop(); codec?.release() } catch (_: Exception) {}
        codec = null
        if (emitStopped && was) onStatus(false, 0, 0, false, null)
    }
}
