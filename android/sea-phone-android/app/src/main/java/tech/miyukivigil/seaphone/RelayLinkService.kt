package tech.miyukivigil.seaphone

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.media.projection.MediaProjectionManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import java.util.UUID
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

data class RelayConfig(
    val relayUrl: String,
    val roomId: String,
    val roomToken: String,
    val roomSecretB64: String,
    val desktopId: String,
    val desktopName: String,
    val lanAddrs: List<String>,
)

data class DailyTideDay(
    val day: String,
    val usedMins: Int,
    val limitMins: Int,
    val isWeekend: Boolean,
)

data class RewardCatalogItem(
    val id: String,
    val title: String,
    val costPearls: Long,
)

data class LiveLinkState(
    val paired: Boolean = false,
    val relayConnected: Boolean = false,
    val desktopOnline: Boolean = false,
    val desktopName: String = "",
    val rttMs: Long = 0,
    val pcVolume: Int = 50,
    val pcMuted: Boolean = false,
    val mediaTitle: String = "",
    val mediaArtist: String = "",
    val mediaStatus: String = "",
    val lastActionFeedback: String = "",
    val castActive: Boolean = false,
    val castInfo: String = "Idle",
    val castFps: Int = 0,
    val castMbps: Float = 0f,
    val ringing: Boolean = false,
    val lastError: String = "",
    // Live Tok v2 theme synced from ~/.config/sea-shell/appearance.json
    val themeAccent: String = "#63c7dd",
    val themeLight: Boolean = false,
    val themeRadius: Int = 14,
    // Live Tide Pearls, Reef, Treat Jar & Encouragement state synced from sea-guardd
    val pearls: Long = 0,
    val lifetimePearls: Long = 0,
    val streakDays: Int = 0,
    val bestStreak: Int = 0,
    val streakShields: Int = 0,
    val rank: String = "Driftwood",
    val nextRankPearls: Long = 50,
    val projectedPearlsToday: Long = 0,
    val projectedTierToday: String = "",
    val turnAwaysToday: Int = 0,
    val lifetimeTurnAways: Long = 0,
    val focusMinsToday: Int = 0,
    val weekReclaimedSecs: Long = 0,
    val reclaimedEquiv: String = "",
    val pinnedTitle: String = "Guilt-free movie night",
    val pinnedCost: Long = 40,
    val pinnedRewardId: String = "treat1",
    val badgesUnlocked: Int = 0,
    val badgesTotal: Int = 6,
    val unlockedBadges: List<String> = emptyList(),
    val dailyHistory: List<DailyTideDay> = emptyList(),
    val catalog: List<RewardCatalogItem> = emptyList(),
    val recoveryQuestTarget: Int = 0,
    val recoveryQuestFocusDone: Int = 0,
    // Built-in 25m Focus Timer state
    val focusRunning: Boolean = false,
    val focusRemainingSecs: Int = 0,
    // Live activity feed for the Status / Notifications tab
    val recentEvents: List<String> = emptyList(),
)

/**
 * Always-on Cloudflare Durable Object WebSocket link (works on 5G, Wi-Fi, anywhere).
 * Handles E2EE PC controls with ACKs, live PC media/volume state, clipboard/URL handoff,
 * Sea Guard shared-pool sync, and direct zero-hop Rust screen cast signaling.
 */
class RelayLinkService : Service() {

    companion object {
        const val DEFAULT_RELAY_URL = "https://sea-relay.miyukivigil.workers.dev"
        const val CHANNEL_ID = "sea_link_v2"
        const val NOTIF_ID = 7200
        const val ACTION_START = "tech.miyukivigil.seaphone.RELAY_START"
        const val ACTION_PROJECTION = "tech.miyukivigil.seaphone.RELAY_PROJECTION"
        const val ACTION_STOP_CAST = "tech.miyukivigil.seaphone.RELAY_STOP_CAST"
        const val ACTION_STOP_RING = "tech.miyukivigil.seaphone.RELAY_STOP_RING"
        const val ACTION_NOTIF_LOCK_PC = "tech.miyukivigil.seaphone.NOTIF_LOCK_PC"
        const val ACTION_NOTIF_PEEK = "tech.miyukivigil.seaphone.NOTIF_PEEK"
        const val ACTION_CLAIM_MICRO_WIN = "tech.miyukivigil.seaphone.CLAIM_MICRO_WIN"
        const val ACTION_STOP_FOCUS = "tech.miyukivigil.seaphone.STOP_FOCUS"
        private const val RING_NOTIF_ID = 7201
        private const val NUDGE_NOTIF_ID = 7202
        private const val NUDGE_CHANNEL_ID = "sea_guard_nudges"

        private const val PREFS = "sea_link_v2_prefs"

        fun isMindfulPauseEnabled(ctx: Context): Boolean =
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean("mindful_pause_enabled", true)

        fun setMindfulPauseEnabled(ctx: Context, enabled: Boolean) {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putBoolean("mindful_pause_enabled", enabled)
                .apply()
        }

        @Volatile
        var instance: RelayLinkService? = null
            private set

        @Volatile
        var state: LiveLinkState = LiveLinkState()
            private set

        private val listeners = java.util.concurrent.CopyOnWriteArraySet<() -> Unit>()

        fun addListener(l: () -> Unit) { listeners.add(l) }
        fun removeListener(l: () -> Unit) { listeners.remove(l) }
        private fun emitState(newState: LiveLinkState) {
            state = newState
            for (l in listeners) l.invoke()
        }

        fun loadConfig(ctx: Context): RelayConfig? {
            val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val roomId = p.getString("room_id", null) ?: return null
            val token = p.getString("room_token", null) ?: return null
            val secret = p.getString("room_secret_b64", null) ?: return null
            val lans = (p.getString("lan_addrs", "") ?: "")
                .split(",")
                .map { it.trim() }
                .filter { it.isNotEmpty() }
            return RelayConfig(
                relayUrl = p.getString("relay_url", DEFAULT_RELAY_URL) ?: DEFAULT_RELAY_URL,
                roomId = roomId,
                roomToken = token,
                roomSecretB64 = secret,
                desktopId = p.getString("desktop_id", "") ?: "",
                desktopName = p.getString("desktop_name", "sea-shell") ?: "sea-shell",
                lanAddrs = lans,
            )
        }

        fun saveConfig(ctx: Context, cfg: RelayConfig) {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("relay_url", cfg.relayUrl)
                .putString("room_id", cfg.roomId)
                .putString("room_token", cfg.roomToken)
                .putString("room_secret_b64", cfg.roomSecretB64)
                .putString("desktop_id", cfg.desktopId)
                .putString("desktop_name", cfg.desktopName)
                .putString("lan_addrs", cfg.lanAddrs.joinToString(","))
                .apply()
        }

        fun clearConfig(ctx: Context) {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
            instance?.reconnectNow()
        }

        fun claimPairingCode(
            ctx: Context,
            relayUrlRaw: String,
            codeRaw: String,
            onResult: (ok: Boolean, message: String) -> Unit,
        ) {
            val relayUrl = relayUrlRaw.trim().trimEnd('/').ifEmpty { DEFAULT_RELAY_URL }
            val code = codeRaw.trim().uppercase().replace(Regex("[^A-Z0-9]"), "")
            if (code.length < 4) {
                onResult(false, "Enter the 6-character code from sea-shell Settings")
                return
            }
            Thread({
                try {
                    val client = OkHttpClient.Builder()
                        .connectTimeout(8, TimeUnit.SECONDS)
                        .readTimeout(8, TimeUnit.SECONDS)
                        .build()
                    val body = JSONObject().put("code", code).toString()
                        .toRequestBody("application/json".toMediaType())
                    val req = Request.Builder()
                        .url("$relayUrl/v2/pair/claim")
                        .post(body)
                        .build()
                    client.newCall(req).execute().use { resp ->
                        val raw = resp.body?.string() ?: "{}"
                        val j = JSONObject(raw)
                        if (!resp.isSuccessful || !j.optBoolean("ok", false)) {
                            val err = j.optString("error", "Pairing failed (HTTP ${resp.code})")
                            Handler(Looper.getMainLooper()).post { onResult(false, err) }
                            return@Thread
                        }
                        val t = j.getJSONObject("ticket")
                        val lansArr = t.optJSONArray("lan_addrs") ?: JSONArray()
                        val lans = (0 until lansArr.length()).mapNotNull { lansArr.optString(it).takeIf { s -> s.isNotBlank() } }
                        val cfg = RelayConfig(
                            relayUrl = relayUrl,
                            roomId = t.getString("room_id"),
                            roomToken = t.getString("room_token"),
                            roomSecretB64 = t.getString("room_secret_b64"),
                            desktopId = t.optString("desktop_id", ""),
                            desktopName = t.optString("desktop_name", "sea-shell"),
                            lanAddrs = lans,
                        )
                        saveConfig(ctx, cfg)
                        val svcIntent = Intent(ctx, RelayLinkService::class.java).setAction(ACTION_START)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            ctx.startForegroundService(svcIntent)
                        } else {
                            ctx.startService(svcIntent)
                        }
                        instance?.reconnectNow()
                        Handler(Looper.getMainLooper()).post {
                            onResult(true, "Paired with ${cfg.desktopName}!")
                        }
                    }
                } catch (e: Throwable) {
                    Handler(Looper.getMainLooper()).post {
                        onResult(false, "Relay error: ${e.message ?: e.javaClass.simpleName}")
                    }
                }
            }, "sea-link-pair").start()
        }
    }

    private val client = OkHttpClient.Builder()
        .pingInterval(45, TimeUnit.SECONDS)
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(0, TimeUnit.MILLISECONDS)
        .build()

    private val mainHandler = Handler(Looper.getMainLooper())
    private val running = AtomicBoolean(false)
    @Volatile private var ws: WebSocket? = null
    @Volatile private var lastPingSentMs: Long = 0L
    @Volatile private var lastPongRxMs: Long = 0L
    @Volatile private var lastTelemetryKey: String = ""
    @Volatile private var lastTelemetrySentMs: Long = 0L
    @Volatile private var lastUsageSentJson: String = ""
    @Volatile private var pendingCastConfig: JSONObject? = null
    private var ringtone: Ringtone? = null
    private lateinit var castClient: DirectCastClient

    private val periodicTask = object : Runnable {
        override fun run() {
            if (!running.get()) return
            // Dead-socket watchdog (catches half-open 5G/LTE NAT drops!)
            val now = System.currentTimeMillis()
            if (ws != null && lastPingSentMs > 0 && lastPongRxMs < lastPingSentMs && (now - lastPingSentMs) > 65_000L) {
                android.util.Log.w("RelayLink", "WebSocket stalled on mobile/Wi-Fi, reconnecting…")
                ws?.cancel()
                ws = null
                connectIfPaired()
            } else if (ws == null) {
                connectIfPaired()
            }
            // Delta-only telemetry & usage sync + zero-cost static "ping" (no DO wakeup!)
            sendTelemetry(force = false)
            sendGuardUsageSync(force = false)
            sendPing()
            updateLiveNotification()
            mainHandler.postDelayed(this, 60_000L)
        }
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        ensureNotifChannel()
        castClient = DirectCastClient(this) { active, info, fps, mbps ->
            emitState(state.copy(castActive = active, castInfo = info, castFps = fps, castMbps = mbps))
        }
        val savedThemePrefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        emitState(
            state.copy(
                themeAccent = savedThemePrefs.getString("theme_accent", "#63c7dd") ?: "#63c7dd",
                themeLight = savedThemePrefs.getBoolean("theme_light", false),
                themeRadius = savedThemePrefs.getInt("theme_radius", 14),
            )
        )
        running.set(true)
        mainHandler.postDelayed(periodicTask, 5_000L)
    }

    private fun recordEvent(text: String) {
        val stamp = java.text.SimpleDateFormat("HH:mm", java.util.Locale.US).format(java.util.Date())
        val updated = (listOf("$stamp · $text") + state.recentEvents).take(20)
        emitState(state.copy(recentEvents = updated))
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForegroundSafe(withProjection = intent?.action == ACTION_PROJECTION)
        when (intent?.action) {
            ACTION_PROJECTION -> {
                val resCode = intent.getIntExtra("result_code", 0)
                @Suppress("DEPRECATION")
                val data = intent.getParcelableExtra<Intent>("data")
                if (resCode != 0 && data != null) {
                    val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                    mpm.getMediaProjection(resCode, data)?.let { mp ->
                        castClient.setProjection(mp)
                        val maxDim = intent.getIntExtra("max_dim", 1280)
                        val fps = intent.getIntExtra("fps", 60)
                        val bitrate = intent.getIntExtra("bitrate", 8000)
                        val hevc = intent.getBooleanExtra("hevc", false)
                        val audio = intent.getBooleanExtra("audio", false)
                        val cfg = loadConfig(this)
                        val hosts = cfg?.lanAddrs ?: emptyList()
                        // Ask PC to auto-open sea-cast-view if not already running!
                        sendE2ee(
                            "*",
                            JSONObject()
                                .put("type", "cast_open_viewer")
                                .put("max_dim", maxDim)
                                .put("fps", fps)
                                .put("bitrate_kbps", bitrate)
                                .put("hevc", hevc)
                                .put("audio", audio)
                        )
                        castClient.start(hosts, 17170, maxDim, fps, bitrate, hevc, audio)
                    }
                }
            }
            ACTION_STOP_CAST -> castClient.stop()
            ACTION_STOP_RING -> stopRing()
            ACTION_NOTIF_LOCK_PC -> {
                sendPcAction("lock")
                recordEvent("Sent Lock PC from notification")
            }
            ACTION_NOTIF_PEEK -> {
                if (GuardEngine.startInfoPeek(this)) {
                    recordEvent("Started 5-minute Info Peek")
                    updateLiveNotification()
                }
            }
            ACTION_CLAIM_MICRO_WIN -> {
                sendGuardMicroWin()
                try { getSystemService(NotificationManager::class.java).cancel(NUDGE_NOTIF_ID) } catch (_: Throwable) {}
                RemoteControlService.instance?.goHomeNow()
            }
            ACTION_STOP_FOCUS -> stopFocusTimer()
            else -> connectIfPaired()
        }
        return START_STICKY
    }

    override fun onDestroy() {
        running.set(false)
        mainHandler.removeCallbacks(periodicTask)
        castClient.stop()
        ws?.close(1000, "service stopped")
        ws = null
        instance = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    fun hasCastProjection(): Boolean = castClient.hasProjection

    fun startLocalCast(maxDim: Int, fps: Int, bitrate: Int, hevc: Boolean, audio: Boolean) {
        val cfg = loadConfig(this) ?: return
        sendE2ee(
            "*",
            JSONObject()
                .put("type", "cast_open_viewer")
                .put("max_dim", maxDim)
                .put("fps", fps)
                .put("bitrate_kbps", bitrate)
                .put("hevc", hevc)
                .put("audio", audio)
        )
        castClient.start(cfg.lanAddrs, 17170, maxDim, fps, bitrate, hevc, audio)
    }

    fun stopLocalCast() {
        castClient.stop()
    }

    fun reconnectNow() {
        ws?.cancel()
        ws = null
        connectIfPaired()
    }

    private fun connectIfPaired() {
        val cfg = loadConfig(this)
        if (cfg == null) {
            emitState(LiveLinkState(paired = false))
            return
        }
        emitState(state.copy(paired = true, desktopName = cfg.desktopName))
        if (ws != null) return

        val wsBase = cfg.relayUrl.trimEnd('/')
            .replaceFirst("https://", "wss://")
            .replaceFirst("http://", "ws://")
        val myId = GuardEngine.deviceId(this)
        val myName = Build.MODEL.ifBlank { "Android" }
        val url = "$wsBase/v2/room/${cfg.roomId}/ws" +
            "?token=${URLEncoder.encode(cfg.roomToken, "UTF-8")}" +
            "&device_id=${URLEncoder.encode(myId, "UTF-8")}" +
            "&device_type=phone" +
            "&name=${URLEncoder.encode(myName, "UTF-8")}"

        val req = Request.Builder().url(url).build()
        ws = client.newWebSocket(req, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                android.util.Log.i("RelayLink", "Connected to Cloudflare Relay")
                lastPongRxMs = System.currentTimeMillis()
                emitState(state.copy(paired = true, relayConnected = true, lastError = ""))
                sendPing()
                sendTelemetry(force = true)
                sendGuardUsageSync(force = true)
                sendE2ee("*", JSONObject().put("type", "pc_state_request"))
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                handleIncomingText(text)
            }

            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                android.util.Log.w("RelayLink", "Relay closed: $code $reason")
                ws = null
                emitState(state.copy(relayConnected = false, desktopOnline = false))
                scheduleReconnect()
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                android.util.Log.e("RelayLink", "Relay failure: ${t.message}")
                ws = null
                emitState(state.copy(relayConnected = false, desktopOnline = false, lastError = t.message ?: "Disconnected"))
                scheduleReconnect()
            }
        })
    }

    private fun scheduleReconnect() {
        if (!running.get() || loadConfig(this) == null) return
        mainHandler.postDelayed({ connectIfPaired() }, 3000L)
    }

    private fun handleIncomingText(text: String) {
        // Handle zero-cost Cloudflare WebSocket Hibernation auto-response "pong"
        if (text == "pong") {
            lastPongRxMs = System.currentTimeMillis()
            if (lastPingSentMs > 0) {
                val rtt = (lastPongRxMs - lastPingSentMs).coerceAtLeast(1)
                emitState(state.copy(rttMs = rtt))
            }
            return
        }
        val msg = try { JSONObject(text) } catch (_: Throwable) { return }
        when (msg.optString("type")) {
            "pong" -> {
                lastPongRxMs = System.currentTimeMillis()
                if (lastPingSentMs > 0) {
                    val rtt = (lastPongRxMs - lastPingSentMs).coerceAtLeast(1)
                    emitState(state.copy(rttMs = rtt))
                }
            }
            "presence" -> {
                val arr = msg.optJSONArray("peers") ?: return
                var pcOnline = false
                var pcName = state.desktopName
                var newLans: List<String>? = null
                for (i in 0 until arr.length()) {
                    val p = arr.optJSONObject(i) ?: continue
                    if (p.optString("device_type") == "desktop") {
                        pcOnline = true
                        pcName = p.optString("device_name", pcName)
                        val la = p.optJSONArray("lan_addrs")
                        if (la != null && la.length() > 0) {
                            newLans = (0 until la.length()).mapNotNull { la.optString(it).takeIf { s -> s.isNotBlank() } }
                        }
                    }
                }
                if (newLans != null) {
                    loadConfig(this)?.let { cfg ->
                        saveConfig(this, cfg.copy(desktopName = pcName, lanAddrs = newLans))
                    }
                }
                emitState(state.copy(desktopOnline = pcOnline, desktopName = pcName))
            }
            "guard_policy_sync" -> {
                val pJson = msg.optString("policy_json", "")
                if (pJson.isNotEmpty()) {
                    GuardEngine.applySyncedPolicy(this, pJson)
                    sendGuardUsageSync()
                    emitState(state.copy())
                }
            }
            "guard_usage_sync" -> {
                val day = msg.optString("day", "")
                val devs = msg.optJSONObject("devices") ?: return
                val map = mutableMapOf<String, Long>()
                val keys = devs.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    map[k] = devs.optLong(k, 0L)
                }
                if (day.isNotEmpty()) {
                    GuardEngine.mergeRemoteUsage(this, day, map)
                    emitState(state.copy())
                }
            }
            "e2ee" -> {
                val cfg = loadConfig(this) ?: return
                val plain = RelayCrypto.decrypt(
                    cfg.roomSecretB64,
                    msg.optString("nonce"),
                    msg.optString("ct"),
                ) ?: return
                val inner = try { JSONObject(String(plain, Charsets.UTF_8)) } catch (_: Throwable) { return }
                handleE2eeMessage(inner)
            }
        }
    }

    private fun handleE2eeMessage(inner: JSONObject) {
        when (inner.optString("type")) {
            "pc_action_result" -> {
                val ok = inner.optBoolean("ok", false)
                val m = inner.optString("message", if (ok) "Done" else "Failed")
                val fb = if (ok) "✓ $m" else "✗ $m"
                emitState(state.copy(lastActionFeedback = fb))
                recordEvent(fb)
            }
            "theme_sync" -> {
                val accent = inner.optString("accent", "#63c7dd")
                val light = inner.optString("mode", "dark") == "light"
                val rad = inner.optInt("radius", 14)
                getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                    .putString("theme_accent", accent)
                    .putBoolean("theme_light", light)
                    .putInt("theme_radius", rad)
                    .apply()
                emitState(state.copy(themeAccent = accent, themeLight = light, themeRadius = rad))
            }
            "guard_rewards_sync" -> {
                val histArr = inner.optJSONArray("daily_history")
                val histList = mutableListOf<DailyTideDay>()
                if (histArr != null) {
                    for (i in 0 until histArr.length()) {
                        val o = histArr.optJSONObject(i) ?: continue
                        histList.add(
                            DailyTideDay(
                                day = o.optString("day", ""),
                                usedMins = (o.optLong("used_secs", 0L) / 60L).toInt(),
                                limitMins = (o.optLong("limit_secs", 7200L) / 60L).toInt().coerceAtLeast(1),
                                isWeekend = o.optBoolean("is_weekend", false),
                            )
                        )
                    }
                }
                val bArr = inner.optJSONArray("unlocked_badges")
                val badgeList = if (bArr != null) {
                    (0 until bArr.length()).mapNotNull { bArr.optString(it).takeIf { s -> s.isNotBlank() } }
                } else state.unlockedBadges

                val catArr = inner.optJSONArray("catalog")
                val catList = mutableListOf<RewardCatalogItem>()
                if (catArr != null) {
                    for (i in 0 until catArr.length()) {
                        val o = catArr.optJSONObject(i) ?: continue
                        catList.add(
                            RewardCatalogItem(
                                id = o.optString("id", ""),
                                title = o.optString("title", ""),
                                costPearls = o.optLong("cost_pearls", 0L),
                            )
                        )
                    }
                }
                val rq = inner.optJSONObject("recovery_quest")
                emitState(
                    state.copy(
                        pearls = inner.optLong("pearls", state.pearls),
                        lifetimePearls = inner.optLong("lifetime_pearls", state.lifetimePearls),
                        streakDays = inner.optInt("streak_days", state.streakDays),
                        bestStreak = inner.optInt("best_streak", state.bestStreak),
                        streakShields = inner.optInt("streak_shields", state.streakShields),
                        rank = inner.optString("rank", state.rank),
                        nextRankPearls = inner.optLong("next_rank_pearls", state.nextRankPearls),
                        projectedPearlsToday = inner.optLong("projected_pearls_today", state.projectedPearlsToday),
                        projectedTierToday = inner.optString("projected_tier_today", state.projectedTierToday),
                        turnAwaysToday = inner.optInt("turn_aways_today", state.turnAwaysToday),
                        lifetimeTurnAways = inner.optLong("lifetime_turn_aways", state.lifetimeTurnAways),
                        focusMinsToday = inner.optInt("focus_mins_today", state.focusMinsToday),
                        weekReclaimedSecs = inner.optLong("week_reclaimed_secs", state.weekReclaimedSecs),
                        reclaimedEquiv = inner.optString("reclaimed_equiv", state.reclaimedEquiv),
                        pinnedTitle = inner.optString("pinned_title", state.pinnedTitle),
                        pinnedCost = inner.optLong("pinned_cost", state.pinnedCost),
                        pinnedRewardId = inner.optString("pinned_reward_id", state.pinnedRewardId),
                        badgesUnlocked = inner.optInt("badges_unlocked", badgeList.size),
                        badgesTotal = inner.optInt("badges_total", 6),
                        unlockedBadges = badgeList,
                        dailyHistory = if (histList.isNotEmpty()) histList else state.dailyHistory,
                        catalog = if (catList.isNotEmpty()) catList else state.catalog,
                        recoveryQuestTarget = rq?.optInt("target_streak", 0) ?: 0,
                        recoveryQuestFocusDone = rq?.optInt("focus_sessions_done", 0) ?: 0,
                    )
                )
                updateLiveNotification()
            }
            "pc_state" -> {
                emitState(
                    state.copy(
                        pcVolume = inner.optInt("volume", state.pcVolume).coerceIn(0, 100),
                        pcMuted = inner.optBoolean("muted", state.pcMuted),
                        mediaTitle = inner.optString("media_title", ""),
                        mediaArtist = inner.optString("media_artist", ""),
                        mediaStatus = inner.optString("media_status", ""),
                    )
                )
            }
            "ring" -> {
                if (inner.optBoolean("start", true)) startRing() else stopRing()
            }
            "clipboard" -> {
                val txt = inner.optString("text", "")
                if (txt.isNotEmpty()) {
                    mainHandler.post {
                        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                        cm?.setPrimaryClip(ClipData.newPlainText("Sea Link", txt))
                    }
                }
            }
            "open_url" -> {
                val u = inner.optString("url", "")
                if (u.startsWith("http://") || u.startsWith("https://")) {
                    mainHandler.post {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        } catch (_: Throwable) {
                        }
                    }
                }
            }
            "cast_start" -> {
                val la = inner.optJSONArray("lan_addrs")
                val hosts = if (la != null) (0 until la.length()).mapNotNull { la.optString(it).takeIf { s -> s.isNotBlank() } }
                            else loadConfig(this)?.lanAddrs ?: emptyList()
                val port = inner.optInt("cast_port", 17170)
                val maxDim = inner.optInt("max_dim", 1280)
                val fps = inner.optInt("fps", 60)
                val bitrate = inner.optInt("bitrate_kbps", 8000)
                val hevc = inner.optBoolean("hevc", false)
                val audio = inner.optBoolean("audio", false)
                if (castClient.hasProjection) {
                    castClient.start(hosts, port, maxDim, fps, bitrate, hevc, audio)
                } else {
                    pendingCastConfig = inner
                    emitState(state.copy(castInfo = "PC requested cast — tap 'Start Cast' in Cast tab"))
                }
            }
            "cast_stop" -> castClient.stop()
        }
    }

    fun sendPcAction(action: String) {
        val reqId = UUID.randomUUID().toString().take(8)
        sendE2ee(
            "*",
            JSONObject()
                .put("type", "pc_action")
                .put("req_id", reqId)
                .put("action", action)
        )
    }

    fun sendClipboardToPc(text: String) {
        sendE2ee("*", JSONObject().put("type", "clipboard").put("text", text))
    }

    fun sendOpenUrlToPc(url: String) {
        val clean = url.trim()
        val fixed = if (clean.startsWith("http://") || clean.startsWith("https://")) clean else "https://$clean"
        sendE2ee("*", JSONObject().put("type", "open_url").put("url", fixed))
    }

    fun sendGuardUsageSync(force: Boolean = false) {
        val s = ws ?: return
        val payload = GuardEngine.buildUsageSyncPayload(this).toString()
        if (!force && payload == lastUsageSentJson) return
        lastUsageSentJson = payload
        s.send(payload)
    }

    fun sendGuardTurnAway() {
        sendE2ee("*", JSONObject().put("type", "guard_turn_away"))
        recordEvent("Skipped impulse scroll · +2 Pearls")
    }

    fun sendGuardMicroWin() {
        sendE2ee("*", JSONObject().put("type", "guard_micro_win"))
        recordEvent("Closed on your timer · +3 Pearls")
    }

    fun sendGuardFocusComplete(mins: Int = 25) {
        sendE2ee("*", JSONObject().put("type", "guard_focus_complete").put("mins", mins))
        recordEvent("Focus session (${mins}m) · +5 Pearls")
    }

    fun sendGuardPinReward(rewardId: String) {
        sendE2ee("*", JSONObject().put("type", "guard_pin_reward").put("reward_id", rewardId))
        recordEvent("Updated pinned Treat Jar goal")
    }

    fun sendGuardAddReward(title: String, costPearls: Long) {
        sendE2ee("*", JSONObject().put("type", "guard_add_reward").put("title", title).put("cost_pearls", costPearls))
        recordEvent("Added treat: $title ($costPearls Pearls)")
    }

    fun sendGuardRedeem(rewardId: String) {
        sendE2ee("*", JSONObject().put("type", "guard_redeem").put("reward_id", rewardId))
        recordEvent("Redeemed Tide Pearl treat")
    }

    private var focusTotalMins: Int = 25
    private val focusTicker = object : Runnable {
        override fun run() {
            if (!state.focusRunning) return
            val next = state.focusRemainingSecs - 1
            if (next <= 0) {
                emitState(state.copy(focusRunning = false, focusRemainingSecs = 0))
                sendGuardFocusComplete(focusTotalMins)
                postEncouragementNotif(
                    "Focus Complete · +5 Pearls!",
                    "You finished ${focusTotalMins}m of calm focus. Your Coastal Reef is thriving!",
                    withMicroWinAction = false,
                )
                updateLiveNotification()
            } else {
                emitState(state.copy(focusRemainingSecs = next))
                if (next % 15 == 0) updateLiveNotification()
                mainHandler.postDelayed(this, 1000L)
            }
        }
    }

    fun startFocusTimer(mins: Int = 25) {
        mainHandler.removeCallbacks(focusTicker)
        focusTotalMins = mins.coerceIn(5, 90)
        emitState(state.copy(focusRunning = true, focusRemainingSecs = focusTotalMins * 60))
        recordEvent("Started ${focusTotalMins}m Focus timer")
        updateLiveNotification()
        mainHandler.postDelayed(focusTicker, 1000L)
    }

    fun stopFocusTimer() {
        mainHandler.removeCallbacks(focusTicker)
        if (state.focusRunning) {
            emitState(state.copy(focusRunning = false, focusRemainingSecs = 0))
            updateLiveNotification()
        }
    }

    fun postEncouragementNotif(title: String, body: String, withMicroWinAction: Boolean) {
        try {
            val openPi = PendingIntent.getActivity(
                this, 20, Intent(this, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val b = NotificationCompat.Builder(this, NUDGE_CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_link)
                .setContentTitle(title)
                .setContentText(body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(openPi)
            if (withMicroWinAction) {
                val claimPi = PendingIntent.getService(
                    this, 21,
                    Intent(this, RelayLinkService::class.java).setAction(ACTION_CLAIM_MICRO_WIN),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                )
                b.addAction(0, "Close & Claim +3 Pearls", claimPi)
            }
            getSystemService(NotificationManager::class.java).notify(NUDGE_NOTIF_ID, b.build())
        } catch (_: Throwable) {
        }
    }

    private fun sendPing() {
        val s = ws ?: return
        lastPingSentMs = System.currentTimeMillis()
        // Static "ping" triggers Cloudflare WebSocket Hibernation auto-response ("pong") with 0 DO wakeups!
        s.send("ping")
    }

    private fun sendTelemetry(force: Boolean = false) {
        val bm = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = bm?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = bm?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
        val pct = if (level >= 0 && scale > 0) (level * 100) / scale else -1
        val status = bm?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
        val charging = status == BatteryManager.BATTERY_STATUS_CHARGING || status == BatteryManager.BATTERY_STATUS_FULL
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
        val caps = cm?.getNetworkCapabilities(cm.activeNetwork)
        val net = when {
            caps == null -> "Offline"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "5G/Mobile"
            else -> "Online"
        }
        val key = "$pct|$charging|$net|${castClient.isActive}"
        val now = System.currentTimeMillis()
        if (!force && key == lastTelemetryKey && (now - lastTelemetrySentMs) < 300_000L) return
        lastTelemetryKey = key
        lastTelemetrySentMs = now
        sendE2ee(
            "*",
            JSONObject()
                .put("type", "telemetry")
                .put("battery", pct)
                .put("charging", charging)
                .put("network", net)
                .put("casting", castClient.isActive)
        )
    }

    private fun sendE2ee(to: String, inner: JSONObject) {
        val s = ws ?: return
        val cfg = loadConfig(this) ?: return
        val (nonce, ct) = RelayCrypto.encrypt(cfg.roomSecretB64, inner.toString().toByteArray(Charsets.UTF_8))
        val env = JSONObject()
            .put("type", "e2ee")
            .put("to", to)
            .put("nonce", nonce)
            .put("ct", ct)
        s.send(env.toString())
    }

    private val stopRingAuto = Runnable { stopRing() }

    private fun startRing() {
        stopRing()
        try {
            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ringtone = RingtoneManager.getRingtone(this, uri)?.apply {
                audioAttributes = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                play()
            }
            emitState(state.copy(ringing = true))
            mainHandler.removeCallbacks(stopRingAuto)
            mainHandler.postDelayed(stopRingAuto, 15_000L)

            val stopPi = PendingIntent.getService(
                this, 1,
                Intent(this, RelayLinkService::class.java).setAction(ACTION_STOP_RING),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            val nm = getSystemService(NotificationManager::class.java)
            val n = NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.drawable.ic_link)
                .setContentTitle("Find My Phone")
                .setContentText("Tap here to stop ringing")
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setAutoCancel(true)
                .setContentIntent(stopPi)
                .addAction(0, "Stop Ringing", stopPi)
                .build()
            nm.notify(RING_NOTIF_ID, n)
        } catch (_: Throwable) {
        }
    }

    fun stopRing() {
        mainHandler.removeCallbacks(stopRingAuto)
        try { ringtone?.stop() } catch (_: Throwable) {}
        ringtone = null
        try { getSystemService(NotificationManager::class.java).cancel(RING_NOTIF_ID) } catch (_: Throwable) {}
        if (state.ringing) emitState(state.copy(ringing = false))
    }

    private fun ensureNotifChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Sea Link v2", NotificationManager.IMPORTANCE_LOW)
            )
            nm.createNotificationChannel(
                NotificationChannel(NUDGE_CHANNEL_ID, "Sea Guard Encouragement", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
    }

    private fun buildLiveNotification(): Notification {
        val openIntent = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val lockPi = PendingIntent.getService(
            this, 11, Intent(this, RelayLinkService::class.java).setAction(ACTION_NOTIF_LOCK_PC),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val peekPi = PendingIntent.getService(
            this, 12, Intent(this, RelayLinkService::class.java).setAction(ACTION_NOTIF_PEEK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val st = state
        val guard = GuardEngine.snapshot(this)
        val pcTitle = when {
            st.desktopOnline -> "${st.desktopName.ifEmpty { "PC" }} Online${if (st.rttMs > 0) " · ${st.rttMs}ms" else ""}"
            st.relayConnected -> "Cloudflare Relay Connected"
            st.paired -> "Reconnecting to Relay…"
            else -> "Not Paired"
        }
        val usedM = guard.totalUsedSecs / 60
        val limM = guard.dailyLimitSecs / 60
        val remM = guard.remainingSecs / 60
        val poolLine = when {
            st.focusRunning -> "Focus running: ${st.focusRemainingSecs / 60}m ${st.focusRemainingSecs % 60}s left (+5 Pearls)"
            guard.weekendFreeActive -> "Unlimited today (Weekend) · ${usedM}m used"
            guard.peekActive -> guard.reason
            guard.locked -> "Wind-down · ${guard.reason}"
            else -> "${remM}m left (${usedM}m / ${limM}m) · Curfew ${guard.curfewStart}–${guard.curfewEnd}"
        }
        val pearlLine = "${st.pearls} Pearls · ${st.streakDays}d streak · +${st.projectedPearlsToday} tonight (${st.rank})"

        val b = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_link)
            .setContentTitle("Sea Link · $pcTitle")
            .setContentText(poolLine)
            .setStyle(NotificationCompat.BigTextStyle().bigText("$poolLine\n$pearlLine"))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openIntent)
        if (st.desktopOnline) {
            b.addAction(0, "Lock PC", lockPi)
        }
        if (guard.locked && guard.peeksLeftToday > 0) {
            b.addAction(0, "5m Peek (${guard.peeksLeftToday})", peekPi)
        }
        return b.build()
    }

    private fun updateLiveNotification() {
        try {
            getSystemService(NotificationManager::class.java).notify(NOTIF_ID, buildLiveNotification())
        } catch (_: Throwable) {
        }
    }

    private fun startForegroundSafe(withProjection: Boolean) {
        val notif = buildLiveNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val type = if (withProjection) {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            } else {
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            }
            startForeground(NOTIF_ID, notif, type)
        } else {
            startForeground(NOTIF_ID, notif)
        }
    }
}
