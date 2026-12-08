package tech.miyukivigil.seaphone

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import kotlin.math.max
import kotlin.math.min

/**
 * Sea-shell Tok surfaces: 4-step neutral ramp + one accent, derived from live theme_sync
 * (or system dark/light when disconnected).
 */
object TokTheme {
    @Volatile var accentHex: String = "#535a92"
    @Volatile var mode: String = "" // "light" | "dark" | ""
    @Volatile var radiusDp: Int = 16
    @Volatile var font: String = ""

    data class Colors(
        val bg: Int,
        val surface: Int,
        val raised: Int,
        val sunken: Int,
        val rule: Int,
        val ruleHard: Int,
        val ink: Int,
        val ink2: Int,
        val ink3: Int,
        val accent: Int,
        val accentWash: Int,
        val ok: Int,
        val warn: Int,
        val crit: Int,
        val dark: Boolean,
    )

    fun applySync(accent: String, modeIn: String, radius: Int, fontIn: String) {
        if (accent.isNotBlank()) accentHex = accent
        if (modeIn.isNotBlank()) mode = modeIn.lowercase()
        if (radius > 0) radiusDp = radius
        font = fontIn
    }

    fun resolve(ctx: Context): Colors {
        val sysDark =
            (ctx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        val dark = when (mode) {
            "dark" -> true
            "light" -> false
            else -> sysDark
        }
        val accent = parseColor(accentHex, if (dark) 0xFF8B93D6.toInt() else 0xFF535A92.toInt())
        val wash = withAlpha(accent, if (dark) 0x33 else 0x22)
        return if (dark) {
            Colors(
                bg = 0xFF0C0D13.toInt(),
                surface = 0xFF141622.toInt(),
                raised = 0xFF1C1F2E.toInt(),
                sunken = 0xFF0A0B10.toInt(),
                rule = 0x22FFFFFF,
                ruleHard = 0x33FFFFFF,
                ink = 0xFFEEF0FA.toInt(),
                ink2 = 0xFFB4B9D6.toInt(),
                ink3 = 0xFF7B8099.toInt(),
                accent = accent,
                accentWash = wash,
                ok = 0xFF34D399.toInt(),
                warn = 0xFFFBBF24.toInt(),
                crit = 0xFFF87171.toInt(),
                dark = true,
            )
        } else {
            Colors(
                bg = 0xFFECEAF4.toInt(),
                surface = 0xFFFBFAFF.toInt(),
                raised = 0xFFFFFFFF.toInt(),
                sunken = 0xFFE4E1F0.toInt(),
                rule = 0x1A1E203C,
                ruleHard = 0x331E203C,
                ink = 0xFF16171F.toInt(),
                ink2 = 0xFF52566B.toInt(),
                ink3 = 0xFF7B7F94.toInt(),
                accent = accent,
                accentWash = wash,
                ok = 0xFF16794B.toInt(),
                warn = 0xFFB45309.toInt(),
                crit = 0xFFC53030.toInt(),
                dark = false,
            )
        }
    }

    private fun parseColor(hex: String, fallback: Int): Int {
        return try {
            Color.parseColor(if (hex.startsWith("#")) hex else "#$hex")
        } catch (_: Exception) {
            fallback
        }
    }

    private fun withAlpha(color: Int, alpha: Int): Int {
        val a = min(255, max(0, alpha))
        return (color and 0x00FFFFFF) or (a shl 24)
    }
}
