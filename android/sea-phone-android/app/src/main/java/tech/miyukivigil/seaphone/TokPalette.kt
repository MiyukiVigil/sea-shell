package tech.miyukivigil.seaphone

import androidx.compose.ui.graphics.Color
import androidx.core.graphics.ColorUtils

/**
 * Exact Kotlin port of `quickshell/ui/Tok.qml` v2 tonal system.
 * Derives four tinted neutral surface steps, primaryContainer, semantic washes,
 * and three ink steps directly from `sea-shell`'s live wallpaper/appearance accent.
 */
data class TokV2(
    val light: Boolean,
    val bg: Color,
    val surface: Color,
    val raised: Color,
    val wellFill: Color,
    val track: Color,
    val hairline: Color,
    val accent: Color,
    val accentInk: Color,
    val accentWash: Color,
    val primaryContainer: Color,
    val containerInk: Color,
    val pillBg: Color,
    val ink: Color,
    val ink2: Color,
    val ink3: Color,
    val ok: Color,
    val okWash: Color,
    val warn: Color,
    val warnWash: Color,
    val crit: Color,
    val critWash: Color,
    val rPod: Int,
    val rRow: Int,
    val rSmall: Int,
) {
    companion object {
        private fun hsla(hDeg: Float, s: Float, l: Float, a: Float = 1f): Color {
            val rgb = ColorUtils.HSLToColor(floatArrayOf(((hDeg % 360f) + 360f) % 360f, s.coerceIn(0f, 1f), l.coerceIn(0f, 1f)))
            return Color(rgb).copy(alpha = a.coerceIn(0f, 1f))
        }

        fun fromConfig(accentHex: String, light: Boolean, radiusCfg: Int = 14): TokV2 {
            val parsed = try {
                android.graphics.Color.parseColor(accentHex.ifBlank { "#63c7dd" })
            } catch (_: Throwable) {
                android.graphics.Color.parseColor("#63c7dd")
            }
            val hsl = FloatArray(3)
            ColorUtils.colorToHSL(parsed, hsl)
            val h = hsl[0]
            val s = hsl[1]
            val achromatic = s < 0.06f
            val sm = if (achromatic) 0f else 1f

            val accent = if (light) {
                hsla(h, if (achromatic) 0f else s.coerceIn(0.35f, 0.95f), 0.34f)
            } else {
                hsla(h, if (achromatic) 0f else s.coerceIn(0.42f, 0.95f), 0.62f)
            }
            val accentInk = if (light) Color.White else hsla(h, 0.55f * sm, 0.07f)
            val accentWash = if (light) hsla(h, 0.34f * sm, 0.915f) else hsla(h, 0.40f * sm, 0.155f)

            val bg = if (light) hsla(h, 0.07f * sm, 0.940f) else hsla(h, 0.14f * sm, 0.072f)
            val surface = if (light) hsla(h, 0.09f * sm, 0.972f) else hsla(h, 0.13f * sm, 0.104f)
            val raised = if (light) hsla(h, 0.10f * sm, 1.000f) else hsla(h, 0.12f * sm, 0.136f)

            val primaryContainer = if (light) hsla(h, 0.42f * sm, 0.895f) else hsla(h, 0.36f * sm, 0.195f)
            val containerInk = if (light) hsla(h, 0.48f * sm, 0.160f) else hsla(h, 0.35f * sm, 0.930f)

            val ink = if (light) hsla(h, 0.16f * sm, 0.090f) else hsla(h, 0.08f * sm, 0.912f)
            val ink2 = if (light) hsla(h, 0.12f * sm, 0.310f) else hsla(h, 0.08f * sm, 0.680f)
            val ink3 = if (light) hsla(h, 0.10f * sm, 0.520f) else hsla(h, 0.08f * sm, 0.492f)

            val wellFill = ink.copy(alpha = if (light) 0.055f else 0.068f)
            val track = ink.copy(alpha = if (light) 0.11f else 0.15f)
            val hairline = ink.copy(alpha = if (light) 0.08f else 0.10f)
            val pillBg = accent.copy(alpha = if (light) 0.13f else 0.19f)

            val rPod = (radiusCfg + 4).coerceIn(14, 22)
            val rRow = (radiusCfg * 0.9f).toInt().coerceIn(10, 16)
            val rSmall = (radiusCfg * 0.55f).toInt().coerceIn(6, 10)

            return TokV2(
                light = light,
                bg = bg,
                surface = surface,
                raised = raised,
                wellFill = wellFill,
                track = track,
                hairline = hairline,
                accent = accent,
                accentInk = accentInk,
                accentWash = accentWash,
                primaryContainer = primaryContainer,
                containerInk = containerInk,
                pillBg = pillBg,
                ink = ink,
                ink2 = ink2,
                ink3 = ink3,
                ok = if (light) Color(0xFF1B7A4B) else Color(0xFF4FBF85),
                okWash = if (light) Color(0xFFDEF0E5) else Color(0xFF12301F),
                warn = if (light) Color(0xFF8F6300) else Color(0xFFD9A440),
                warnWash = if (light) Color(0xFFF6EBD3) else Color(0xFF33270D),
                crit = if (light) Color(0xFFAD2020) else Color(0xFFF0706A),
                critWash = if (light) Color(0xFFF8E1E1) else Color(0xFF3A1717),
                rPod = rPod,
                rRow = rRow,
                rSmall = rSmall,
            )
        }
    }
}
