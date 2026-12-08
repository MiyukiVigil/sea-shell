package tech.miyukivigil.seaphone

import android.Manifest
import android.app.admin.DevicePolicyManager
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.net.Uri
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions

class MainActivity : ComponentActivity() {

    private var linkState by mutableStateOf(RelayLinkService.state)
    private var guardSnap by mutableStateOf<GuardSnapshot?>(null)
    private var permTick by mutableIntStateOf(0)
    private var castMaxDim by mutableIntStateOf(1280)
    private var castFps by mutableIntStateOf(60)
    private var castHevc by mutableStateOf(true)
    private var castAudio by mutableStateOf(false)
    private var pairBusy by mutableStateOf(false)
    private var pairMsg by mutableStateOf("")

    private val linkListener: () -> Unit = {
        runOnUiThread {
            linkState = RelayLinkService.state
            guardSnap = GuardEngine.snapshot(this)
        }
    }

    private val cameraPermLauncher =
        registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) launchQrScannerInternal()
            else Toast.makeText(this, "Camera permission denied — use the 6-digit code instead!", Toast.LENGTH_LONG).show()
        }

    private val qrLauncher = registerForActivityResult(ScanContract()) { result ->
        val raw = result.contents?.trim().orEmpty()
        if (raw.isNotEmpty()) handleScannedQr(raw)
    }

    private val vpnConsentLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { res ->
            if (res.resultCode == RESULT_OK) {
                val i = Intent(this, GuardVpnService::class.java).setAction(GuardVpnService.ACTION_START)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
            }
            permTick++
        }

    private val projectionLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { res ->
            if (res.resultCode == RESULT_OK && res.data != null) {
                val i = Intent(this, RelayLinkService::class.java).apply {
                    action = RelayLinkService.ACTION_PROJECTION
                    putExtra("result_code", res.resultCode)
                    putExtra("data", res.data)
                    putExtra("max_dim", castMaxDim)
                    putExtra("fps", castFps)
                    putExtra("bitrate", if (castMaxDim >= 1920) 12000 else 8000)
                    putExtra("hevc", castHevc)
                    putExtra("audio", castAudio)
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        guardSnap = GuardEngine.snapshot(this)
        ensureRelayServiceRunning()

        setContent {
            val st = linkState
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
            val scheme = if (tok.light) {
                lightColorScheme(
                    primary = tok.accent,
                    onPrimary = tok.accentInk,
                    primaryContainer = tok.primaryContainer,
                    onPrimaryContainer = tok.containerInk,
                    background = tok.bg,
                    onBackground = tok.ink,
                    surface = tok.surface,
                    onSurface = tok.ink,
                    surfaceVariant = tok.wellFill,
                    onSurfaceVariant = tok.ink2,
                )
            } else {
                darkColorScheme(
                    primary = tok.accent,
                    onPrimary = tok.accentInk,
                    primaryContainer = tok.primaryContainer,
                    onPrimaryContainer = tok.containerInk,
                    background = tok.bg,
                    onBackground = tok.ink,
                    surface = tok.surface,
                    onSurface = tok.ink,
                    surfaceVariant = tok.wellFill,
                    onSurfaceVariant = tok.ink2,
                )
            }
            MaterialTheme(colorScheme = scheme) {
                SeaLinkTokApp(tok, st)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        RelayLinkService.addListener(linkListener)
        linkState = RelayLinkService.state
        guardSnap = GuardEngine.snapshot(this)
        permTick++
    }

    override fun onPause() {
        RelayLinkService.removeListener(linkListener)
        super.onPause()
    }

    private fun ensureRelayServiceRunning() {
        val i = Intent(this, RelayLinkService::class.java).setAction(RelayLinkService.ACTION_START)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
        } catch (_: Throwable) {
        }
    }

    private fun startQrScan() {
        val hasCam = ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        if (hasCam) launchQrScannerInternal()
        else cameraPermLauncher.launch(Manifest.permission.CAMERA)
    }

    private fun launchQrScannerInternal() {
        try {
            val opts = ScanOptions().apply {
                setCaptureActivity(PortraitCaptureActivity::class.java)
                setDesiredBarcodeFormats(ScanOptions.QR_CODE)
                setPrompt("Scan the QR code in sea-shell Settings → Phone Link")
                setBeepEnabled(false)
                setOrientationLocked(true)
            }
            qrLauncher.launch(opts)
        } catch (e: Throwable) {
            Toast.makeText(this, "Scanner error: ${e.message}. Use 6-digit code below.", Toast.LENGTH_LONG).show()
        }
    }

    private fun handleScannedQr(raw: String) {
        try {
            val uri = Uri.parse(raw)
            val code = uri.getQueryParameter("code") ?: raw.trim()
            val relay = uri.getQueryParameter("relay") ?: RelayLinkService.DEFAULT_RELAY_URL
            claimPair(relay, code)
        } catch (_: Throwable) {
            claimPair(RelayLinkService.DEFAULT_RELAY_URL, raw)
        }
    }

    private fun claimPair(relayUrl: String, code: String) {
        pairBusy = true
        pairMsg = "Pairing via Cloudflare…"
        RelayLinkService.claimPairingCode(this, relayUrl, code) { _, msg ->
            pairBusy = false
            pairMsg = msg
            Toast.makeText(this, msg, Toast.LENGTH_SHORT).show()
            linkState = RelayLinkService.state
        }
    }

    private fun requestCastStart() {
        val svc = RelayLinkService.instance
        if (svc != null && svc.hasCastProjection()) {
            svc.startLocalCast(castMaxDim, castFps, if (castMaxDim >= 1920) 12000 else 8000, castHevc, castAudio)
            return
        }
        val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        projectionLauncher.launch(mpm.createScreenCaptureIntent())
    }

    @Composable
    private fun SeaLinkTokApp(tok: TokV2, st: LiveLinkState) {
        var tab by remember { mutableIntStateOf(0) }
        var showUrlDialog by remember { mutableStateOf(false) }
        var showAddTreatDialog by remember { mutableStateOf(false) }
        val guard = guardSnap ?: GuardEngine.snapshot(this)

        if (showUrlDialog) {
            OpenUrlDialog(tok, onDismiss = { showUrlDialog = false }) { url ->
                RelayLinkService.instance?.sendOpenUrlToPc(url)
                Toast.makeText(this, "Opened link on PC", Toast.LENGTH_SHORT).show()
                showUrlDialog = false
            }
        }
        if (showAddTreatDialog) {
            AddTreatDialog(tok, onDismiss = { showAddTreatDialog = false }) { title, cost ->
                RelayLinkService.instance?.sendGuardAddReward(title, cost)
                Toast.makeText(this, "Added treat: $title ($cost Pearls)", Toast.LENGTH_SHORT).show()
                showAddTreatDialog = false
            }
        }

        Scaffold(
            containerColor = tok.bg,
            bottomBar = {
                // Clean Tok v2 flat bottom bar separated by 1dp hairline
                Column {
                    Box(Modifier.fillMaxWidth().height(1.dp).background(tok.hairline))
                    NavigationBar(containerColor = tok.surface, tonalElevation = 0.dp) {
                        val items = listOf(
                            Triple("Home", Icons.Rounded.Home, 0),
                            Triple("Controls", Icons.Rounded.Tune, 1),
                            Triple("Cast", Icons.Rounded.Cast, 2),
                            Triple("Status", Icons.Rounded.Notifications, 3),
                        )
                        for ((label, icon, idx) in items) {
                            NavigationBarItem(
                                selected = tab == idx,
                                onClick = { tab = idx },
                                icon = { Icon(icon, contentDescription = label, modifier = Modifier.size(21.dp)) },
                                label = { Text(label, fontSize = 11.sp, fontWeight = if (tab == idx) FontWeight.SemiBold else FontWeight.Normal) },
                                colors = NavigationBarItemDefaults.colors(
                                    selectedIconColor = tok.containerInk,
                                    selectedTextColor = tok.ink,
                                    indicatorColor = tok.primaryContainer,
                                    unselectedIconColor = tok.ink3,
                                    unselectedTextColor = tok.ink3,
                                )
                            )
                        }
                    }
                }
            }
        ) { pad ->
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(pad)
                    .verticalScroll(rememberScrollState())
                    .padding(horizontal = 16.dp, vertical = 14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                TokTopHeader(tok, st)

                if (st.ringing) {
                    Button(
                        onClick = { RelayLinkService.instance?.stopRing() },
                        colors = ButtonDefaults.buttonColors(containerColor = tok.crit, contentColor = Color.White),
                        shape = RoundedCornerShape(tok.rRow.dp),
                        modifier = Modifier.fillMaxWidth().height(48.dp),
                    ) {
                        Icon(Icons.Rounded.NotificationsOff, contentDescription = null)
                        Spacer(Modifier.width(8.dp))
                        Text("Stop Ringing", fontWeight = FontWeight.Bold)
                    }
                }

                when (tab) {
                    0 -> HomeTab(
                        tok, st, guard,
                        onGoStatus = { tab = 3 },
                        onGoCast = { tab = 2 },
                        onOpenUrl = { showUrlDialog = true },
                        onOpenAddTreat = { showAddTreatDialog = true },
                    )
                    1 -> ControlsTab(tok, st)
                    2 -> CastTab(tok, st)
                    3 -> StatusAndSetupTab(tok, st, guard)
                }
                Spacer(Modifier.height(10.dp))
            }
        }
    }

    @Composable
    private fun TokTopHeader(tok: TokV2, st: LiveLinkState) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 2.dp, vertical = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Column(Modifier.weight(1f)) {
                Text("Sea Link", color = tok.ink, fontSize = 22.sp, fontWeight = FontWeight.Bold, letterSpacing = (-0.3).sp)
                Text(
                    text = if (st.paired) "${st.desktopName.ifEmpty { "sea-shell" }} · Tok v2" else "Not paired yet",
                    color = tok.ink3,
                    fontSize = 12.sp,
                )
            }
            val pillBg = when {
                st.desktopOnline -> tok.okWash
                st.relayConnected -> tok.pillBg
                else -> tok.critWash
            }
            val pillFg = when {
                st.desktopOnline -> tok.ok
                st.relayConnected -> tok.accent
                else -> tok.crit
            }
            val pillText = when {
                st.desktopOnline -> "PC Online${if (st.rttMs > 0) " · ${st.rttMs}ms" else ""}"
                st.relayConnected -> "Relay Online"
                st.paired -> "Reconnecting"
                else -> "Unpaired"
            }
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(tok.rSmall.dp))
                    .background(pillBg)
                    .padding(horizontal = 10.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Box(Modifier.size(6.dp).clip(CircleShape).background(pillFg))
                Text(pillText, color = pillFg, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
            }
        }
    }

    @Composable
    private fun HomeTab(
        tok: TokV2,
        st: LiveLinkState,
        guard: GuardSnapshot,
        onGoStatus: () -> Unit,
        onGoCast: () -> Unit,
        onOpenUrl: () -> Unit,
        onOpenAddTreat: () -> Unit,
    ) {
        // 1. Sea Guard Shared Pool Tok Pod
        TokPod(tok) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(
                        modifier = Modifier.size(28.dp).clip(RoundedCornerShape(8.dp)).background(if (guard.locked) tok.critWash else tok.pillBg),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            if (guard.locked) Icons.Rounded.Lock else Icons.Rounded.Shield,
                            contentDescription = null,
                            tint = if (guard.locked) tok.crit else tok.accent,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                    Text("Sea Guard Pool", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                }
                val badgeBg = when {
                    guard.weekendFreeActive -> tok.okWash
                    guard.locked -> tok.critWash
                    else -> tok.okWash
                }
                val badgeFg = if (guard.locked) tok.crit else tok.ok
                val badgeTxt = when {
                    guard.weekendFreeActive -> "Weekend Free"
                    guard.peekActive -> "Info Peek"
                    guard.locked -> "Locked"
                    else -> "Active"
                }
                Box(
                    modifier = Modifier.clip(RoundedCornerShape(tok.rSmall.dp)).background(badgeBg).padding(horizontal = 9.dp, vertical = 4.dp)
                ) {
                    Text(badgeTxt, color = badgeFg, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                }
            }

            Spacer(Modifier.height(12.dp))

            // Tonal well inside pod (matches SeaGuardDrop.qml!)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(tok.rRow.dp))
                    .background(tok.wellFill)
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        text = if (guard.weekendFreeActive) "∞" else "${guard.remainingSecs / 60}m",
                        color = if (guard.locked) tok.crit else if (guard.weekendFreeActive) tok.ok else tok.ink,
                        fontSize = 32.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                    )
                    Column(Modifier.weight(1f)) {
                        Text(
                            text = when {
                                guard.weekendFreeActive -> "Unlimited today"
                                guard.locked -> guard.reason
                                else -> "left in shared pool"
                            },
                            color = if (guard.locked) tok.crit else tok.ink2,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = if (guard.weekendFreeActive) {
                                "${guard.totalUsedSecs / 60}m used · less use = more Pearls"
                            } else {
                                "${guard.totalUsedSecs / 60}m / ${guard.dailyLimitSecs / 60}m · Curfew ${guard.curfewStart}–${guard.curfewEnd}"
                            },
                            color = tok.ink3,
                            fontSize = 11.sp,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
                val frac = if (guard.dailyLimitSecs > 0) (guard.totalUsedSecs.toFloat() / guard.dailyLimitSecs.toFloat()).coerceIn(0f, 1f) else 0f
                Box(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(3.dp)).background(tok.track)) {
                    Box(
                        Modifier
                            .fillMaxWidth(frac)
                            .fillMaxHeight()
                            .clip(RoundedCornerShape(3.dp))
                            .background(if (guard.locked) tok.crit else tok.accent)
                    )
                }
            }

            // Per-device usage breakdown
            if (guard.devices.isNotEmpty()) {
                Spacer(Modifier.height(10.dp))
                Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    for ((dev, secs) in guard.devices.entries.sortedByDescending { it.value }) {
                        val niceName = when {
                            dev == "desktop" -> "PC (sea-shell)"
                            dev == GuardEngine.deviceId(this@MainActivity) -> "This Phone (${Build.MODEL})"
                            dev.startsWith("android-") -> "Phone ${dev.removePrefix("android-").take(4)}"
                            else -> dev
                        }
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Icon(
                                if (dev == "desktop") Icons.Rounded.Computer else Icons.Rounded.Smartphone,
                                contentDescription = null,
                                tint = tok.ink3,
                                modifier = Modifier.size(14.dp),
                            )
                            Text(niceName, color = tok.ink2, fontSize = 12.sp, modifier = Modifier.weight(1f))
                            Text("${secs / 60}m", color = tok.ink, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
                        }
                    }
                }
            }

            // 5-Minute Info Peek CTA if locked
            if (guard.locked && guard.peeksLeftToday > 0) {
                Spacer(Modifier.height(10.dp))
                Button(
                    onClick = {
                        if (GuardEngine.startInfoPeek(this@MainActivity)) {
                            guardSnap = GuardEngine.snapshot(this@MainActivity)
                            Toast.makeText(this@MainActivity, "5m Info Peek started", Toast.LENGTH_SHORT).show()
                        }
                    },
                    colors = ButtonDefaults.buttonColors(containerColor = tok.primaryContainer, contentColor = tok.containerInk),
                    shape = RoundedCornerShape(tok.rRow.dp),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text("5-Minute Info Peek (${guard.peeksLeftToday} left today)", fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
                }
            }
        }

        // 2. Zero-Shame Recovery Quest Banner (only when active)
        RecoveryQuestBanner(tok, st)

        // 3. Living Coastal Reef Companion (replaces static Pearls strip)
        CoastalReefCard(tok, st)

        // 4. Pinned Real-Life Treat Jar
        PinnedTreatJarCard(
            tok = tok,
            st = st,
            onOpenAddDialog = onOpenAddTreat,
            onCyclePin = {
                val list = st.catalog
                if (list.isNotEmpty()) {
                    val idx = list.indexOfFirst { it.id == st.pinnedRewardId }
                    val next = list[(idx + 1) % list.size]
                    RelayLinkService.instance?.sendGuardPinReward(next.id)
                    Toast.makeText(this@MainActivity, "Pinned: ${next.title}", Toast.LENGTH_SHORT).show()
                }
            },
            onRedeemPinned = {
                RelayLinkService.instance?.sendGuardRedeem(st.pinnedRewardId)
                Toast.makeText(this@MainActivity, "Enjoy your treat! 🎉", Toast.LENGTH_SHORT).show()
            },
        )

        // 5. Built-in 25m / 50m Focus-to-Earn Timer
        FocusTimerCard(tok, st)

        // 6. Time Reclaimed & 7-Day Tide Sparkline
        TideSparklineAndReclaimedCard(tok, st, guard)

        // 7. Coastal Milestone Badges Shelf
        BadgesShelfCard(tok, st)

        // 8. Quick Handoff Actions
        if (!st.paired) {
            TokPod(tok) {
                Text("Pair with sea-shell", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                Spacer(Modifier.height(4.dp))
                Text("Works anywhere via Cloudflare E2EE Relay (5G, Wi-Fi, or USB).", color = tok.ink2, fontSize = 12.sp)
                Spacer(Modifier.height(12.dp))
                Button(
                    onClick = onGoStatus,
                    colors = ButtonDefaults.buttonColors(containerColor = tok.accent, contentColor = tok.accentInk),
                    shape = RoundedCornerShape(tok.rRow.dp),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Icon(Icons.Rounded.QrCodeScanner, contentDescription = null, modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(8.dp))
                    Text("Pair with QR or 6-Digit Code", fontWeight = FontWeight.SemiBold)
                }
            }
        } else {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                TokTile(tok, "Cast Screen", if (st.castActive) "${st.castFps} fps live" else "Zero-copy GPU", Icons.Rounded.Cast, Modifier.weight(1f), onGoCast)
                TokTile(tok, "Send Clip", "Push to PC", Icons.Rounded.ContentPaste, Modifier.weight(1f)) {
                    val cm = getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                    val txt = cm?.primaryClip?.getItemAt(0)?.coerceToText(this@MainActivity)?.toString().orEmpty()
                    if (txt.isNotEmpty()) {
                        RelayLinkService.instance?.sendClipboardToPc(txt)
                        Toast.makeText(this@MainActivity, "Sent clipboard to PC", Toast.LENGTH_SHORT).show()
                    } else {
                        Toast.makeText(this@MainActivity, "Clipboard is empty", Toast.LENGTH_SHORT).show()
                    }
                }
            }
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                TokTile(tok, "Open Link", "Launch on PC", Icons.Rounded.OpenInBrowser, Modifier.weight(1f), onOpenUrl)
                TokTile(tok, "Lock PC", "Instant hyprlock", Icons.Rounded.Lock, Modifier.weight(1f)) {
                    RelayLinkService.instance?.sendPcAction("lock")
                }
            }
        }
    }

    @Composable
    private fun ControlsTab(tok: TokV2, st: LiveLinkState) {
        if (st.lastActionFeedback.isNotEmpty()) {
            val isOk = st.lastActionFeedback.startsWith("✓")
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(tok.rRow.dp))
                    .background(if (isOk) tok.okWash else tok.critWash)
                    .padding(horizontal = 14.dp, vertical = 10.dp)
            ) {
                Text(st.lastActionFeedback, color = if (isOk) tok.ok else tok.crit, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
            }
        }

        TokPod(tok) {
            Text("PC Media & Volume", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(4.dp))
            Text(
                text = if (st.mediaTitle.isNotEmpty()) "${st.mediaTitle}${if (st.mediaArtist.isNotEmpty()) " — ${st.mediaArtist}" else ""}"
                       else "No active media player on PC",
                color = tok.ink2,
                fontSize = 12.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(12.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TokControlPill(tok, Icons.Rounded.SkipPrevious, "Prev", Modifier.weight(1f)) { RelayLinkService.instance?.sendPcAction("media_prev") }
                TokControlPill(tok, Icons.Rounded.PlayArrow, "Play", Modifier.weight(1f), primary = true) { RelayLinkService.instance?.sendPcAction("media_play_pause") }
                TokControlPill(tok, Icons.Rounded.SkipNext, "Next", Modifier.weight(1f)) { RelayLinkService.instance?.sendPcAction("media_next") }
            }
            Spacer(Modifier.height(12.dp))
            var sliderVal by remember(st.pcVolume) { mutableFloatStateOf(st.pcVolume.toFloat()) }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                IconButton(onClick = { RelayLinkService.instance?.sendPcAction("vol_mute") }) {
                    Icon(
                        if (st.pcMuted) Icons.AutoMirrored.Rounded.VolumeOff else Icons.AutoMirrored.Rounded.VolumeUp,
                        contentDescription = "Mute",
                        tint = if (st.pcMuted) tok.crit else tok.accent,
                    )
                }
                Slider(
                    value = sliderVal,
                    onValueChange = { sliderVal = it },
                    onValueChangeFinished = { RelayLinkService.instance?.sendPcAction("vol_set:${sliderVal.toInt()}") },
                    valueRange = 0f..100f,
                    modifier = Modifier.weight(1f),
                    colors = SliderDefaults.colors(thumbColor = tok.accent, activeTrackColor = tok.accent, inactiveTrackColor = tok.track),
                )
                Text("${sliderVal.toInt()}%", color = tok.ink2, fontSize = 12.sp, fontFamily = FontFamily.Monospace)
            }
        }

        val deckItems = listOf(
            Triple("Lock PC", Icons.Rounded.Lock, "lock"),
            Triple("Sleep", Icons.Rounded.Bedtime, "sleep"),
            Triple("Dark Mode", Icons.Rounded.DarkMode, "darkmode"),
            Triple("Game Mode", Icons.Rounded.SportsEsports, "gamemode"),
            Triple("Wallpaper", Icons.Rounded.Wallpaper, "next_wallpaper"),
            Triple("Screenshot", Icons.Rounded.ScreenshotMonitor, "screenshot"),
            Triple("Dashboard", Icons.Rounded.Dashboard, "dashboard"),
            Triple("Find PC", Icons.Rounded.NotificationsActive, "find_pc"),
            Triple("Next Win", Icons.Rounded.Tab, "window_next"),
            Triple("Close Win", Icons.Rounded.Close, "window_close"),
        )
        for (pair in deckItems.chunked(2)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for ((label, icon, act) in pair) {
                    TokTile(tok, label, "PC action", icon, Modifier.weight(1f)) {
                        RelayLinkService.instance?.sendPcAction(act)
                    }
                }
            }
        }
    }

    @Composable
    private fun CastTab(tok: TokV2, st: LiveLinkState) {
        TokPod(tok) {
            Text("Zero-Copy Rust Screen Cast", color = tok.ink, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(4.dp))
            Text(
                "Direct hardware HEVC/H.264 stream to sea-cast-view (:17170) with VAAPI DMA-BUF zero-copy presentation.",
                color = tok.ink2,
                fontSize = 12.sp,
            )
            Spacer(Modifier.height(12.dp))
            Row(
                modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(tok.rRow.dp)).background(tok.wellFill).padding(12.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(st.castInfo, color = if (st.castActive) tok.ok else tok.ink2, fontSize = 12.sp, fontFamily = FontFamily.Monospace)
                if (st.castActive) {
                    Text(
                        "${st.castFps} fps · ${"%.1f".format(st.castMbps)} Mbps",
                        color = tok.accent,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                    )
                }
            }

            Spacer(Modifier.height(14.dp))
            Text("Resolution", color = tok.ink3, fontSize = 11.sp)
            Spacer(Modifier.height(6.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for ((lbl, dim) in listOf("720p" to 960, "1080p" to 1280, "Native" to 1920)) {
                    TokChip(tok, lbl, castMaxDim == dim) { castMaxDim = dim }
                }
            }

            Spacer(Modifier.height(10.dp))
            Text("Frame Rate & Codec", color = tok.ink3, fontSize = 11.sp)
            Spacer(Modifier.height(6.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (f in listOf(60, 90)) {
                    TokChip(tok, "${f}fps", castFps == f) { castFps = f }
                }
                TokChip(tok, if (castHevc) "HEVC" else "H.264", castHevc) { castHevc = !castHevc }
                TokChip(tok, "Audio", castAudio) { castAudio = !castAudio }
            }

            Spacer(Modifier.height(16.dp))
            Button(
                onClick = {
                    if (st.castActive) RelayLinkService.instance?.stopLocalCast()
                    else requestCastStart()
                },
                colors = ButtonDefaults.buttonColors(
                    containerColor = if (st.castActive) tok.crit else tok.accent,
                    contentColor = if (st.castActive) Color.White else tok.accentInk,
                ),
                shape = RoundedCornerShape(tok.rRow.dp),
                modifier = Modifier.fillMaxWidth().height(48.dp),
            ) {
                Icon(if (st.castActive) Icons.Rounded.Stop else Icons.Rounded.Cast, contentDescription = null)
                Spacer(Modifier.width(8.dp))
                Text(if (st.castActive) "Stop Casting" else "Start Zero-Copy Cast", fontWeight = FontWeight.Bold)
            }
        }
    }

    @Composable
    private fun StatusAndSetupTab(tok: TokV2, st: LiveLinkState, guard: GuardSnapshot) {
        var codeInput by remember { mutableStateOf("") }

        // 1. Connection, Usage & Live Notification Summary Card
        TokPod(tok) {
            Text("Live Connection & Limits", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(10.dp))
            StatusKvRow(tok, "Cloudflare Relay", if (st.relayConnected) "Connected (${st.rttMs}ms)" else "Disconnected", if (st.relayConnected) tok.ok else tok.crit)
            StatusKvRow(tok, "Desktop PC", if (st.desktopOnline) "${st.desktopName} Online" else "Offline", if (st.desktopOnline) tok.ok else tok.ink3)
            StatusKvRow(tok, "Pool Today", if (guard.weekendFreeActive) "Unlimited (${guard.totalUsedSecs / 60}m used)" else "${guard.remainingSecs / 60}m left / ${guard.dailyLimitSecs / 60}m", tok.ink)
            StatusKvRow(tok, "Night Curfew", "${guard.curfewStart} – ${guard.curfewEnd} (Weekdays)", tok.accent)
            StatusKvRow(tok, "Tide Pearls", "${st.pearls} Pearls · +${st.projectedPearlsToday} tonight", tok.ok)
            StatusKvRow(tok, "Info Peeks Left", "${guard.peeksLeftToday} × 5m peeks today", tok.ink2)
        }

        // 2. Live Activity & Notifications Feed
        TokPod(tok) {
            Text("Recent Activity", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(8.dp))
            if (st.recentEvents.isEmpty()) {
                Text("No recent events yet. PC control ACKs, peeks, and sync events appear here.", color = tok.ink3, fontSize = 12.sp)
            } else {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    for (ev in st.recentEvents.take(8)) {
                        Text(ev, color = tok.ink2, fontSize = 12.sp, fontFamily = FontFamily.Monospace)
                    }
                }
            }
        }

        // 3. Pairing Card (QR + 6-Digit Code)
        TokPod(tok) {
            Text("Pair with sea-shell", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(4.dp))
            Text("Open Settings → Phone Link on PC, click Pair Phone, then scan QR or enter the 6-character code.", color = tok.ink2, fontSize = 12.sp)
            Spacer(Modifier.height(12.dp))
            Button(
                onClick = { startQrScan() },
                colors = ButtonDefaults.buttonColors(containerColor = tok.accent, contentColor = tok.accentInk),
                shape = RoundedCornerShape(tok.rRow.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Icon(Icons.Rounded.QrCodeScanner, contentDescription = null, modifier = Modifier.size(18.dp))
                Spacer(Modifier.width(8.dp))
                Text("Scan QR Code", fontWeight = FontWeight.SemiBold)
            }
            Spacer(Modifier.height(10.dp))
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(
                    value = codeInput,
                    onValueChange = { codeInput = it.uppercase().take(8) },
                    placeholder = { Text("6-DIGIT CODE", fontFamily = FontFamily.Monospace) },
                    singleLine = true,
                    modifier = Modifier.weight(1f),
                )
                Button(
                    enabled = !pairBusy && codeInput.trim().length >= 4,
                    onClick = { claimPair(RelayLinkService.DEFAULT_RELAY_URL, codeInput) },
                    colors = ButtonDefaults.buttonColors(containerColor = tok.primaryContainer, contentColor = tok.containerInk),
                    shape = RoundedCornerShape(tok.rRow.dp),
                ) {
                    Text(if (pairBusy) "…" else "Pair", fontWeight = FontWeight.SemiBold)
                }
            }
            if (pairMsg.isNotEmpty()) {
                Spacer(Modifier.height(8.dp))
                Text(pairMsg, color = tok.accent, fontSize = 12.sp)
            }
            if (st.paired) {
                Spacer(Modifier.height(6.dp))
                TextButton(onClick = {
                    RelayLinkService.clearConfig(this@MainActivity)
                    pairMsg = "Unpaired"
                }) {
                    Text("Unpair ${st.desktopName}", color = tok.crit, fontSize = 12.sp)
                }
            }
        }

        // 4. Permissions & Sea Guard Hardening
        @Suppress("UNUSED_VARIABLE")
        val tick = permTick
        val accOn = RemoteControlService.instance != null
        val vpnOn = GuardVpnService.running
        val notifOn = NotificationBridgeService.instance != null
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
        val battOn = pm?.isIgnoringBatteryOptimizations(packageName) == true
        val dpm = getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
        val adminComp = ComponentName(this, GuardDeviceAdminReceiver::class.java)
        val adminOn = dpm?.isAdminActive(adminComp) == true

        TokPod(tok) {
            Text("Permissions & Sea Guard", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(8.dp))
            var pauseOn by remember { mutableStateOf(RelayLinkService.isMindfulPauseEnabled(this@MainActivity)) }
            PermRow(tok, "4s Mindful Breath Pause (+2 Pearls)", pauseOn) {
                pauseOn = !pauseOn
                RelayLinkService.setMindfulPauseEnabled(this@MainActivity, pauseOn)
                Toast.makeText(
                    this@MainActivity,
                    if (pauseOn) "4s Mindful Pause enabled" else "4s Mindful Pause paused",
                    Toast.LENGTH_SHORT
                ).show()
            }
            PermRow(tok, "Accessibility (Touch & App Blocker)", accOn) { startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)) }
            PermRow(tok, "Sea Guard DNS Blocker (Local VPN)", vpnOn) {
                if (vpnOn) {
                    startService(Intent(this@MainActivity, GuardVpnService::class.java).setAction(GuardVpnService.ACTION_STOP))
                    permTick++
                } else {
                    val prep = VpnService.prepare(this@MainActivity)
                    if (prep != null) vpnConsentLauncher.launch(prep)
                    else {
                        val i = Intent(this@MainActivity, GuardVpnService::class.java).setAction(GuardVpnService.ACTION_START)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i) else startService(i)
                        permTick++
                    }
                }
            }
            PermRow(tok, "Notifications Bridge", notifOn) { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }
            PermRow(tok, "Keep Alive (Ignore Battery Opt.)", battOn) {
                try {
                    startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply { data = Uri.parse("package:$packageName") })
                } catch (_: Throwable) {
                    startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                }
            }
            PermRow(tok, "Uninstall Protection (Device Admin)", adminOn) {
                startActivity(Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN).apply {
                    putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, adminComp)
                    putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION, "Keeps Sea Guard active.")
                })
            }
        }
    }

    @Composable
    private fun OpenUrlDialog(tok: TokV2, onDismiss: () -> Unit, onSend: (String) -> Unit) {
        var text by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = onDismiss,
            containerColor = tok.surface,
            title = { Text("Open Link on PC", color = tok.ink, fontWeight = FontWeight.SemiBold) },
            text = {
                OutlinedTextField(
                    value = text,
                    onValueChange = { text = it },
                    placeholder = { Text("https://...") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(onClick = { if (text.isNotBlank()) onSend(text) }) {
                    Text("Open", color = tok.accent, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = onDismiss) { Text("Cancel", color = tok.ink3) }
            },
        )
    }

    // Pure Tok v2 tonal surface pod (no harsh border — depth from surface vs bg!)
    @Composable
    private fun TokPod(tok: TokV2, content: @Composable ColumnScope.() -> Unit) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(tok.rPod.dp))
                .background(tok.surface)
                .padding(16.dp),
            content = content,
        )
    }

    @Composable
    private fun TokTile(tok: TokV2, title: String, sub: String, icon: ImageVector, modifier: Modifier, onClick: () -> Unit) {
        Column(
            modifier = modifier
                .clip(RoundedCornerShape(tok.rPod.dp))
                .background(tok.surface)
                .clickable(onClick = onClick)
                .padding(14.dp),
        ) {
            Box(
                modifier = Modifier.size(32.dp).clip(RoundedCornerShape(9.dp)).background(tok.pillBg),
                contentAlignment = Alignment.Center,
            ) {
                Icon(icon, contentDescription = null, tint = tok.accent, modifier = Modifier.size(18.dp))
            }
            Spacer(Modifier.height(10.dp))
            Text(title, color = tok.ink, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
            Text(sub, color = tok.ink3, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }

    @Composable
    private fun TokControlPill(tok: TokV2, icon: ImageVector, label: String, modifier: Modifier, primary: Boolean = false, onClick: () -> Unit) {
        Row(
            modifier = modifier
                .clip(RoundedCornerShape(tok.rRow.dp))
                .background(if (primary) tok.primaryContainer else tok.wellFill)
                .clickable(onClick = onClick)
                .padding(vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.Center,
        ) {
            Icon(icon, contentDescription = label, tint = if (primary) tok.containerInk else tok.ink2, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(5.dp))
            Text(label, color = if (primary) tok.containerInk else tok.ink, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
        }
    }

    @Composable
    private fun TokChip(tok: TokV2, label: String, selected: Boolean, onClick: () -> Unit) {
        Box(
            modifier = Modifier
                .clip(RoundedCornerShape(tok.rSmall.dp))
                .background(if (selected) tok.primaryContainer else tok.wellFill)
                .clickable(onClick = onClick)
                .padding(horizontal = 12.dp, vertical = 7.dp)
        ) {
            Text(
                label,
                color = if (selected) tok.containerInk else tok.ink2,
                fontSize = 12.sp,
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                fontFamily = FontFamily.Monospace,
            )
        }
    }

    @Composable
    private fun StatusKvRow(tok: TokV2, k: String, v: String, valueColor: Color) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(vertical = 5.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(k, color = tok.ink3, fontSize = 12.sp)
            Text(v, color = valueColor, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
        }
    }

    @Composable
    private fun PermRow(tok: TokV2, label: String, enabled: Boolean, onClick: () -> Unit) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(tok.rSmall.dp))
                .clickable(onClick = onClick)
                .padding(vertical = 9.dp, horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(label, color = tok.ink2, fontSize = 13.sp, modifier = Modifier.weight(1f))
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(tok.rSmall.dp))
                    .background(if (enabled) tok.okWash else tok.warnWash)
                    .padding(horizontal = 10.dp, vertical = 4.dp)
            ) {
                Text(if (enabled) "On" else "Enable", color = if (enabled) tok.ok else tok.warn, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}
