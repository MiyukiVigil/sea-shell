package tech.miyukivigil.seaphone

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.content.res.ColorStateList
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.HorizontalScrollView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.appcompat.app.AppCompatActivity
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import org.json.JSONArray
import org.json.JSONObject

/**
 * Landscape Stream Deck ("Sea Deck") — dense tool grid for USB-docked phone control of the PC.
 */
class DeckActivity : AppCompatActivity() {

    companion object {
        const val ACTION_DECK_EXIT = "tech.miyukivigil.seaphone.DECK_EXIT"
        const val ACTION_DECK_SYNC = "tech.miyukivigil.seaphone.DECK_SYNC"
        const val EXTRA_AUTO = "auto_usb"
    }

    private lateinit var tok: TokTheme.Colors
    private lateinit var statusLbl: TextView
    private lateinit var pageHost: LinearLayout
    private lateinit var tabRow: LinearLayout
    private var activePage = 0
    private var customTiles: JSONArray = JSONArray()
    private var autoLaunched = false

    private val exitReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == ACTION_DECK_EXIT) finish()
        }
    }

    private val syncReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == ACTION_DECK_SYNC) {
                val raw = intent.getStringExtra("tiles") ?: "[]"
                customTiles = try { JSONArray(raw) } catch (_: Exception) { JSONArray() }
                if (activePage == 4) showPage(4)
            }
        }
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        autoLaunched = intent.getBooleanExtra(EXTRA_AUTO, false)
        tok = TokTheme.resolve(this)
        WindowCompat.setDecorFitsSystemWindows(window, false)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        WindowInsetsControllerCompat(window, window.decorView).let {
            it.hide(WindowInsetsCompat.Type.systemBars())
            it.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        }
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT

        val prefs = getSharedPreferences("sea_phone_prefs", MODE_PRIVATE)
        val hidden = prefs.getStringSet("deck_hidden", emptySet()) ?: emptySet()
        val rawCustom = prefs.getString("deck_tiles_json", "[]") ?: "[]"
        customTiles = try { JSONArray(rawCustom) } catch (_: Exception) { JSONArray() }

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(tok.bg)
            setPadding(dp(12), dp(10), dp(12), dp(10))
        }

        val top = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(8) }
        }
        val title = TextView(this).apply {
            text = "SEA DECK"
            setTextColor(tok.ink)
            setTypeface(Typeface.MONOSPACE, Typeface.BOLD)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            letterSpacing = 0.08f
        }
        statusLbl = TextView(this).apply {
            val svc = PhoneLinkService.instance
            text = buildString {
                append(svc?.currentTransport?.ifEmpty { "Connected" } ?: "Offline")
                append(" · ")
                append(svc?.currentPeerName?.ifEmpty { "PC" } ?: "PC")
            }
            setTextColor(tok.ink2)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            setTypeface(Typeface.MONOSPACE, Typeface.NORMAL)
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
                .apply { marginStart = dp(12) }
        }
        val exitBtn = TextView(this).apply {
            text = "Exit"
            setTextColor(tok.accent)
            setTypeface(null, Typeface.BOLD)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            setPadding(dp(14), dp(8), dp(14), dp(8))
            background = rounded(tok.accentWash, 12)
            setOnClickListener { finish() }
        }
        top.addView(title)
        top.addView(statusLbl)
        top.addView(exitBtn)
        root.addView(top)

        val tabScroll = HorizontalScrollView(this).apply {
            isHorizontalScrollBarEnabled = false
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(8) }
        }
        tabRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            background = rounded(tok.sunken, 14)
            setPadding(dp(4), dp(4), dp(4), dp(4))
        }
        val pages = listOf("Desktop", "Media", "Windows", "Capture", "Custom")
        pages.forEachIndexed { i, name ->
            val tab = TextView(this).apply {
                text = name
                gravity = Gravity.CENTER
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
                setTypeface(null, Typeface.BOLD)
                setPadding(dp(16), dp(10), dp(16), dp(10))
                setOnClickListener { showPage(i) }
            }
            tabRow.addView(tab)
        }
        tabScroll.addView(tabRow)
        root.addView(tabScroll)

        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
            isFillViewport = true
        }
        pageHost = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        scroll.addView(pageHost)
        root.addView(scroll)

        setContentView(root)
        showPage(0)

        val filter = IntentFilter().apply {
            addAction(ACTION_DECK_EXIT)
            addAction(ACTION_DECK_SYNC)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(exitReceiver, filter, RECEIVER_NOT_EXPORTED)
            registerReceiver(syncReceiver, IntentFilter(ACTION_DECK_SYNC), RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(exitReceiver, filter)
            @Suppress("DEPRECATION")
            registerReceiver(syncReceiver, IntentFilter(ACTION_DECK_SYNC))
        }
    }

    override fun onDestroy() {
        try { unregisterReceiver(exitReceiver) } catch (_: Exception) {}
        try { unregisterReceiver(syncReceiver) } catch (_: Exception) {}
        super.onDestroy()
    }

    private fun showPage(index: Int) {
        activePage = index
        for (i in 0 until tabRow.childCount) {
            val t = tabRow.getChildAt(i) as TextView
            if (i == index) {
                t.setTextColor(if (tok.dark) Color.WHITE else tok.ink)
                t.background = rounded(tok.surface, 12, tok.rule, 1)
            } else {
                t.setTextColor(tok.ink2)
                t.background = null
            }
        }
        pageHost.removeAllViews()
        val prefs = getSharedPreferences("sea_phone_prefs", MODE_PRIVATE)
        val hidden = prefs.getStringSet("deck_hidden", emptySet()) ?: emptySet()

        data class Key(val id: String, val label: String, val sub: String, val kind: String, val action: String)

        val keys: List<Key> = when (index) {
            0 -> listOf(
                Key("lock", "Lock", "Hyprlock", "pc", "lock"),
                Key("sleep", "Sleep", "Suspend", "pc", "sleep"),
                Key("gamemode", "Game Mode", "Perf toggle", "pc", "gamemode"),
                Key("darkmode", "Theme", "Dark / Light", "pc", "darkmode"),
                Key("wallpaper", "Wallpaper", "Next", "pc", "next_wallpaper"),
                Key("find", "Find PC", "Alert", "pc", "find_pc"),
                Key("dash", "Dashboard", "Panel", "pc", "dashboard"),
                Key("bar", "Bar", "Toggle", "pc", "bar_toggle"),
            )
            1 -> listOf(
                Key("pp", "Play/Pause", "Media", "media", "play_pause"),
                Key("prev", "Prev", "Track", "media", "prev"),
                Key("next", "Next", "Track", "media", "next"),
                Key("vd", "Vol −", "Sink", "media", "vol_down"),
                Key("vu", "Vol +", "Sink", "media", "vol_up"),
                Key("mute", "Mute", "Sink", "pc", "mute"),
            )
            2 -> listOf(
                Key("wn", "Focus Next", "Cycle", "pc", "window_next"),
                Key("wc", "Close", "Kill active", "pc", "window_close"),
                Key("wf", "Fullscreen", "Toggle", "pc", "window_fullscreen"),
                Key("wl", "Move ←", "Monitor", "pc", "window_move_left"),
                Key("wr", "Move →", "Monitor", "pc", "window_move_right"),
                Key("sp", "Prev Slide", "Left", "pc", "slide_prev"),
                Key("sn", "Next Slide", "Right", "pc", "slide_next"),
            )
            3 -> listOf(
                Key("shot", "Screenshot", "→ Phone", "pc", "screenshot_to_phone"),
                Key("ocr", "OCR", "Region", "pc", "ocr"),
                Key("rec", "Record", "Toggle", "pc", "record_toggle"),
                Key("pick", "Color", "Pick", "pc", "color_pick"),
            )
            else -> {
                val list = mutableListOf<Key>()
                for (i in 0 until customTiles.length()) {
                    val o = customTiles.optJSONObject(i) ?: continue
                    val id = o.optString("id")
                    if (id.isEmpty() || hidden.contains("custom:$id")) continue
                    list.add(
                        Key(
                            "custom:$id",
                            o.optString("label", id),
                            o.optString("icon", "custom"),
                            "pc",
                            "custom:$id",
                        )
                    )
                }
                list
            }
        }.filter { !hidden.contains(it.id) }

        if (keys.isEmpty()) {
            pageHost.addView(TextView(this).apply {
                text = if (index == 4) {
                    "Add tiles in ~/.config/sea-shell/phone-deck.json on your PC"
                } else {
                    "No keys"
                }
                setTextColor(tok.ink3)
                gravity = Gravity.CENTER
                setPadding(dp(20), dp(40), dp(20), dp(20))
            })
            return
        }

        val cols = 5
        var row: LinearLayout? = null
        keys.forEachIndexed { i, key ->
            if (i % cols == 0) {
                row = LinearLayout(this).apply {
                    orientation = LinearLayout.HORIZONTAL
                    layoutParams = LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.MATCH_PARENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply { bottomMargin = dp(8) }
                }
                pageHost.addView(row)
            }
            val tile = deckTile(key.label, key.sub) {
                fire(key.kind, key.action, key.label)
            }
            tile.setOnLongClickListener {
                val set = prefs.getStringSet("deck_hidden", mutableSetOf())?.toMutableSet()
                    ?: mutableSetOf()
                set.add(key.id)
                prefs.edit().putStringSet("deck_hidden", set).apply()
                Toast.makeText(this, "Hidden ${key.label} (clear in Setup)", Toast.LENGTH_SHORT).show()
                showPage(activePage)
                true
            }
            (tile.layoutParams as LinearLayout.LayoutParams).apply {
                width = 0
                weight = 1f
                if (i % cols < cols - 1) marginEnd = dp(8)
            }
            row?.addView(tile)
        }
        // Pad last row
        val rem = keys.size % cols
        if (rem != 0 && row != null) {
            repeat(cols - rem) {
                row!!.addView(View(this).apply {
                    layoutParams = LinearLayout.LayoutParams(0, 1, 1f).apply {
                        if (it < cols - rem - 1) marginEnd = dp(8)
                    }
                })
            }
        }
    }

    private fun fire(kind: String, action: String, label: String) {
        haptic()
        val svc = PhoneLinkService.instance
        if (svc == null || !svc.isConnected) {
            Toast.makeText(this, "Not connected to PC", Toast.LENGTH_SHORT).show()
            return
        }
        when (kind) {
            "media" -> svc.sendMediaToPc(action)
            else -> svc.sendPcAction(action)
        }
        statusLbl.text = "Sent · $label"
    }

    private fun deckTile(title: String, sub: String, onClick: () -> Unit): TextView {
        return TextView(this).apply {
            text = "$title\n$sub"
            gravity = Gravity.CENTER
            setTextColor(tok.ink)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f)
            setTypeface(null, Typeface.BOLD)
            setLineSpacing(0f, 1.15f)
            minHeight = dp(88)
            setPadding(dp(8), dp(14), dp(8), dp(14))
            background = ripple(tok.surface, 16, tok.rule)
            isClickable = true
            isFocusable = true
            setOnClickListener { onClick() }
            layoutParams = LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f)
        }
    }

    private fun rounded(
        fill: Int,
        radiusDp: Int,
        stroke: Int = Color.TRANSPARENT,
        strokeDp: Int = 0,
    ): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dp(radiusDp).toFloat()
            setColor(fill)
            if (strokeDp > 0) setStroke(dp(strokeDp), stroke)
        }
    }

    private fun ripple(fill: Int, radiusDp: Int, stroke: Int): RippleDrawable {
        val base = rounded(fill, radiusDp, stroke, 1)
        val mask = rounded(Color.WHITE, radiusDp)
        return RippleDrawable(ColorStateList.valueOf(tok.accentWash), base, mask)
    }

    private fun haptic() {
        try {
            if (Build.VERSION.SDK_INT >= 31) {
                val vm = getSystemService(VibratorManager::class.java)
                vm?.defaultVibrator?.vibrate(
                    VibrationEffect.createOneShot(18, VibrationEffect.DEFAULT_AMPLITUDE)
                )
            } else {
                @Suppress("DEPRECATION")
                val v = getSystemService(VIBRATOR_SERVICE) as? Vibrator
                if (Build.VERSION.SDK_INT >= 26) {
                    v?.vibrate(VibrationEffect.createOneShot(18, VibrationEffect.DEFAULT_AMPLITUDE))
                }
            }
        } catch (_: Exception) {}
    }
}
