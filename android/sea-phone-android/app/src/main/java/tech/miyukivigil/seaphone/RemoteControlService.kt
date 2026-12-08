package tech.miyukivigil.seaphone

import android.accessibilityservice.AccessibilityService
import android.accessibilityservice.GestureDescription
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Path
import android.media.AudioManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.DisplayMetrics
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import org.json.JSONObject

class RemoteControlService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: RemoteControlService? = null
            private set

        private val BROWSER_URL_IDS = mapOf(
            "com.android.chrome" to "com.android.chrome:id/url_bar",
            "com.chrome.beta" to "com.chrome.beta:id/url_bar",
            "com.brave.browser" to "com.brave.browser:id/url_bar",
            "com.microsoft.emmx" to "com.microsoft.emmx:id/url_bar",
            "com.sec.android.app.sbrowser" to "com.sec.android.app.sbrowser:id/location_bar_edit_text",
            "org.mozilla.firefox" to "org.mozilla.firefox:id/mozac_browser_toolbar_url_view",
            "org.mozilla.fenix" to "org.mozilla.fenix:id/mozac_browser_toolbar_url_view",
            "com.opera.browser" to "com.opera.browser:id/url_field",
            "com.kiwibrowser.browser" to "com.kiwibrowser.browser:id/url_bar",
        )
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile private var currentPkg: String = ""
    @Volatile private var currentUrl: String = ""
    @Volatile private var lastBlockLaunchMs: Long = 0L
    @Volatile private var lastPauseLaunchMs: Long = 0L
    private val appCooldownUntil = HashMap<String, Long>()
    private var activeMicroTimer: Runnable? = null
    private var tickCount: Int = 0

    fun goHomeNow() {
        mainHandler.post { performGlobalAction(GLOBAL_ACTION_HOME) }
    }

    fun allowAppFor(pkg: String, cooldownMs: Long, microTimerMins: Int = 0, appLabel: String = "") {
        val now = System.currentTimeMillis()
        appCooldownUntil[pkg] = now + cooldownMs
        activeMicroTimer?.let { mainHandler.removeCallbacks(it) }
        activeMicroTimer = null
        if (microTimerMins > 0) {
            val label = appLabel.ifBlank { pkg.substringAfterLast('.') }
            val r = Runnable {
                RelayLinkService.instance?.postEncouragementNotif(
                    "${microTimerMins}m timer up · $label",
                    "Tap below to close & claim +3 Tide Pearls for stopping on time!",
                    withMicroWinAction = true,
                )
            }
            activeMicroTimer = r
            mainHandler.postDelayed(r, microTimerMins * 60_000L)
        }
    }

    private val guardTicker = object : Runnable {
        override fun run() {
            tickGuard()
            mainHandler.postDelayed(this, 1000L)
        }
    }

    override fun onServiceConnected() {
        instance = this
        mainHandler.removeCallbacks(guardTicker)
        mainHandler.postDelayed(guardTicker, 1000L)
        PhoneLinkService.uiListener?.invoke()
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(guardTicker)
        instance = null
        PhoneLinkService.uiListener?.invoke()
        super.onDestroy()
    }

    private fun isIgnoredOverlayPkg(pkg: String): Boolean {
        val p = pkg.lowercase()
        return p == packageName
            || p == "com.android.systemui"
            || p.contains("inputmethod")
            || p.contains("gboard")
            || p.contains("swiftkey")
            || p.contains("honeyboard")
            || p == "android"
    }

    private fun resolveForegroundPackage(): String {
        // 1. Prefer the active TYPE_APPLICATION window (ignores volume HUD, notifications, keyboards!)
        try {
            val wins = windows
            if (wins != null) {
                var fallbackApp = ""
                for (w in wins) {
                    if (w.type == android.view.accessibility.AccessibilityWindowInfo.TYPE_APPLICATION) {
                        val pkg = w.root?.packageName?.toString().orEmpty()
                        if (pkg.isNotEmpty() && !isIgnoredOverlayPkg(pkg)) {
                            if (w.isActive || w.isFocused) return pkg
                            if (fallbackApp.isEmpty()) fallbackApp = pkg
                        }
                    }
                }
                if (fallbackApp.isNotEmpty()) return fallbackApp
            }
        } catch (_: Throwable) {
        }
        // 2. Fall back to rootInActiveWindow if not an ignored overlay
        val rootPkg = try { rootInActiveWindow?.packageName?.toString().orEmpty() } catch (_: Throwable) { "" }
        if (rootPkg.isNotEmpty() && !isIgnoredOverlayPkg(rootPkg)) return rootPkg
        return currentPkg
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        val ev = event ?: return
        val pkg = ev.packageName?.toString() ?: return
        if (pkg == packageName) return

        if (ev.eventType == AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED && !isIgnoredOverlayPkg(pkg)) {
            currentPkg = pkg
            if (!BROWSER_URL_IDS.containsKey(pkg)) {
                currentUrl = ""
            }
        }

        val activePkg = if (isIgnoredOverlayPkg(pkg)) resolveForegroundPackage() else pkg
        if (BROWSER_URL_IDS.containsKey(activePkg)) {
            extractBrowserUrl(activePkg)?.let { currentUrl = it }
        }

        checkAntiTamper(pkg)
        enforceIfBlocked(activePkg, currentUrl)
    }

    private fun extractBrowserUrl(pkg: String): String? {
        val id = BROWSER_URL_IDS[pkg] ?: return null
        val root = rootInActiveWindow ?: return null
        return try {
            val nodes = root.findAccessibilityNodeInfosByViewId(id)
            nodes?.firstOrNull()?.text?.toString()?.trim()
        } catch (_: Throwable) {
            null
        }
    }

    private fun checkAntiTamper(pkg: String) {
        if (pkg != "com.android.settings" && pkg != "com.google.android.packageinstaller") return
        val snap = GuardEngine.snapshot(this)
        if (!snap.enabled || !snap.hasMasterKey || GuardEngine.isTempUnlocked(this)) return
        val root = rootInActiveWindow ?: return
        val combined = collectVisibleText(root, 0).lowercase()
        val targetingUs = combined.contains("sea phone") || combined.contains("seaphone")
        val sensitive = combined.contains("force stop")
            || combined.contains("uninstall")
            || combined.contains("deactivate")
            || combined.contains("accessibility")
            || combined.contains("device admin")
        if (targetingUs && sensitive) {
            triggerBlock("Settings Protection", "Protected by Sea Guard Master Key")
        }
    }

    private fun collectVisibleText(node: AccessibilityNodeInfo?, depth: Int): String {
        if (node == null || depth > 5) return ""
        val sb = StringBuilder()
        node.text?.let { sb.append(it).append(' ') }
        node.contentDescription?.let { sb.append(it).append(' ') }
        val count = node.childCount.coerceAtMost(24)
        for (i in 0 until count) {
            sb.append(collectVisibleText(node.getChild(i), depth + 1))
        }
        return sb.toString()
    }

    private fun tickGuard() {
        val pm = getSystemService(Context.POWER_SERVICE) as? android.os.PowerManager
        if (pm != null && !pm.isInteractive) return
        val pkg = resolveForegroundPackage()
        if (pkg.isEmpty() || pkg == packageName) return
        currentPkg = pkg

        val url = if (BROWSER_URL_IDS.containsKey(pkg)) {
            extractBrowserUrl(pkg)?.also { currentUrl = it } ?: currentUrl
        } else ""

        val isTarget = GuardEngine.isTargetPackage(this, pkg)
            || (url.isNotEmpty() && GuardEngine.isTargetUrl(this, url))
        if (!isTarget) return

        val snap = GuardEngine.snapshot(this)
        if (snap.locked) {
            triggerBlock(if (url.isNotEmpty()) url else pkg, snap.reason)
        } else if (snap.enabled) {
            val updated = GuardEngine.addLocalUsageSecs(this, 1L)
            tickCount++
            if (tickCount % 15 == 0 || updated.locked) {
                PhoneLinkService.instance?.sendGuardUsageSync()
                RelayLinkService.instance?.sendGuardUsageSync()
            }
            if (updated.locked) {
                triggerBlock(if (url.isNotEmpty()) url else pkg, updated.reason)
            }
        }
    }

    private fun enforceIfBlocked(pkg: String, url: String) {
        val snap = GuardEngine.snapshot(this)
        val matchedPkg = GuardEngine.isTargetPackage(this, pkg)
        val matched = matchedPkg || (url.isNotEmpty() && GuardEngine.isTargetUrl(this, url))
        if (!matched) return

        if (snap.locked) {
            triggerBlock(if (url.isNotEmpty()) url else pkg, snap.reason)
            return
        }

        // Gentle 4s Mindful Breath Pause when opening a tracked doomscroll app (with 10m cooldown)
        if (snap.enabled && matchedPkg && RelayLinkService.isMindfulPauseEnabled(this)) {
            val now = System.currentTimeMillis()
            val coolUntil = appCooldownUntil[pkg] ?: 0L
            if (now >= coolUntil && (now - lastPauseLaunchMs) > 2500L) {
                lastPauseLaunchMs = now
                // Set a brief 12s pre-cooldown while the breath sheet opens so it doesn't double-launch
                appCooldownUntil[pkg] = now + 12_000L
                val appLabel = try {
                    val ai = packageManager.getApplicationInfo(pkg, 0)
                    packageManager.getApplicationLabel(ai).toString()
                } catch (_: Throwable) {
                    pkg.substringAfterLast('.')
                }
                val i = android.content.Intent(this, MindfulPauseActivity::class.java).apply {
                    addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK or android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    putExtra(MindfulPauseActivity.EXTRA_PKG, pkg)
                    putExtra(MindfulPauseActivity.EXTRA_LABEL, appLabel)
                }
                try {
                    startActivity(i)
                } catch (_: Throwable) {
                }
            }
        }
    }

    private fun triggerBlock(target: String, reason: String) {
        val now = System.currentTimeMillis()
        if (now - lastBlockLaunchMs < 900L) return
        lastBlockLaunchMs = now
        performGlobalAction(GLOBAL_ACTION_HOME)
        val i = android.content.Intent(this, GuardBlockActivity::class.java).apply {
            addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK or android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra(GuardBlockActivity.EXTRA_TARGET, target)
            putExtra(GuardBlockActivity.EXTRA_REASON, reason)
        }
        try {
            startActivity(i)
        } catch (_: Throwable) {
        }
    }

    override fun onInterrupt() {}

    fun handleInput(msg: JSONObject) {
        // Android 14+ requires Accessibility gestures & node actions on the main UI thread.
        mainHandler.post { handleInputOnMain(msg) }
    }

    private fun screenSize(): Pair<Float, Float> {
        val dm = DisplayMetrics()
        @Suppress("DEPRECATION")
        (getSystemService(Context.WINDOW_SERVICE) as WindowManager).defaultDisplay.getRealMetrics(dm)
        return Pair(dm.widthPixels.toFloat().coerceAtLeast(1f), dm.heightPixels.toFloat().coerceAtLeast(1f))
    }

    private fun handleInputOnMain(msg: JSONObject) {
        val (w, h) = screenSize()

        when (msg.optString("kind")) {
            "tap" -> {
                val x = (msg.optDouble("x", 0.5).toFloat().coerceIn(0f, 1f)) * w
                val y = (msg.optDouble("y", 0.5).toFloat().coerceIn(0f, 1f)) * h
                val path = Path().apply {
                    moveTo(x, y)
                    lineTo(x + 0.5f, y + 0.5f)
                }
                val stroke = GestureDescription.StrokeDescription(path, 0, 20)
                dispatchGesture(GestureDescription.Builder().addStroke(stroke).build(), null, null)
            }
            "swipe" -> {
                val x1 = (msg.optDouble("x1", 0.5).toFloat().coerceIn(0f, 1f)) * w
                val y1 = (msg.optDouble("y1", 0.5).toFloat().coerceIn(0f, 1f)) * h
                val x2 = (msg.optDouble("x2", 0.5).toFloat().coerceIn(0f, 1f)) * w
                val y2 = (msg.optDouble("y2", 0.5).toFloat().coerceIn(0f, 1f)) * h
                val dur = msg.optLong("duration_ms", 120L).coerceIn(25L, 1200L)
                val path = Path().apply { moveTo(x1, y1); lineTo(x2, y2) }
                val stroke = GestureDescription.StrokeDescription(path, 0, dur)
                dispatchGesture(GestureDescription.Builder().addStroke(stroke).build(), null, null)
            }
            "scroll" -> {
                val cx = (msg.optDouble("x", 0.5).toFloat().coerceIn(0.1f, 0.9f)) * w
                val cy = (msg.optDouble("y", 0.5).toFloat().coerceIn(0.15f, 0.85f)) * h
                val dy = msg.optDouble("dy", 0.0).toFloat()
                val dx = msg.optDouble("dx", 0.0).toFloat()
                val tx = (cx - dx * w * 0.14f).coerceIn(10f, w - 10f)
                val ty = (cy - dy * h * 0.18f).coerceIn(10f, h - 10f)
                val path = Path().apply { moveTo(cx, cy); lineTo(tx, ty) }
                val stroke = GestureDescription.StrokeDescription(path, 0, 140)
                dispatchGesture(GestureDescription.Builder().addStroke(stroke).build(), null, null)
            }
            "nav" -> when (msg.optString("action")) {
                "back" -> performGlobalAction(GLOBAL_ACTION_BACK)
                "home" -> performGlobalAction(GLOBAL_ACTION_HOME)
                "recents" -> performGlobalAction(GLOBAL_ACTION_RECENTS)
                "notifications" -> performGlobalAction(GLOBAL_ACTION_NOTIFICATIONS)
                "lock" -> performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN)
                "power" -> performGlobalAction(GLOBAL_ACTION_POWER_DIALOG)
                "vol_up" -> adjustVol(AudioManager.ADJUST_RAISE)
                "vol_down" -> adjustVol(AudioManager.ADJUST_LOWER)
            }
            "text" -> {
                val txt = msg.optString("text", "")
                if (txt.isNotEmpty()) injectText(txt)
            }
            "key" -> when (msg.optString("key")) {
                "backspace" -> deleteOneChar()
                "escape" -> performGlobalAction(GLOBAL_ACTION_BACK)
                "enter" -> {
                    val focused = findFocus(AccessibilityNodeInfo.FOCUS_INPUT)
                    focused?.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_IME_ENTER.id)
                }
            }
        }
    }

    private fun adjustVol(dir: Int) {
        val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
        am?.adjustStreamVolume(AudioManager.STREAM_MUSIC, dir, AudioManager.FLAG_SHOW_UI)
    }

    private fun injectText(addition: String) {
        val focused = findFocus(AccessibilityNodeInfo.FOCUS_INPUT) ?: return
        val existing = focused.text?.toString().orEmpty()
        val args = Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, existing + addition)
        }
        if (!focused.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)) {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
            cm?.setPrimaryClip(ClipData.newPlainText("sea-phone", addition))
            focused.performAction(AccessibilityNodeInfo.ACTION_PASTE)
        }
    }

    private fun deleteOneChar() {
        val focused = findFocus(AccessibilityNodeInfo.FOCUS_INPUT) ?: return
        val existing = focused.text?.toString().orEmpty()
        if (existing.isNotEmpty()) {
            val args = Bundle().apply {
                putCharSequence(
                    AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE,
                    existing.dropLast(1)
                )
            }
            focused.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
        }
    }
}
