package tech.miyukivigil.seaphone

import android.content.Intent
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Spa
import androidx.compose.material.icons.rounded.Timer
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Calm 4-second Tok v2 "Turn-Away" Breath Pause.
 * Gives the user an inviting way to skip an autopilot scroll for +2 Tide Pearls,
 * or pick an intentional 5m / 10m / 15m micro-timer (+3 Pearls for stopping on time).
 */
class MindfulPauseActivity : ComponentActivity() {

    companion object {
        const val EXTRA_PKG = "pause_pkg"
        const val EXTRA_LABEL = "pause_label"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        val pkg = intent.getStringExtra(EXTRA_PKG).orEmpty()
        val label = intent.getStringExtra(EXTRA_LABEL)?.ifBlank { pkg } ?: "this app"
        val snap = GuardEngine.snapshot(this)
        val st = RelayLinkService.state

        setContent {
            val tok = remember(st.themeAccent, st.themeLight, st.themeRadius) {
                TokV2.fromConfig(st.themeAccent, st.themeLight, st.themeRadius)
            }
            LaunchedEffect(tok.light) {
                enableEdgeToEdge(
                    statusBarStyle = if (tok.light) SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT)
                    else SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
                    navigationBarStyle = if (tok.light) SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT)
                    else SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
                )
            }

            val progress = remember { Animatable(0f) }
            LaunchedEffect(Unit) {
                progress.animateTo(1f, animationSpec = tween(durationMillis = 4000, easing = FastOutSlowInEasing))
            }
            val ready = progress.value >= 0.99f
            val secsLeft = ((1f - progress.value) * 4f).toInt().coerceIn(0, 4)
            val breathCue = when {
                progress.value < 0.45f -> "Breathe in…"
                progress.value < 0.95f -> "Breathe out…"
                else -> "Your choice"
            }

            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(tok.bg)
                    .padding(horizontal = 24.dp, vertical = 36.dp),
                contentAlignment = Alignment.Center,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(tok.rPod.dp))
                        .background(tok.surface)
                        .padding(24.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(tok.rSmall.dp))
                            .background(tok.pillBg)
                            .padding(horizontal = 10.dp, vertical = 4.dp)
                    ) {
                        Text("CALM TIDE · 4S PAUSE", color = tok.accent, fontSize = 11.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                    }

                    Spacer(Modifier.height(20.dp))

                    // Animated 4-second breath ring
                    Box(Modifier.size(136.dp), contentAlignment = Alignment.Center) {
                        Canvas(Modifier.fillMaxSize()) {
                            val strokeW = 9.dp.toPx()
                            val r = (size.minDimension - strokeW) / 2f
                            // Soft expanding aura
                            val pulse = if (progress.value < 0.5f) progress.value * 2f else (1f - progress.value) * 2f
                            drawCircle(
                                color = tok.accent.copy(alpha = 0.10f + 0.10f * pulse),
                                radius = r * (0.62f + 0.28f * pulse),
                                center = Offset(size.width / 2f, size.height / 2f),
                            )
                            drawCircle(
                                color = tok.track,
                                radius = r,
                                style = Stroke(width = strokeW),
                            )
                            drawArc(
                                color = tok.accent,
                                startAngle = -90f,
                                sweepAngle = 360f * progress.value,
                                useCenter = false,
                                style = Stroke(width = strokeW, cap = StrokeCap.Round),
                            )
                        }
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Icon(Icons.Rounded.Spa, contentDescription = null, tint = tok.accent, modifier = Modifier.size(26.dp))
                            Spacer(Modifier.height(4.dp))
                            Text(
                                text = if (ready) "Ready" else "${secsLeft + 1}s",
                                color = tok.ink,
                                fontSize = 18.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace,
                            )
                        }
                    }

                    Spacer(Modifier.height(16.dp))
                    Text(
                        text = "Opening $label?",
                        color = tok.ink,
                        fontSize = 20.sp,
                        fontWeight = FontWeight.Bold,
                        textAlign = TextAlign.Center,
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        text = if (snap.weekendFreeActive) {
                            "$breathCue · Weekend Free (${snap.totalUsedSecs / 60}m used)"
                        } else {
                            "$breathCue · ${snap.remainingSecs / 60}m left in shared pool"
                        },
                        color = tok.ink2,
                        fontSize = 13.sp,
                        textAlign = TextAlign.Center,
                    )

                    Spacer(Modifier.height(22.dp))

                    // Primary positive CTA: Turn away & earn +2 Pearls
                    Button(
                        onClick = {
                            RelayLinkService.instance?.sendGuardTurnAway()
                            Toast.makeText(this@MindfulPauseActivity, "+2 Tide Pearls! Nice save 🐚", Toast.LENGTH_SHORT).show()
                            val home = Intent(Intent.ACTION_MAIN).apply {
                                addCategory(Intent.CATEGORY_HOME)
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(home)
                            finish()
                        },
                        colors = ButtonDefaults.buttonColors(containerColor = tok.accent, contentColor = tok.accentInk),
                        shape = RoundedCornerShape(tok.rRow.dp),
                        modifier = Modifier.fillMaxWidth().height(50.dp),
                    ) {
                        Text("Skip it · +2 Tide Pearls", fontWeight = FontWeight.Bold, fontSize = 15.sp)
                    }

                    Spacer(Modifier.height(16.dp))

                    // Intentional Micro-Timer section
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(tok.rRow.dp))
                            .background(tok.wellFill)
                            .padding(12.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                            Icon(Icons.Rounded.Timer, contentDescription = null, tint = tok.ink3, modifier = Modifier.size(14.dp))
                            Text(
                                "Set an intentional timer (+3 Pearls if you stop)",
                                color = tok.ink3,
                                fontSize = 11.sp,
                            )
                        }
                        Spacer(Modifier.height(10.dp))
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            for (mins in listOf(5, 10, 15)) {
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(tok.rSmall.dp))
                                        .background(if (ready) tok.primaryContainer else tok.track)
                                        .clickable(enabled = ready) {
                                            RemoteControlService.instance?.allowAppFor(
                                                pkg = pkg,
                                                cooldownMs = (mins + 2) * 60_000L,
                                                microTimerMins = mins,
                                                appLabel = label,
                                            )
                                            Toast.makeText(
                                                this@MindfulPauseActivity,
                                                "${mins}m timer set — close on time for +3 Pearls",
                                                Toast.LENGTH_SHORT
                                            ).show()
                                            finish()
                                        }
                                        .padding(vertical = 10.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        "${mins}m",
                                        color = if (ready) tok.containerInk else tok.ink3,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        fontFamily = FontFamily.Monospace,
                                    )
                                }
                            }
                        }
                    }

                    Spacer(Modifier.height(10.dp))
                    TextButton(
                        enabled = ready,
                        onClick = {
                            RemoteControlService.instance?.allowAppFor(pkg, 10 * 60_000L, 0, label)
                            finish()
                        },
                    ) {
                        Text(
                            if (ready) "Continue to $label" else "Take a quick breath…",
                            color = if (ready) tok.ink2 else tok.ink3,
                            fontSize = 13.sp,
                        )
                    }
                }
            }
        }
    }
}
