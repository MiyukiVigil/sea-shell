package tech.miyukivigil.seaphone

import android.content.Context
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

data class GuardPolicy(
    val version: Long = 1L,
    val enabled: Boolean = true,
    val dailyLimitSecs: Long = 7200L,
    val curfewStartMin: Int = 19 * 60, // 19:00
    val curfewEndMin: Int = 7 * 60,    // 07:00
    val resetHour: Int = 7,
    val weekendFree: Boolean = true,
    val infoPeeksPerDay: Int = 2,
    val androidPackages: Set<String> = setOf(
        "com.zhiliaoapp.musically",
        "com.ss.android.ugc.trill",
        "com.instagram.android",
        "com.reddit.frontpage",
        "com.twitter.android",
    ),
    val domains: Set<String> = setOf(
        "tiktok.com",
        "instagram.com",
        "reddit.com",
        "x.com",
        "twitter.com",
    ),
    val urlPaths: Set<String> = setOf(
        "youtube.com/shorts",
        "instagram.com/reels",
    ),
    val masterKeyHash: String = "",
)

data class GuardSnapshot(
    val enabled: Boolean,
    val locked: Boolean,
    val curfewActive: Boolean,
    val budgetExhausted: Boolean,
    val reason: String,
    val totalUsedSecs: Long,
    val dailyLimitSecs: Long,
    val remainingSecs: Long,
    val curfewStart: String,
    val curfewEnd: String,
    val day: String,
    val devices: Map<String, Long>,
    val hasMasterKey: Boolean,
    val tempUnlockedUntilMs: Long,
    val weekendFreeActive: Boolean = false,
    val peekActive: Boolean = false,
    val peeksLeftToday: Int = 2,
)

object GuardEngine {
    private const val PREFS = "sea_guard_prefs"
    private const val KEY_POLICY = "policy_json"
    private const val KEY_USAGE_DAY = "usage_day"
    private const val KEY_USAGE_MAP = "usage_devices_json"
    private const val KEY_DEVICE_ID = "guard_device_id"
    private const val KEY_TEMP_UNLOCK = "temp_unlock_until_ms"
    private const val KEY_PEEK_DAY = "peek_day"
    private const val KEY_PEEKS_USED = "peeks_used"
    private const val KEY_PEEK_UNTIL = "peek_until_ms"

    @Volatile
    private var cachedPolicy: GuardPolicy? = null

    @Volatile
    private var cachedDay: String? = null

    @Volatile
    private var cachedDevices: MutableMap<String, Long>? = null

    private val lock = Any()

    fun deviceId(ctx: Context): String {
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val existing = prefs.getString(KEY_DEVICE_ID, null)
        if (!existing.isNullOrBlank()) return existing
        val id = try {
            "android-" + TlsIdentity.deviceId(ctx).take(12)
        } catch (_: Throwable) {
            "android-" + java.util.UUID.randomUUID().toString().take(12)
        }
        prefs.edit().putString(KEY_DEVICE_ID, id).apply()
        return id
    }

    fun getPolicy(ctx: Context): GuardPolicy = synchronized(lock) {
        cachedPolicy?.let { return it }
        val raw = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY_POLICY, null)
        val p = if (raw.isNullOrBlank()) GuardPolicy() else parsePolicyJson(raw)
        cachedPolicy = p
        p
    }

    fun applySyncedPolicy(ctx: Context, policyJson: String): GuardPolicy = synchronized(lock) {
        val incoming = parsePolicyJson(policyJson)
        val current = getPolicy(ctx)
        // Only accept policy with higher/equal version or if we haven't synced yet.
        if (incoming.version >= current.version || current.masterKeyHash.isEmpty()) {
            cachedPolicy = incoming
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_POLICY, policyJson)
                .apply()
            incoming
        } else {
            current
        }
    }

    fun currentDayKey(resetHour: Int): String {
        val cal = Calendar.getInstance()
        cal.add(Calendar.HOUR_OF_DAY, -resetHour)
        val y = cal.get(Calendar.YEAR)
        val m = cal.get(Calendar.MONTH) + 1
        val d = cal.get(Calendar.DAY_OF_MONTH)
        return String.format(Locale.US, "%04d-%02d-%02d", y, m, d)
    }

    private fun currentMinuteOfDay(): Int {
        val cal = Calendar.getInstance()
        return cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
    }

    private fun ensureUsageLoadedLocked(ctx: Context, resetHour: Int): MutableMap<String, Long> {
        val today = currentDayKey(resetHour)
        if (cachedDay == today && cachedDevices != null) {
            return cachedDevices!!
        }
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val savedDay = prefs.getString(KEY_USAGE_DAY, null)
        val map = mutableMapOf<String, Long>()
        if (savedDay == today) {
            val raw = prefs.getString(KEY_USAGE_MAP, "{}") ?: "{}"
            try {
                val obj = JSONObject(raw)
                val keys = obj.keys()
                while (keys.hasNext()) {
                    val k = keys.next()
                    map[k] = obj.optLong(k, 0L).coerceAtLeast(0L)
                }
            } catch (_: Throwable) {
            }
        } else {
            prefs.edit()
                .putString(KEY_USAGE_DAY, today)
                .putString(KEY_USAGE_MAP, "{}")
                .apply()
        }
        cachedDay = today
        cachedDevices = map
        return map
    }

    private fun saveUsageLocked(ctx: Context, day: String, map: Map<String, Long>) {
        val obj = JSONObject()
        for ((k, v) in map) obj.put(k, v)
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_USAGE_DAY, day)
            .putString(KEY_USAGE_MAP, obj.toString())
            .apply()
    }

    fun addLocalUsageSecs(ctx: Context, deltaSecs: Long): GuardSnapshot = synchronized(lock) {
        val p = getPolicy(ctx)
        val map = ensureUsageLoadedLocked(ctx, p.resetHour)
        val myId = deviceId(ctx)
        val cur = map[myId] ?: 0L
        map[myId] = cur + deltaSecs.coerceAtLeast(0L)
        saveUsageLocked(ctx, cachedDay!!, map)
        snapshotLocked(ctx, p, map)
    }

    fun mergeRemoteUsage(ctx: Context, day: String, remoteDevices: Map<String, Long>): GuardSnapshot =
        synchronized(lock) {
            val p = getPolicy(ctx)
            val map = ensureUsageLoadedLocked(ctx, p.resetHour)
            if (day == cachedDay) {
                var changed = false
                for ((dev, secs) in remoteDevices) {
                    val cur = map[dev] ?: 0L
                    if (secs > cur) {
                        map[dev] = secs
                        changed = true
                    }
                }
                if (changed) saveUsageLocked(ctx, cachedDay!!, map)
            }
            snapshotLocked(ctx, p, map)
        }

    fun buildUsageSyncPayload(ctx: Context): JSONObject = synchronized(lock) {
        val p = getPolicy(ctx)
        val map = ensureUsageLoadedLocked(ctx, p.resetHour)
        val devicesObj = JSONObject()
        for ((k, v) in map) devicesObj.put(k, v)
        JSONObject().apply {
            put("type", "guard_usage_sync")
            put("day", cachedDay ?: currentDayKey(p.resetHour))
            put("devices", devicesObj)
        }
    }

    fun snapshot(ctx: Context): GuardSnapshot = synchronized(lock) {
        val p = getPolicy(ctx)
        val map = ensureUsageLoadedLocked(ctx, p.resetHour)
        snapshotLocked(ctx, p, map)
    }

    private fun isWeekendNow(): Boolean {
        val dow = Calendar.getInstance().get(Calendar.DAY_OF_WEEK)
        return dow == Calendar.SATURDAY || dow == Calendar.SUNDAY
    }

    fun startInfoPeek(ctx: Context): Boolean = synchronized(lock) {
        val p = getPolicy(ctx)
        val today = currentDayKey(p.resetHour)
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val savedDay = prefs.getString(KEY_PEEK_DAY, "") ?: ""
        val used = if (savedDay == today) prefs.getInt(KEY_PEEKS_USED, 0) else 0
        if (used >= p.infoPeeksPerDay) return false
        val until = System.currentTimeMillis() + 5 * 60_000L
        prefs.edit()
            .putString(KEY_PEEK_DAY, today)
            .putInt(KEY_PEEKS_USED, used + 1)
            .putLong(KEY_PEEK_UNTIL, until)
            .apply()
        true
    }

    private fun snapshotLocked(
        ctx: Context,
        p: GuardPolicy,
        map: Map<String, Long>,
    ): GuardSnapshot {
        val total = map.values.sum()
        val remaining = (p.dailyLimitSecs - total).coerceAtLeast(0L)
        val nowMin = currentMinuteOfDay()
        val prefs = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val tempUntil = prefs.getLong(KEY_TEMP_UNLOCK, 0L)
        val nowMs = System.currentTimeMillis()
        val tempUnlocked = nowMs < tempUntil
        val today = cachedDay ?: currentDayKey(p.resetHour)
        val peekUntil = prefs.getLong(KEY_PEEK_UNTIL, 0L)
        val peekActive = nowMs < peekUntil
        val peeksUsed = if ((prefs.getString(KEY_PEEK_DAY, "") ?: "") == today) prefs.getInt(KEY_PEEKS_USED, 0) else 0
        val peeksLeft = (p.infoPeeksPerDay - peeksUsed).coerceAtLeast(0)
        val weekendActive = p.enabled && p.weekendFree && isWeekendNow()

        val curfew = p.enabled && !tempUnlocked && !weekendActive && !peekActive && isInCurfew(nowMin, p.curfewStartMin, p.curfewEndMin)
        val exhausted = p.enabled && !tempUnlocked && !weekendActive && !peekActive && total >= p.dailyLimitSecs
        val locked = p.enabled && !tempUnlocked && !weekendActive && !peekActive && (curfew || exhausted)
        val reason = when {
            !p.enabled -> "Disabled"
            tempUnlocked -> "Temporarily unlocked (Master Key)"
            weekendActive -> "Weekend free — no limit"
            peekActive -> "Info Peek active (${((peekUntil - nowMs) / 1000L) / 60}m left)"
            curfew -> "Night curfew until ${formatHm(p.curfewEndMin)}"
            exhausted -> "Daily ${p.dailyLimitSecs / 60}m limit reached"
            else -> "Active"
        }
        return GuardSnapshot(
            enabled = p.enabled,
            locked = locked,
            curfewActive = curfew,
            budgetExhausted = exhausted,
            reason = reason,
            totalUsedSecs = total,
            dailyLimitSecs = p.dailyLimitSecs,
            remainingSecs = remaining,
            curfewStart = formatHm(p.curfewStartMin),
            curfewEnd = formatHm(p.curfewEndMin),
            day = today,
            devices = map.toMap(),
            hasMasterKey = p.masterKeyHash.isNotBlank(),
            tempUnlockedUntilMs = if (tempUnlocked) tempUntil else 0L,
            weekendFreeActive = weekendActive,
            peekActive = peekActive,
            peeksLeftToday = peeksLeft,
        )
    }

    fun isTempUnlocked(ctx: Context): Boolean {
        val until = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getLong(KEY_TEMP_UNLOCK, 0L)
        return System.currentTimeMillis() < until
    }

    fun unlockWithMasterKey(ctx: Context, candidate: String, durationMinutes: Long = 15L): Boolean {
        val p = getPolicy(ctx)
        if (p.masterKeyHash.isBlank()) return false
        if (!verifyMasterKey(candidate, p.masterKeyHash)) return false
        val until = System.currentTimeMillis() + durationMinutes * 60_000L
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putLong(KEY_TEMP_UNLOCK, until)
            .apply()
        return true
    }

    fun isInCurfew(nowMin: Int, startMin: Int, endMin: Int): Boolean {
        val now = ((nowMin % 1440) + 1440) % 1440
        val s = ((startMin % 1440) + 1440) % 1440
        val e = ((endMin % 1440) + 1440) % 1440
        if (s == e) return false
        return if (s < e) now in s until e else (now >= s || now < e)
    }

    fun formatHm(mins: Int): String {
        val m = ((mins % 1440) + 1440) % 1440
        return String.format(Locale.US, "%02d:%02d", m / 60, m % 60)
    }

    fun isTargetPackage(ctx: Context, pkg: String): Boolean {
        val p = getPolicy(ctx)
        if (!p.enabled) return false
        val clean = pkg.trim().lowercase(Locale.US)
        return p.androidPackages.contains(clean)
    }

    fun normalizeDomain(raw: String): String {
        var s = raw.trim().lowercase(Locale.US)
        s = s.removePrefix("https://").removePrefix("http://")
        s = s.substringBefore('/').substringBefore(':')
        s = s.removePrefix("www.").trim('.')
        return s
    }

    fun isBlockedDomain(ctx: Context, host: String): Boolean {
        val p = getPolicy(ctx)
        if (!p.enabled) return false
        val h = normalizeDomain(host)
        if (h.isEmpty()) return false
        return p.domains.any { d ->
            val dom = normalizeDomain(d)
            dom.isNotEmpty() && (h == dom || h.endsWith(".$dom"))
        }
    }

    fun isTargetUrl(ctx: Context, rawUrl: String): Boolean {
        val p = getPolicy(ctx)
        if (!p.enabled) return false
        val clean = rawUrl.trim().lowercase(Locale.US)
            .removePrefix("https://")
            .removePrefix("http://")
            .removePrefix("www.")
            .substringBefore('?')
            .trimEnd('/')
        if (clean.isEmpty()) return false
        val host = clean.substringBefore('/').substringBefore(':')
        if (isBlockedDomain(ctx, host)) return true
        return p.urlPaths.any { path ->
            val pp = path.trim().lowercase(Locale.US)
                .removePrefix("https://")
                .removePrefix("http://")
                .removePrefix("www.")
                .trimEnd('/')
            pp.isNotEmpty() && (clean == pp || clean.startsWith("$pp/"))
        }
    }

    fun verifyMasterKey(masterKey: String, phc: String): Boolean {
        val parts = phc.trim().split('$')
        if (parts.size != 4 || parts[0] != "pbkdf2_sha256") return false
        val iters = parts[1].toIntOrNull() ?: return false
        if (iters < 10_000 || iters > 2_000_000) return false
        return try {
            val salt = Base64.decode(parts[2], Base64.DEFAULT)
            val expected = Base64.decode(parts[3], Base64.DEFAULT)
            if (expected.size != 32) return false
            val spec = PBEKeySpec(masterKey.toCharArray(), salt, iters, 256)
            val actual = SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256")
                .generateSecret(spec).encoded
            var diff = 0
            for (i in 0 until 32) {
                diff = diff or (actual[i].toInt() xor expected[i].toInt())
            }
            diff == 0
        } catch (_: Throwable) {
            false
        }
    }

    private fun parsePolicyJson(raw: String): GuardPolicy {
        return try {
            val o = JSONObject(raw)
            GuardPolicy(
                version = o.optLong("version", 1L),
                enabled = o.optBoolean("enabled", true),
                dailyLimitSecs = o.optLong("daily_limit_secs", 7200L),
                curfewStartMin = o.optInt("curfew_start_min", 19 * 60),
                curfewEndMin = o.optInt("curfew_end_min", 7 * 60),
                resetHour = o.optInt("reset_hour", 7),
                weekendFree = o.optBoolean("weekend_free", true),
                infoPeeksPerDay = o.optInt("info_peeks_per_day", 2),
                androidPackages = jsonSet(o.optJSONArray("android_packages")),
                domains = jsonSet(o.optJSONArray("domains")),
                urlPaths = jsonSet(o.optJSONArray("url_paths")),
                masterKeyHash = o.optString("master_key_hash", ""),
            )
        } catch (_: Throwable) {
            GuardPolicy()
        }
    }

    private fun jsonSet(arr: JSONArray?): Set<String> {
        if (arr == null) return emptySet()
        val out = mutableSetOf<String>()
        for (i in 0 until arr.length()) {
            val v = arr.optString(i).trim().lowercase(Locale.US)
            if (v.isNotEmpty()) out.add(v)
        }
        return out
    }
}
