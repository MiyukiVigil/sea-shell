package tech.miyukivigil.seaphone

import android.content.Intent
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Chat
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Calm Tok v2 Evening Wind-Down & Tide Complete screen.
 * Celebrates time protected today and offers 1-tap healthy off-ramps
 * (WhatsApp, Music, 25m Focus for +5 Pearls, Go Home) plus 5m Info Peek & Master Key.
 */
class GuardBlockActivity : ComponentActivity() {

    companion object {
        const val EXTRA_TARGET = "guard_target"
        const val EXTRA_REASON = "guard_reason"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        val snap = GuardEngine.snapshot(this)
        val st = RelayLinkService.state
        val target = intent.getStringExtra(EXTRA_TARGET) ?: "this app"
        val reason = intent.getStringExtra(EXTRA_REASON) ?: snap.reason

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
            var showMasterDialog by remember { mutableStateOf(false) }

            if (showMasterDialog) {
                MasterKeyDialog(tok, onDismiss = { showMasterDialog = false }) { key ->
                    val ok = GuardEngine.unlockWithMasterKey(this@GuardBlockActivity, key, 15L)
                    if (ok) {
                        Toast.makeText(this@GuardBlockActivity, "Unlocked for 15 minutes", Toast.LENGTH_SHORT).show()
                        finish()
                    } else {
                        Toast.makeText(this@GuardBlockActivity, "Invalid Master Key", Toast.LENGTH_SHORT).show()
                    }
                }
            }

            val savedMin = ((snap.dailyLimitSecs - snap.totalUsedSecs).coerceAtLeast(0L)) / 60L

            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(tok.bg)
                    .padding(horizontal = 22.dp, vertical = 32.dp),
                contentAlignment = Alignment.Center,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(tok.rPod.dp))
                        .background(tok.surface)
                        .padding(22.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(tok.rSmall.dp))
                            .background(if (snap.curfewActive) tok.pillBg else tok.okWash)
                            .padding(horizontal = 10.dp, vertical = 4.dp)
                    ) {
                        Text(
                            text = if (snap.curfewActive) "EVENING WIND-DOWN" else "CALM TIDE",
                            color = if (snap.curfewActive) tok.accent else tok.ok,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                        )
                    }

                    Spacer(Modifier.height(16.dp))
                    Text(
                        text = if (snap.curfewActive) "Time to unwind" else reason,
                        color = tok.ink,
                        fontSize = 23.sp,
                        fontWeight = FontWeight.Bold,
                        textAlign = TextAlign.Center,
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(
                        text = if (savedMin > 0) {
                            "You protected ${savedMin}m today · +${st.projectedPearlsToday} Pearls locked for 07:00"
                        } else {
                            "${snap.totalUsedSecs / 60}m / ${snap.dailyLimitSecs / 60}m used · Curfew ${snap.curfewStart}–${snap.curfewEnd}"
                        },
                        color = tok.ink2,
                        fontSize = 13.sp,
                        textAlign = TextAlign.Center,
                    )

                    Spacer(Modifier.height(18.dp))

                    // Healthy 1-Tap Off-Ramps
                    Text(
                        "HEALTHY OFF-RAMPS",
                        color = tok.ink3,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                    )
                    Spacer(Modifier.height(8.dp))
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OffRampTile(tok, "WhatsApp", Icons.AutoMirrored.Rounded.Chat, Modifier.weight(1f)) {
                            launchPackageOrToast("com.whatsapp", "WhatsApp not installed")
                        }
                        OffRampTile(tok, "Music", Icons.Rounded.MusicNote, Modifier.weight(1f)) {
                            launchMusicApp()
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OffRampTile(tok, "25m Focus (+5)", Icons.Rounded.Spa, Modifier.weight(1f)) {
                            RelayLinkService.instance?.startFocusTimer(25)
                            startActivity(Intent(this@GuardBlockActivity, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            finish()
                        }
                        OffRampTile(tok, "Go Home", Icons.Rounded.Home, Modifier.weight(1f)) {
                            val home = Intent(Intent.ACTION_MAIN).apply {
                                addCategory(Intent.CATEGORY_HOME)
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(home)
                            finish()
                        }
                    }

                    if (snap.peeksLeftToday > 0 && target != "Settings Protection") {
                        Spacer(Modifier.height(14.dp))
                        Button(
                            onClick = {
                                if (GuardEngine.startInfoPeek(this@GuardBlockActivity)) {
                                    Toast.makeText(this@GuardBlockActivity, "5-minute Info Peek started", Toast.LENGTH_SHORT).show()
                                    finish()
                                } else {
                                    Toast.makeText(this@GuardBlockActivity, "No Info Peeks left today", Toast.LENGTH_SHORT).show()
                                }
                            },
                            colors = ButtonDefaults.buttonColors(containerColor = tok.primaryContainer, contentColor = tok.containerInk),
                            shape = RoundedCornerShape(tok.rRow.dp),
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Text("5m Info Peek (${snap.peeksLeftToday} left today)", fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
                        }
                    }

                    if (snap.hasMasterKey) {
                        Spacer(Modifier.height(8.dp))
                        TextButton(onClick = { showMasterDialog = true }) {
                            Text("Master Key Override", color = tok.ink3, fontSize = 12.sp)
                        }
                    }
                }
            }
        }
    }

    private fun launchPackageOrToast(pkg: String, fallbackMsg: String) {
        val intent = packageManager.getLaunchIntentForPackage(pkg)
        if (intent != null) {
            startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            finish()
        } else {
            Toast.makeText(this, fallbackMsg, Toast.LENGTH_SHORT).show()
        }
    }

    private fun launchMusicApp() {
        val musicPkgs = listOf("com.spotify.music", "com.google.android.apps.youtube.music", "com.apple.android.music")
        for (p in musicPkgs) {
            val i = packageManager.getLaunchIntentForPackage(p)
            if (i != null) {
                startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                finish()
                return
            }
        }
        try {
            val generic = Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_MUSIC)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(generic)
            finish()
        } catch (_: Throwable) {
            Toast.makeText(this, "No music app found", Toast.LENGTH_SHORT).show()
        }
    }

    @Composable
    private fun OffRampTile(tok: TokV2, title: String, icon: ImageVector, modifier: Modifier, onClick: () -> Unit) {
        Row(
            modifier = modifier
                .clip(RoundedCornerShape(tok.rRow.dp))
                .background(tok.wellFill)
                .clickable(onClick = onClick)
                .padding(horizontal = 12.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(icon, contentDescription = null, tint = tok.accent, modifier = Modifier.size(18.dp))
            Text(title, color = tok.ink, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        }
    }

    @Composable
    private fun MasterKeyDialog(tok: TokV2, onDismiss: () -> Unit, onSubmit: (String) -> Unit) {
        var key by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = onDismiss,
            containerColor = tok.surface,
            title = { Text("Master Key Override", color = tok.ink, fontWeight = FontWeight.SemiBold) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("Unlocks Sea Guard on this phone for 15 minutes.", color = tok.ink2, fontSize = 12.sp)
                    OutlinedTextField(
                        value = key,
                        onValueChange = { key = it },
                        placeholder = { Text("Enter Master Key") },
                        visualTransformation = PasswordVisualTransformation(),
                        singleLine = true,
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = { onSubmit(key) }) {
                    Text("Unlock", color = tok.accent, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = onDismiss) { Text("Cancel", color = tok.ink3) }
            },
        )
    }
}
