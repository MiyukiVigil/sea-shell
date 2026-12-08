package tech.miyukivigil.seaphone

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.media.projection.MediaProjectionManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.IBinder
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import android.telecom.TelecomManager
import android.telephony.SmsManager
import android.util.DisplayMetrics
import android.view.KeyEvent
import android.view.WindowManager
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import javax.net.ssl.SSLSocket

class PhoneLinkService : Service() {

    companion object {
        const val CHANNEL_ID = "sea_phone_link"
        const val NOTIF_ID = 7160
        const val ACTION_PAIR = "tech.miyukivigil.seaphone.PAIR"
        const val ACTION_CONNECT = "tech.miyukivigil.seaphone.CONNECT"
        const val ACTION_PROJECTION = "tech.miyukivigil.seaphone.PROJECTION"
        const val ACTION_STOP_RING = "tech.miyukivigil.seaphone.STOP_RING"
        const val ACTION_PC_LOCK = "tech.miyukivigil.seaphone.PC_LOCK"
        const val ACTION_PC_MEDIA = "tech.miyukivigil.seaphone.PC_MEDIA"
        const val ACTION_SEND_CLIP = "tech.miyukivigil.seaphone.SEND_CLIP"
        const val ACTION_OPEN_DECK = "tech.miyukivigil.seaphone.OPEN_DECK"
        const val ACTION_STOP_MIRROR = "tech.miyukivigil.seaphone.STOP_MIRROR"

        @Volatile
        var instance: PhoneLinkService? = null
            private set

        @Volatile
        var uiListener: (() -> Unit)? = null
    }

    private val running = AtomicBoolean(false)
    private val connected = AtomicBoolean(false)
    private val pendingVideoFrames = java.util.concurrent.atomic.AtomicInteger(0)
    /** After dropping P-frames under backpressure, skip until the next IDR. */
    private val needKeyframe = AtomicBoolean(false)
    @Volatile private var lastKeyframeRequestMs: Long = 0L
    private val ioExec = Executors.newSingleThreadExecutor()
    private val sendExec = Executors.newSingleThreadExecutor()
    private val mediaExec = Executors.newSingleThreadExecutor()
    /** When mirroring, throttle heavy control payloads (hub_sync) so video isn't HOL-blocked. */
    private val hubPaceLock = Any()
    @Volatile private var lastHubSyncMs: Long = 0L

    @Volatile private var outStream: DataOutputStream? = null
    @Volatile private var activeSocket: SSLSocket? = null
    @Volatile private var statusText: String = "Idle"
    @Volatile private var transportText: String = ""
    @Volatile private var peerDisplayName: String = ""
    @Volatile private var lastErrorText: String = ""
    @Volatile private var pendingPairHost: String? = null
    @Volatile private var pendingPairPort: Int = Proto.DEFAULT_PORT
    @Volatile private var pendingPairFp: String? = null
    @Volatile private var pendingPairToken: String? = null
    @Volatile private var pendingPairName: String = "sea-shell"

    private var ringtone: Ringtone? = null
    private lateinit var screenShare: ScreenShareManager
    private lateinit var seaHub: SeaHubWatcher

    private data class RecvFile(
        val name: String,
        val uri: Uri?,
        val out: OutputStream,
        val digest: MessageDigest,
    )
    private val incomingFiles = ConcurrentHashMap<String, RecvFile>()

    val isConnected: Boolean get() = connected.get()
    val currentStatus: String get() = statusText
    val currentTransport: String get() = transportText
    val currentPeerName: String get() = peerDisplayName
    val currentError: String get() = lastErrorText
    val hasScreenPermission: Boolean get() = screenShare.hasProjection
    val isMirroring: Boolean get() = screenShare.isActive

    private fun notifyUi() {
        uiListener?.invoke()
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        createNotifChannel()
        startForegroundCompat(buildNotification("Starting sea-phone…"), withProjection = false)

        screenShare = ScreenShareManager(
            context = this,
            onVideo = { pts, flags, nal ->
                val o = outStream ?: return@ScreenShareManager
                val flagBits = flags.toInt()
                val isConfig = (flagBits and Proto.VIDEO_FLAG_CONFIG.toInt()) != 0
                val isKeyframe = (flagBits and Proto.VIDEO_FLAG_KEYFRAME.toInt()) != 0
                val isCritical = isConfig || isKeyframe

                // GOP-safe backpressure: never drop mid-GOP P-frames without recovering via IDR.
                if (!isCritical && pendingVideoFrames.get() >= 2) {
                    needKeyframe.set(true)
                    requestKeyframeRateLimited()
                    return@ScreenShareManager
                }
                if (needKeyframe.get() && !isCritical) {
                    requestKeyframeRateLimited()
                    return@ScreenShareManager
                }
                if (isKeyframe) {
                    needKeyframe.set(false)
                }

                val payload = Proto.encodeVideo(pts, flags, nal)
                pendingVideoFrames.incrementAndGet()
                mediaExec.execute {
                    try {
                        Proto.writeFrame(o, Proto.CH_VIDEO, payload)
                    } catch (_: Exception) {
                    } finally {
                        pendingVideoFrames.decrementAndGet()
                    }
                }
            },
            onAudio = { pts, pcm ->
                val o = outStream ?: return@ScreenShareManager
                val payload = Proto.encodeAudio(pts, pcm)
                mediaExec.execute {
                    try { Proto.writeFrame(o, Proto.CH_AUDIO, payload) } catch (_: Exception) {}
                }
            },
            onStatus = { active, w, h, audio, err ->
                val msg = JSONObject()
                    .put("type", "mirror_status")
                    .put("active", active)
                    .put("width", w)
                    .put("height", h)
                    .put("codec", "h264")
                    .put("audio", audio)
                if (err != null) msg.put("error", err)
                sendControl(msg)
                sendTelemetry()
                notifyUi()
            }
        )

        seaHub = SeaHubWatcher(this) { msg -> sendControl(msg) }

        if (running.compareAndSet(false, true)) {
            ioExec.execute { connectionLoop() }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PAIR -> {
                pendingPairHost = intent.getStringExtra("host")
                pendingPairPort = intent.getIntExtra("port", Proto.DEFAULT_PORT)
                pendingPairFp = intent.getStringExtra("fp")
                pendingPairToken = intent.getStringExtra("token")
                pendingPairName = intent.getStringExtra("name") ?: "sea-shell"
                reconnectNow()
            }
            ACTION_CONNECT -> reconnectNow()
            ACTION_STOP_RING -> stopRing()
            ACTION_PC_LOCK -> sendPcAction("lock")
            ACTION_PC_MEDIA -> sendMediaToPc("play_pause")
            ACTION_SEND_CLIP -> sendClipboardToPc()
            ACTION_STOP_MIRROR -> {
                sendControl(JSONObject().put("type", "mirror_stop"))
                screenShare.stop()
                updateNotification(statusText)
            }
            ACTION_OPEN_DECK -> openDeck(auto = false)
            ACTION_PROJECTION -> {
                val resCode = intent.getIntExtra("result_code", 0)
                @Suppress("DEPRECATION")
                val data = intent.getParcelableExtra<Intent>("data")
                if (resCode != 0 && data != null) {
                    // Android 14+ requires foreground service type MEDIA_PROJECTION before getMediaProjection()
                    startForegroundCompat(buildNotification("Connected · Screen mirror ready"), withProjection = true)
                    val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                    val mp = mpm.getMediaProjection(resCode, data)
                    if (mp != null) {
                        screenShare.setProjection(mp)
                        updateNotification("Connected · Screen mirror ready")
                        notifyUi()
                    }
                }
            }
        }
        return START_STICKY
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        running.set(false)
        stopRing()
        seaHub.stop()
        screenShare.stop()
        try { activeSocket?.close() } catch (_: Exception) {}
        instance = null
        super.onDestroy()
    }

    private fun reconnectNow() {
        try { activeSocket?.close() } catch (_: Exception) {}
    }

    fun sendControl(json: JSONObject) {
        val o = outStream ?: return
        // Pace hub_sync / hub_item while mirroring so thumbnail base64 never stalls video.
        val typ = json.optString("type")
        if ((typ == "hub_sync" || typ == "hub_item") && screenShare.isActive) {
            synchronized(hubPaceLock) {
                val now = System.currentTimeMillis()
                if (now - lastHubSyncMs < 2500L) return
                lastHubSyncMs = now
            }
        }
        sendExec.execute {
            try { Proto.writeControl(o, json) } catch (_: Exception) {}
        }
    }

    private fun requestKeyframeRateLimited() {
        val now = System.currentTimeMillis()
        if (now - lastKeyframeRequestMs < 300L) return
        lastKeyframeRequestMs = now
        try { screenShare.requestKeyframe() } catch (_: Exception) {}
    }

    /** USB (127.0.0.1) → HD profile; Wi-Fi / tether → Smooth profile. */
    fun mirrorProfileForHost(host: String): Triple<Int, Int, Int> {
        return if (host == "127.0.0.1") Triple(1280, 60, 8000) else Triple(960, 60, 4500)
    }

    fun sendClipboardToPc() {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager ?: return
        val txt = cm.primaryClip?.getItemAt(0)?.coerceToText(this)?.toString().orEmpty()
        if (txt.isNotEmpty()) {
            sendControl(
                JSONObject()
                    .put("type", "clipboard")
                    .put("text", txt)
                    .put("ts", System.currentTimeMillis())
            )
        }
    }

    fun sendPcAction(action: String) {
        sendControl(JSONObject().put("type", "pc_action").put("action", action))
    }

    fun sendGuardUsageSync() {
        if (!connected.get()) return
        sendControl(GuardEngine.buildUsageSyncPayload(this))
    }

    fun sendMediaToPc(action: String) {
        sendControl(JSONObject().put("type", "media_control").put("action", action))
    }

    fun sendOpenUrlToPc(url: String) {
        val clean = url.trim()
        val fixed = if (clean.startsWith("http://") || clean.startsWith("https://")) clean else "https://$clean"
        sendControl(JSONObject().put("type", "open_url").put("url", fixed))
    }

    fun unpairDesktop() {
        getSharedPreferences("sea_phone_prefs", Context.MODE_PRIVATE).edit()
            .remove("peer_host")
            .remove("peer_fp")
            .remove("peer_name")
            .apply()
        pendingPairToken = null
        peerDisplayName = ""
        reconnectNow()
        setState(false, "Unpaired")
    }

    fun sendFileUri(uri: Uri) {
        val o = outStream ?: return
        sendExec.execute {
            try {
                var name = "file.bin"
                var size = 0L
                contentResolver.query(uri, null, null, null, null)?.use { c ->
                    val nameIdx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeIdx = c.getColumnIndex(OpenableColumns.SIZE)
                    if (c.moveToFirst()) {
                        if (nameIdx >= 0) name = c.getString(nameIdx) ?: name
                        if (sizeIdx >= 0) size = c.getLong(sizeIdx)
                    }
                }
                val uuid = UUID.randomUUID()
                val tidHex = uuid.toString().replace("-", "")
                val tidBytes = Proto.hexToBytes(tidHex)

                Proto.writeControl(
                    o,
                    JSONObject()
                        .put("type", "file_offer")
                        .put("transfer_id", tidHex)
                        .put("name", name)
                        .put("size", size)
                        .put("mime", contentResolver.getType(uri) ?: "application/octet-stream")
                )

                val digest = MessageDigest.getInstance("SHA-256")
                val buf = ByteArray(64 * 1024)
                contentResolver.openInputStream(uri)?.use { ins ->
                    while (true) {
                        val n = ins.read(buf)
                        if (n <= 0) break
                        digest.update(buf, 0, n)
                        val chunk = Proto.encodeFileChunk(tidBytes, buf, n)
                        Proto.writeFrame(o, Proto.CH_FILE, chunk)
                    }
                }
                Proto.writeControl(
                    o,
                    JSONObject()
                        .put("type", "file_done")
                        .put("transfer_id", tidHex)
                        .put("sha256", Proto.bytesToHex(digest.digest()))
                )
            } catch (_: Exception) {}
        }
    }

    private fun connectionLoop() {
        while (running.get()) {
            val pairToken = pendingPairToken
            val targetHost: String
            val targetPort: Int
            val targetFp: String?
            val targetName: String

            if (pairToken != null && pendingPairHost != null) {
                targetHost = pendingPairHost!!
                targetPort = pendingPairPort
                targetFp = pendingPairFp
                targetName = pendingPairName
            } else {
                val saved = TlsIdentity.loadDesktopPeer(this)
                if (saved == null) {
                    setState(false, "Not paired · scan QR in sea-shell Settings")
                    Thread.sleep(2500)
                    continue
                }
                targetHost = saved.host
                targetPort = saved.port
                targetFp = saved.fingerprint
                targetName = saved.name
            }

            // Try USB adb reverse (127.0.0.1) first, then UDP-discovered hosts (USB/Bluetooth tethering, hotspot, LAN), then saved IP
            val hostsToTry = linkedSetOf("127.0.0.1")
            if (targetHost.isNotBlank()) hostsToTry.add(targetHost)
            val discovered = discoverDesktopHosts(targetFp, targetPort)
            hostsToTry.addAll(discovered)

            var sock: SSLSocket? = null
            var usedHost = targetHost
            var lastErr = ""
            val sf = try {
                TlsIdentity.buildSocketFactory(this, targetFp)
            } catch (e: Exception) {
                lastErrorText = e.message ?: "TLS init error"
                setState(false, "TLS init error")
                Thread.sleep(4000)
                continue
            }

            for (h in hostsToTry) {
                try {
                    val s = sf.createSocket() as SSLSocket
                    s.tcpNoDelay = true
                    s.connect(InetSocketAddress(h, targetPort), 2200)
                    s.startHandshake()
                    sock = s
                    usedHost = h
                    lastErr = ""
                    break
                } catch (e: Exception) {
                    if (h != "127.0.0.1") lastErr = e.message ?: "unreachable"
                }
            }

            if (sock == null) {
                transportText = ""
                peerDisplayName = targetName
                lastErrorText = if (lastErr.isNotEmpty()) {
                    "PC unreachable on $targetHost:$targetPort — plug in USB cable (works without Wi-Fi) or on PC run: sudo ufw allow $targetPort"
                } else {
                    "Waiting for $targetName via USB, Bluetooth/USB tethering, or Wi-Fi"
                }
                setState(false, "Waiting for $targetName…")
                Thread.sleep(3000)
                continue
            }

            val peerCertFp = try {
                val cert = sock.session.peerCertificates.firstOrNull() as? java.security.cert.X509Certificate
                if (cert != null) TlsIdentity.certFingerprint(cert) else targetFp
            } catch (_: Exception) { targetFp }

            activeSocket = sock
            try {
                sock.sendBufferSize = 512 * 1024
                sock.receiveBufferSize = 256 * 1024
                sock.tcpNoDelay = true
            } catch (_: Exception) {}
            val input = DataInputStream(BufferedInputStream(sock.inputStream, 256 * 1024))
            val output = DataOutputStream(BufferedOutputStream(sock.outputStream, 256 * 1024))
            outStream = output
            needKeyframe.set(false)
            pendingVideoFrames.set(0)

            try {
                val caps = JSONArray(
                    listOf("notifications", "reply", "clipboard", "files", "mirror", "input", "sms", "calls", "media", "ring", "pc_action", "open_url")
                )
                val hello = JSONObject()
                    .put("type", "hello")
                    .put("device_id", TlsIdentity.deviceId(this))
                    .put("device_name", deviceDisplayName())
                    .put("device_type", "phone")
                    .put("protocol", Proto.PROTOCOL_VERSION)
                    .put("capabilities", caps)
                if (pairToken != null) hello.put("pair_token", pairToken)
                Proto.writeControl(output, hello)

                val via = describeTransport(usedHost)
                transportText = via
                peerDisplayName = targetName
                lastErrorText = ""
                setState(true, "Connected to $targetName")
                seaHub.start()
                // Auto-open landscape Sea Deck on USB link.
                if (usedHost == "127.0.0.1") {
                    val prefs = getSharedPreferences("sea_phone_prefs", MODE_PRIVATE)
                    if (prefs.getBoolean("auto_deck_on_usb", true)) {
                        openDeck(auto = true)
                    }
                }

                val telemTimer = Thread({
                    while (connected.get() && running.get()) {
                        sendTelemetry()
                        try { Thread.sleep(20_000) } catch (_: InterruptedException) { break }
                    }
                }, "sea-phone-telem").apply { start() }

                while (running.get()) {
                    val frame = Proto.readFrame(input)
                    when (frame.channel) {
                        Proto.CH_CONTROL -> handleControl(
                            JSONObject(String(frame.payload, Charsets.UTF_8)),
                            usedHost.ifEmpty { targetHost },
                            targetPort,
                            peerCertFp
                        )
                        Proto.CH_FILE -> handleFileChunk(frame.payload)
                    }
                }
                telemTimer.interrupt()
            } catch (_: Exception) {
            } finally {
                screenShare.stop()
                outStream = null
                activeSocket = null
                try { sock.close() } catch (_: Exception) {}
                sendBroadcast(Intent(DeckActivity.ACTION_DECK_EXIT).setPackage(packageName))
                setState(false, "Reconnecting…")
            }
            Thread.sleep(2000)
        }
    }

    private fun handleControl(msg: JSONObject, host: String, port: Int, fp: String?) {
        when (msg.optString("type")) {
            "pair_ack" -> {
                val ok = msg.optBoolean("accepted", false)
                val name = msg.optString("device_name", "sea-shell")
                if (ok && pendingPairToken != null && fp != null) {
                    TlsIdentity.saveDesktopPeer(this, host, port, fp, name)
                    pendingPairToken = null
                    setState(true, "Paired with $name")
                } else if (!ok) {
                    pendingPairToken = null
                    setState(false, msg.optString("reason", "Pairing rejected"))
                    reconnectNow()
                }
            }
            "ping" -> sendControl(JSONObject().put("type", "pong").put("ts", msg.optLong("ts")))
            "notif_reply" -> {
                val id = msg.optString("id")
                val text = msg.optString("text")
                val bridge = NotificationBridgeService.instance
                val (ok, err) = bridge?.replyTo(id, text) ?: Pair(false, "Enable Notification Access in sea-phone")
                val res = JSONObject().put("type", "notif_reply_result").put("id", id).put("ok", ok)
                if (err != null) res.put("error", err)
                sendControl(res)
            }
            "notif_dismiss" -> NotificationBridgeService.instance?.dismiss(msg.optString("id"))
            "clipboard" -> {
                val txt = msg.optString("text")
                if (txt.isNotEmpty()) {
                    val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                    cm?.setPrimaryClip(ClipData.newPlainText("sea-phone", txt))
                }
            }
            "clipboard_image" -> {
                val mime = msg.optString("mime", "image/png")
                val b64 = msg.optString("data_b64")
                if (b64.isNotEmpty()) {
                    receiveClipboardImage(mime, b64)
                }
            }
            "hub_request" -> seaHub.pushFullSync()
            "pull_media" -> {
                val reqId = msg.optString("request_id")
                val uriStr = msg.optString("uri")
                val name = msg.optString("name", "media.bin")
                if (reqId.length == 32 && uriStr.isNotEmpty()) {
                    sendFileUriWithId(Uri.parse(uriStr), reqId, name)
                }
            }
            "ring" -> if (msg.optBoolean("start", true)) startRing() else stopRing()
            "media_control" -> handleMediaKey(msg.optString("action"))
            "open_url" -> {
                val url = msg.optString("url")
                if (url.startsWith("http://") || url.startsWith("https://")) {
                    try {
                        val i = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(i)
                    } catch (_: Exception) {}
                }
            }
            "sms_send" -> {
                try {
                    val addr = msg.optString("address")
                    val body = msg.optString("body")
                    val sms = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        getSystemService(SmsManager::class.java)
                    } else {
                        @Suppress("DEPRECATION") SmsManager.getDefault()
                    }
                    sms?.sendTextMessage(addr, null, body, null, null)
                } catch (_: Exception) {}
            }
            "call_action" -> {
                val tm = getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                try {
                    when (msg.optString("action")) {
                        "silence" -> tm?.silenceRinger()
                        "decline" -> tm?.endCall()
                    }
                } catch (_: Exception) {}
            }
            "mirror_start" -> {
                val (profDim, profFps, profBr) = mirrorProfileForHost(host)
                // Explicit viewer quality wins; otherwise apply USB vs Wi-Fi transport profile.
                val maxDim = if (msg.has("max_dim")) msg.optInt("max_dim") else profDim
                val fps = if (msg.has("fps")) msg.optInt("fps") else profFps
                val br = if (msg.has("bitrate_kbps")) msg.optInt("bitrate_kbps") else profBr
                screenShare.start(
                    maxDim = maxDim,
                    fps = fps,
                    bitrateKbps = br,
                    withAudio = msg.optBoolean("audio", false),
                )
            }
            "mirror_stop" -> screenShare.stop()
            "mirror_keyframe" -> screenShare.requestKeyframe()
            "theme_sync" -> {
                TokTheme.applySync(
                    msg.optString("accent"),
                    msg.optString("mode"),
                    msg.optInt("radius", 16),
                    msg.optString("font"),
                )
                notifyUi()
            }
            "deck_sync" -> {
                val tiles = msg.optJSONArray("tiles") ?: JSONArray()
                getSharedPreferences("sea_phone_prefs", MODE_PRIVATE)
                    .edit()
                    .putString("deck_tiles_json", tiles.toString())
                    .apply()
                sendBroadcast(
                    Intent(DeckActivity.ACTION_DECK_SYNC)
                        .setPackage(packageName)
                        .putExtra("tiles", tiles.toString())
                )
            }
            "guard_policy_sync" -> {
                val pJson = msg.optString("policy_json", "")
                if (pJson.isNotEmpty()) {
                    GuardEngine.applySyncedPolicy(this, pJson)
                    sendGuardUsageSync()
                    notifyUi()
                }
            }
            "guard_usage_sync" -> {
                val day = msg.optString("day", "")
                val devObj = msg.optJSONObject("devices")
                if (day.isNotEmpty() && devObj != null) {
                    val map = mutableMapOf<String, Long>()
                    val keys = devObj.keys()
                    while (keys.hasNext()) {
                        val k = keys.next()
                        map[k] = devObj.optLong(k, 0L)
                    }
                    GuardEngine.mergeRemoteUsage(this, day, map)
                    notifyUi()
                }
            }
            "input" -> RemoteControlService.instance?.handleInput(msg)
            "file_offer" -> startReceiveFile(
                msg.optString("transfer_id"),
                msg.optString("name", "received.bin"),
                msg.optString("mime", "application/octet-stream")
            )
            "file_done" -> finishReceiveFile(msg.optString("transfer_id"))
        }
    }

    private fun sendFileUriWithId(uri: Uri, tidHex: String, fallbackName: String) {
        val o = outStream ?: return
        sendExec.execute {
            try {
                var name = fallbackName
                var size = 0L
                contentResolver.query(uri, null, null, null, null)?.use { c ->
                    val nameIdx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val sizeIdx = c.getColumnIndex(OpenableColumns.SIZE)
                    if (c.moveToFirst()) {
                        if (nameIdx >= 0) name = c.getString(nameIdx) ?: name
                        if (sizeIdx >= 0) size = c.getLong(sizeIdx)
                    }
                }
                val tidBytes = Proto.hexToBytes(tidHex)
                Proto.writeControl(
                    o,
                    JSONObject()
                        .put("type", "file_offer")
                        .put("transfer_id", tidHex)
                        .put("name", name)
                        .put("size", size)
                        .put("mime", contentResolver.getType(uri) ?: "application/octet-stream")
                )
                val digest = MessageDigest.getInstance("SHA-256")
                val buf = ByteArray(64 * 1024)
                contentResolver.openInputStream(uri)?.use { ins ->
                    while (true) {
                        val n = ins.read(buf)
                        if (n <= 0) break
                        digest.update(buf, 0, n)
                        val chunk = Proto.encodeFileChunk(tidBytes, buf, n)
                        Proto.writeFrame(o, Proto.CH_FILE, chunk)
                    }
                }
                Proto.writeControl(
                    o,
                    JSONObject()
                        .put("type", "file_done")
                        .put("transfer_id", tidHex)
                        .put("sha256", Proto.bytesToHex(digest.digest()))
                )
            } catch (_: Exception) {}
        }
    }

    private fun receiveClipboardImage(mime: String, b64: String) {
        sendExec.execute {
            try {
                val bytes = android.util.Base64.decode(b64, android.util.Base64.DEFAULT)
                val ext = if (mime.contains("jpeg") || mime.contains("jpg")) "jpg" else "png"
                val name = "pc-clip-${System.currentTimeMillis()}.$ext"
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, name)
                    put(MediaStore.Images.Media.MIME_TYPE, mime)
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/SeaPhone")
                }
                val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: return@execute
                contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                cm?.setPrimaryClip(ClipData.newUri(contentResolver, "Sea Phone Image", uri))
            } catch (_: Exception) {}
        }
    }

    private fun startReceiveFile(tid: String, name: String, mime: String) {
        try {
            val lower = name.lowercase()
            val isImage = mime.startsWith("image/") ||
                lower.endsWith(".png") || lower.endsWith(".jpg") ||
                lower.endsWith(".jpeg") || lower.endsWith(".webp") || lower.endsWith(".heic")
            val isVideo = mime.startsWith("video/") ||
                lower.endsWith(".mp4") || lower.endsWith(".mkv") ||
                lower.endsWith(".webm") || lower.endsWith(".mov") || lower.endsWith(".m4v")
            val resolvedMime = when {
                mime.isNotBlank() -> mime
                isImage -> "image/png"
                isVideo -> "video/mp4"
                else -> "application/octet-stream"
            }
            val uri = when {
                isImage -> {
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, name)
                        put(MediaStore.Images.Media.MIME_TYPE, resolvedMime)
                        put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/SeaPhone")
                        if (Build.VERSION.SDK_INT >= 29) {
                            put(MediaStore.Images.Media.IS_PENDING, 1)
                        }
                    }
                    contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                }
                isVideo -> {
                    val values = ContentValues().apply {
                        put(MediaStore.Video.Media.DISPLAY_NAME, name)
                        put(MediaStore.Video.Media.MIME_TYPE, resolvedMime)
                        put(MediaStore.Video.Media.RELATIVE_PATH, Environment.DIRECTORY_MOVIES + "/SeaPhone")
                        if (Build.VERSION.SDK_INT >= 29) {
                            put(MediaStore.Video.Media.IS_PENDING, 1)
                        }
                    }
                    contentResolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                }
                else -> {
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, name)
                        put(MediaStore.Downloads.MIME_TYPE, resolvedMime)
                        put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/sea-phone")
                        if (Build.VERSION.SDK_INT >= 29) {
                            put(MediaStore.Downloads.IS_PENDING, 1)
                        }
                    }
                    contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                }
            } ?: return
            val out = contentResolver.openOutputStream(uri) ?: return
            incomingFiles[tid] = RecvFile(name, uri, out, MessageDigest.getInstance("SHA-256"))
        } catch (_: Exception) {}
    }

    private fun handleFileChunk(payload: ByteArray) {
        if (payload.size < 16) return
        val tid = Proto.bytesToHex(payload.copyOfRange(0, 16))
        val rf = incomingFiles[tid] ?: return
        try {
            rf.out.write(payload, 16, payload.size - 16)
            rf.digest.update(payload, 16, payload.size - 16)
        } catch (_: Exception) {}
    }

    private fun finishReceiveFile(tid: String) {
        val rf = incomingFiles.remove(tid) ?: return
        try {
            rf.out.flush()
            rf.out.close()
            val u = rf.uri
            if (u != null && Build.VERSION.SDK_INT >= 29) {
                val done = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                try { contentResolver.update(u, done, null, null) } catch (_: Exception) {}
            }
            // Put received image URI onto Android clipboard so you can paste straight into WhatsApp/chats!
            if (u != null && (rf.name.endsWith(".png", true) || rf.name.endsWith(".jpg", true) || rf.name.endsWith(".jpeg", true) || rf.name.endsWith(".webp", true))) {
                val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                cm?.setPrimaryClip(ClipData.newUri(contentResolver, rf.name, u))
            }
            if (u != null) {
                val open = PendingIntent.getActivity(
                    this,
                    tid.hashCode(),
                    Intent(Intent.ACTION_VIEW).setDataAndType(u, contentResolver.getType(u) ?: "*/*")
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                )
                val n = NotificationCompat.Builder(this, CHANNEL_ID)
                    .setSmallIcon(R.drawable.ic_upload)
                    .setContentTitle("Received from PC")
                    .setContentText(rf.name)
                    .setContentIntent(open)
                    .setAutoCancel(true)
                    .build()
                getSystemService(NotificationManager::class.java).notify(7200 + (tid.hashCode() and 0xfff), n)
            }
            seaHub.pushFullSync()
        } catch (_: Exception) {}
    }

    private fun handleMediaKey(action: String) {
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        val code = when (action) {
            "play_pause" -> KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
            "next" -> KeyEvent.KEYCODE_MEDIA_NEXT
            "prev" -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
            "vol_up" -> { am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_RAISE, 0); return }
            "vol_down" -> { am.adjustStreamVolume(AudioManager.STREAM_MUSIC, AudioManager.ADJUST_LOWER, 0); return }
            else -> return
        }
        am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_DOWN, code))
        am.dispatchMediaKeyEvent(KeyEvent(KeyEvent.ACTION_UP, code))
    }

    private fun startRing() {
        stopRing()
        try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            val rt = RingtoneManager.getRingtone(this, uri)
            rt.audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .build()
            rt.play()
            ringtone = rt
            updateNotification("Find My Phone ringing — tap Stop")
        } catch (_: Exception) {}
    }

    private fun stopRing() {
        try { ringtone?.stop() } catch (_: Exception) {}
        ringtone = null
    }

    fun sendTelemetry() {
        val batt = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = batt?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = batt?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val pct = if (level >= 0 && scale > 0) (level * 100 / scale) else -1
        val status = batt?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL

        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val caps = cm?.getNetworkCapabilities(cm.activeNetwork)
        val net = when {
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true -> "Wi-Fi"
            caps?.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) == true -> "Mobile"
            else -> ""
        }

        val dm = DisplayMetrics()
        @Suppress("DEPRECATION")
        (getSystemService(Context.WINDOW_SERVICE) as WindowManager).defaultDisplay.getRealMetrics(dm)

        sendControl(
            JSONObject()
                .put("type", "telemetry")
                .put("battery", pct)
                .put("charging", charging)
                .put("signal", if (net.isNotEmpty()) 4 else -1)
                .put("network", net)
                .put("screen_w", dm.widthPixels)
                .put("screen_h", dm.heightPixels)
                .put("rotation", 0)
                .put("mirroring", screenShare.isActive)
        )
    }

    private fun setState(isConn: Boolean, text: String) {
        connected.set(isConn)
        statusText = text
        updateNotification(text)
        notifyUi()
    }

    private fun startForegroundCompat(notification: Notification, withProjection: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val fgsType = if (withProjection) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            } else {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            }
            startForeground(NOTIF_ID, notification, fgsType)
        } else {
            startForeground(NOTIF_ID, notification)
        }
    }

    private fun createNotifChannel() {
        val nm = getSystemService(NotificationManager::class.java)
        val ch = NotificationChannel(CHANNEL_ID, "sea-phone Link", NotificationManager.IMPORTANCE_LOW)
        nm.createNotificationChannel(ch)
    }

    private fun describeTransport(host: String): String {
        if (host == "127.0.0.1") return "USB Cable · No Wi-Fi"
        if (host.startsWith("100.")) return "VPN · $host"
        try {
            val ifaces = java.net.NetworkInterface.getNetworkInterfaces()
            while (ifaces != null && ifaces.hasMoreElements()) {
                val nif = ifaces.nextElement()
                if (!nif.isUp || nif.isLoopback) continue
                val n = nif.name.lowercase()
                for (ia in nif.interfaceAddresses) {
                    val addr = ia.address?.hostAddress ?: continue
                    val prefix = addr.substringBeforeLast('.')
                    if (host.startsWith("$prefix.")) {
                        return when {
                            n.contains("bt-pan") || n.contains("bnep") -> "Bluetooth PAN · $host"
                            n.contains("rndis") || n.contains("usb") || n.contains("ncm") -> "USB Tethering · $host"
                            n.contains("ap") || n.contains("swlan") -> "Hotspot · $host"
                            else -> "Wi-Fi · $host"
                        }
                    }
                }
            }
        } catch (_: Exception) {}
        return "LAN · $host"
    }

    private fun discoverDesktopHosts(expectedFp: String?, port: Int): List<String> {
        val found = linkedSetOf<String>()
        try {
            java.net.DatagramSocket().use { sock ->
                sock.broadcast = true
                sock.soTimeout = 500
                val probe = JSONObject()
                    .put("magic", "sea-phone-v1")
                    .put("device_id", TlsIdentity.deviceId(this))
                    .put("device_name", Build.MODEL ?: "Android")
                    .put("device_type", "phone")
                    .put("port", port)
                    .put("fingerprint", "")
                    .toString().toByteArray(Charsets.UTF_8)

                val targets = linkedSetOf<java.net.InetAddress>()
                try { targets.add(java.net.InetAddress.getByName("255.255.255.255")) } catch (_: Exception) {}
                val ifaces = java.net.NetworkInterface.getNetworkInterfaces()
                while (ifaces != null && ifaces.hasMoreElements()) {
                    val nif = ifaces.nextElement()
                    if (!nif.isUp || nif.isLoopback) continue
                    for (ia in nif.interfaceAddresses) {
                        ia.broadcast?.let { targets.add(it) }
                    }
                }
                for (t in targets) {
                    try {
                        sock.send(java.net.DatagramPacket(probe, probe.size, t, port))
                    } catch (_: Exception) {}
                }

                val buf = ByteArray(2048)
                val deadline = System.currentTimeMillis() + 650L
                while (System.currentTimeMillis() < deadline) {
                    try {
                        val pkt = java.net.DatagramPacket(buf, buf.size)
                        sock.receive(pkt)
                        val obj = JSONObject(String(pkt.data, 0, pkt.length, Charsets.UTF_8))
                        if (obj.optString("magic") == "sea-phone-v1" && obj.optString("device_type") == "desktop") {
                            val fp = obj.optString("fingerprint")
                            if (expectedFp.isNullOrBlank() || fp.equals(expectedFp, ignoreCase = true)) {
                                pkt.address?.hostAddress?.let { found.add(it) }
                            }
                        }
                    } catch (_: java.net.SocketTimeoutException) {
                        break
                    } catch (_: Exception) {
                        break
                    }
                }
            }
        } catch (_: Exception) {}
        return found.toList()
    }

    fun deviceDisplayName(): String {
        val prefs = getSharedPreferences("sea_phone_prefs", MODE_PRIVATE)
        val nick = prefs.getString("device_nickname", "")?.trim().orEmpty()
        if (nick.isNotEmpty()) return nick
        return try {
            val global = Settings.Global.getString(contentResolver, "device_name")
            if (!global.isNullOrBlank()) global else (Build.MODEL ?: "Android")
        } catch (_: Exception) {
            Build.MODEL ?: "Android"
        }
    }

    fun openDeck(auto: Boolean) {
        val i = Intent(this, DeckActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
            putExtra(DeckActivity.EXTRA_AUTO, auto)
        }
        startActivity(i)
    }

    private fun buildNotification(text: String): Notification {
        val openIntent = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        val stopRingIntent = PendingIntent.getService(
            this, 1, Intent(this, PhoneLinkService::class.java).setAction(ACTION_STOP_RING), PendingIntent.FLAG_IMMUTABLE
        )
        val lockIntent = PendingIntent.getService(
            this, 2, Intent(this, PhoneLinkService::class.java).setAction(ACTION_PC_LOCK), PendingIntent.FLAG_IMMUTABLE
        )
        val mediaIntent = PendingIntent.getService(
            this, 3, Intent(this, PhoneLinkService::class.java).setAction(ACTION_PC_MEDIA), PendingIntent.FLAG_IMMUTABLE
        )
        val clipIntent = PendingIntent.getService(
            this, 4, Intent(this, PhoneLinkService::class.java).setAction(ACTION_SEND_CLIP), PendingIntent.FLAG_IMMUTABLE
        )
        val deckIntent = PendingIntent.getService(
            this, 5, Intent(this, PhoneLinkService::class.java).setAction(ACTION_OPEN_DECK), PendingIntent.FLAG_IMMUTABLE
        )
        val stopMirrorIntent = PendingIntent.getService(
            this, 6, Intent(this, PhoneLinkService::class.java).setAction(ACTION_STOP_MIRROR), PendingIntent.FLAG_IMMUTABLE
        )
        val peer = peerDisplayName.ifEmpty { "PC" }
        val transport = transportText.ifEmpty { "Connecting…" }
        val title = if (connected.get()) "$peer · Connected" else "Sea Phone"
        val subtitle = if (connected.get()) transport else text
        val b = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_mirror)
            .setContentTitle(title)
            .setContentText(subtitle)
            .setSubText(if (connected.get()) text else null)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openIntent)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
        val mirroring = try { ::screenShare.isInitialized && screenShare.isActive } catch (_: Exception) { false }
        if (ringtone?.isPlaying == true) {
            b.addAction(0, "Stop Ringing", stopRingIntent)
        } else if (mirroring) {
            b.addAction(0, "Stop Mirror", stopMirrorIntent)
        }
        if (connected.get()) {
            b.addAction(0, "Lock PC", lockIntent)
            b.addAction(0, "Play/Pause", mediaIntent)
            b.addAction(0, "Send Clip", clipIntent)
            b.addAction(0, "Open Deck", deckIntent)
        }
        return b.build()
    }

    private fun updateNotification(text: String) {
        val nm = getSystemService(NotificationManager::class.java)
        nm.notify(NOTIF_ID, buildNotification(text))
    }
}
