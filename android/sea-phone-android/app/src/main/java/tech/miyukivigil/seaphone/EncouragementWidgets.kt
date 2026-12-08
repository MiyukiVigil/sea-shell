package tech.miyukivigil.seaphone

import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * Living zero-guilt Coastal Reef Canvas (Tok v2 palette).
 * Evolves as Lifetime Pearls grow: Kelp & Shells -> Corals -> Clownfish -> Jellyfish -> Sea Turtle -> Manta Ray.
 * Nothing ever dies on a bad day.
 */
@Composable
fun CoastalReefCard(tok: TokV2, st: LiveLinkState) {
    val inf = rememberInfiniteTransition(label = "reef")
    val phase by inf.animateFloat(
        initialValue = 0f,
        targetValue = (2f * PI).toFloat(),
        animationSpec = infiniteRepeatable(tween(7000, easing = LinearEasing), RepeatMode.Restart),
        label = "sway",
    )

    val stage = when {
        st.lifetimePearls >= 400 -> 5 // Abyssal Guardian (Manta Ray)
        st.lifetimePearls >= 200 -> 4 // Tide Master (Sea Turtle)
        st.lifetimePearls >= 100 -> 3 // Reef Keeper (Jellyfish)
        st.lifetimePearls >= 40 -> 2  // Tide Pool (Clownfish)
        st.lifetimePearls >= 10 -> 1  // Coral Sprouts
        else -> 0                     // Calm Shallows
    }

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(tok.rPod.dp))
            .background(tok.surface)
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f)) {
                Text("Coastal Reef · ${st.rank}", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                Text(
                    "${st.pearls} Pearls · ${st.streakDays}d streak${if (st.streakShields > 0) " · ${st.streakShields} shield" else ""}",
                    color = tok.ink3,
                    fontSize = 11.sp,
                    fontFamily = FontFamily.Monospace,
                )
            }
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(tok.rSmall.dp))
                    .background(tok.okWash)
                    .padding(horizontal = 9.dp, vertical = 4.dp)
            ) {
                Text("+${st.projectedPearlsToday} tonight", color = tok.ok, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
            }
        }

        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(112.dp)
                .clip(RoundedCornerShape(tok.rRow.dp))
        ) {
            Canvas(Modifier.fillMaxSize()) {
                val w = size.width
                val h = size.height

                // Calm ocean gradient derived from Tok accent
                drawRect(
                    brush = Brush.verticalGradient(
                        listOf(
                            tok.accent.copy(alpha = if (tok.light) 0.16f else 0.24f),
                            tok.accent.copy(alpha = if (tok.light) 0.06f else 0.09f),
                            tok.wellFill,
                        )
                    )
                )

                // Soft seabed contour
                val bed = Path().apply {
                    moveTo(0f, h * 0.80f)
                    cubicTo(w * 0.30f, h * 0.72f, w * 0.65f, h * 0.88f, w, h * 0.76f)
                    lineTo(w, h)
                    lineTo(0f, h)
                    close()
                }
                drawPath(bed, color = tok.accent.copy(alpha = 0.16f))

                // Swaying kelp fronds (always present — calm & alive)
                val kelpXs = listOf(0.12f, 0.18f, 0.82f, 0.89f)
                kelpXs.forEachIndexed { idx, fx ->
                    val sway = sin(phase + idx * 1.1f) * 8f
                    val baseX = w * fx
                    val topY = h * (if (idx % 2 == 0) 0.34f else 0.44f)
                    val p = Path().apply {
                        moveTo(baseX, h * 0.90f)
                        quadraticTo(baseX + sway, h * 0.62f, baseX + sway * 1.4f, topY)
                    }
                    drawPath(
                        p,
                        color = tok.ok.copy(alpha = 0.55f),
                        style = Stroke(width = 3.2.dp.toPx(), cap = StrokeCap.Round),
                    )
                }

                // Rising pearl bubbles
                for (i in 0 until 4) {
                    val bProgress = ((phase / (2f * PI).toFloat()) + i * 0.25f) % 1f
                    val bx = w * (0.24f + i * 0.18f) + sin(phase + i) * 5f
                    val by = h * (0.85f - bProgress * 0.72f)
                    drawCircle(
                        color = tok.accent.copy(alpha = (1f - bProgress) * 0.45f),
                        radius = (2.5f + (i % 2) * 1.5f).dp.toPx(),
                        center = Offset(bx, by),
                    )
                }

                // Stage >= 1: Coral blooms
                if (stage >= 1) {
                    val coralC = tok.warn.copy(alpha = 0.65f)
                    drawCircle(coralC, radius = 9.dp.toPx(), center = Offset(w * 0.32f, h * 0.82f))
                    drawCircle(coralC.copy(alpha = 0.45f), radius = 6.dp.toPx(), center = Offset(w * 0.37f, h * 0.85f))
                    drawCircle(tok.accent.copy(alpha = 0.50f), radius = 7.dp.toPx(), center = Offset(w * 0.68f, h * 0.84f))
                }

                // Stage >= 2: Swimming clownfish / reef fish
                if (stage >= 2) {
                    val fx = w * (0.38f + 0.16f * sin(phase))
                    val fy = h * (0.48f + 0.06f * cos(phase * 1.5f))
                    val fishColor = tok.warn
                    drawOval(fishColor, topLeft = Offset(fx - 10.dp.toPx(), fy - 5.dp.toPx()), size = Size(20.dp.toPx(), 10.dp.toPx()))
                    val tail = Path().apply {
                        moveTo(fx - 9.dp.toPx(), fy)
                        lineTo(fx - 16.dp.toPx(), fy - 5.dp.toPx())
                        lineTo(fx - 16.dp.toPx(), fy + 5.dp.toPx())
                        close()
                    }
                    drawPath(tail, color = fishColor.copy(alpha = 0.85f))
                }

                // Stage >= 3: Drifting jellyfish
                if (stage >= 3) {
                    val jx = w * 0.66f + cos(phase) * 10f
                    val jy = h * 0.32f + sin(phase * 1.3f) * 6f
                    drawArc(
                        color = tok.accent.copy(alpha = 0.72f),
                        startAngle = 180f,
                        sweepAngle = 180f,
                        useCenter = true,
                        topLeft = Offset(jx - 11.dp.toPx(), jy - 8.dp.toPx()),
                        size = Size(22.dp.toPx(), 16.dp.toPx()),
                    )
                }

                // Stage >= 4: Gliding sea turtle silhouette
                if (stage >= 4) {
                    val tx = w * (0.50f + 0.20f * cos(phase * 0.7f))
                    val ty = h * 0.26f + sin(phase) * 4f
                    drawOval(
                        color = tok.ok.copy(alpha = 0.75f),
                        topLeft = Offset(tx - 13.dp.toPx(), ty - 7.dp.toPx()),
                        size = Size(26.dp.toPx(), 14.dp.toPx()),
                    )
                    drawCircle(tok.ok.copy(alpha = 0.85f), radius = 4.dp.toPx(), center = Offset(tx + 15.dp.toPx(), ty))
                }
            }

            // Subtle corner species caption
            val speciesLabel = when (stage) {
                0 -> "Calm Shallows · ${st.nextRankPearls - st.lifetimePearls} Pearls to Corals"
                1 -> "Coral Sprouts thriving"
                2 -> "Reef Fish swimming"
                3 -> "Jellyfish drifting"
                4 -> "Sea Turtle gliding"
                else -> "Full Sanctuary thriving"
            }
            Box(
                modifier = Modifier
                    .align(Alignment.BottomStart)
                    .padding(8.dp)
                    .clip(RoundedCornerShape(tok.rSmall.dp))
                    .background(tok.surface.copy(alpha = 0.78f))
                    .padding(horizontal = 8.dp, vertical = 3.dp)
            ) {
                Text(speciesLabel, color = tok.ink2, fontSize = 10.sp, fontFamily = FontFamily.Monospace)
            }
        }
    }
}

@Composable
fun RecoveryQuestBanner(tok: TokV2, st: LiveLinkState) {
    if (st.recoveryQuestTarget <= 0) return
    val leftFocus = (2 - st.recoveryQuestFocusDone).coerceAtLeast(1)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(tok.rPod.dp))
            .background(tok.warnWash)
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(Icons.Rounded.AutoAwesome, contentDescription = null, tint = tok.warn, modifier = Modifier.size(20.dp))
        Column(Modifier.weight(1f)) {
            Text(
                "Streak Recovery Quest · Restore ${st.recoveryQuestTarget}d",
                color = tok.warn,
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold,
            )
            Text(
                "Stay under 50% today OR finish $leftFocus more 25m Focus session(s) — zero shame!",
                color = tok.ink2,
                fontSize = 11.sp,
            )
        }
    }
}

@Composable
fun PinnedTreatJarCard(
    tok: TokV2,
    st: LiveLinkState,
    onOpenAddDialog: () -> Unit,
    onCyclePin: () -> Unit,
    onRedeemPinned: () -> Unit,
) {
    val cost = st.pinnedCost.coerceAtLeast(1L)
    val frac = (st.pearls.toFloat() / cost.toFloat()).coerceIn(0f, 1f)
    val canRedeem = st.pearls >= cost && st.pinnedTitle.isNotBlank()

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(tok.rPod.dp))
            .background(tok.surface)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(
                    modifier = Modifier.size(28.dp).clip(RoundedCornerShape(8.dp)).background(tok.pillBg),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.CardGiftcard, contentDescription = null, tint = tok.accent, modifier = Modifier.size(16.dp))
                }
                Text("Treat Jar", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                if (st.catalog.size > 1) {
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(tok.rSmall.dp))
                            .background(tok.wellFill)
                            .clickable(onClick = onCyclePin)
                            .padding(horizontal = 8.dp, vertical = 4.dp)
                    ) {
                        Text("Swap", color = tok.ink2, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(tok.rSmall.dp))
                        .background(tok.primaryContainer)
                        .clickable(onClick = onOpenAddDialog)
                        .padding(horizontal = 8.dp, vertical = 4.dp)
                ) {
                    Text("+ Treat", color = tok.containerInk, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(tok.rRow.dp))
                .background(tok.wellFill)
                .padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                Text(
                    st.pinnedTitle.ifBlank { "Guilt-free movie night" },
                    color = tok.ink,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Text(
                    "${st.pearls} / $cost Pearls",
                    color = if (canRedeem) tok.ok else tok.accent,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                )
            }
            Box(Modifier.fillMaxWidth().height(7.dp).clip(RoundedCornerShape(4.dp)).background(tok.track)) {
                Box(
                    Modifier
                        .fillMaxWidth(frac)
                        .fillMaxHeight()
                        .clip(RoundedCornerShape(4.dp))
                        .background(if (canRedeem) tok.ok else tok.accent)
                )
            }
            if (canRedeem) {
                Button(
                    onClick = onRedeemPinned,
                    colors = ButtonDefaults.buttonColors(containerColor = tok.ok, contentColor = Color.White),
                    shape = RoundedCornerShape(tok.rSmall.dp),
                    modifier = Modifier.fillMaxWidth().height(38.dp),
                    contentPadding = PaddingValues(vertical = 4.dp),
                ) {
                    Text("Redeem Treat Now!", fontWeight = FontWeight.Bold, fontSize = 12.sp)
                }
            }
        }
    }
}

@Composable
fun FocusTimerCard(tok: TokV2, st: LiveLinkState) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(tok.rPod.dp))
            .background(tok.surface)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(
                    modifier = Modifier.size(28.dp).clip(RoundedCornerShape(8.dp)).background(tok.okWash),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(Icons.Rounded.Spa, contentDescription = null, tint = tok.ok, modifier = Modifier.size(16.dp))
                }
                Column {
                    Text("Focus to Earn", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                    Text("${st.focusMinsToday}m focused today · +5 Pearls / 25m", color = tok.ink3, fontSize = 11.sp, fontFamily = FontFamily.Monospace)
                }
            }
            if (st.focusRunning) {
                val m = st.focusRemainingSecs / 60
                val s = st.focusRemainingSecs % 60
                Text(
                    "%02d:%02d".format(m, s),
                    color = tok.ok,
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                )
            }
        }

        if (st.focusRunning) {
            Button(
                onClick = { RelayLinkService.instance?.stopFocusTimer() },
                colors = ButtonDefaults.buttonColors(containerColor = tok.critWash, contentColor = tok.crit),
                shape = RoundedCornerShape(tok.rRow.dp),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text("Stop Focus Session", fontWeight = FontWeight.SemiBold, fontSize = 13.sp)
            }
        } else {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Button(
                    onClick = { RelayLinkService.instance?.startFocusTimer(25) },
                    colors = ButtonDefaults.buttonColors(containerColor = tok.primaryContainer, contentColor = tok.containerInk),
                    shape = RoundedCornerShape(tok.rRow.dp),
                    modifier = Modifier.weight(1f),
                ) {
                    Text("25m Focus (+5)", fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
                }
                Button(
                    onClick = { RelayLinkService.instance?.startFocusTimer(50) },
                    colors = ButtonDefaults.buttonColors(containerColor = tok.wellFill, contentColor = tok.ink),
                    shape = RoundedCornerShape(tok.rRow.dp),
                    modifier = Modifier.weight(1f),
                ) {
                    Text("50m Deep (+10)", fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
                }
            }
        }
    }
}

@Composable
fun TideSparklineAndReclaimedCard(tok: TokV2, st: LiveLinkState, guard: GuardSnapshot) {
    val weekHrs = st.weekReclaimedSecs / 3600
    val weekMins = (st.weekReclaimedSecs % 3600) / 60

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(tok.rPod.dp))
            .background(tok.surface)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Text("Time Reclaimed & 7d Tide", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Text(
                if (weekHrs > 0) "${weekHrs}h ${weekMins}m" else "${weekMins}m",
                color = tok.ok,
                fontSize = 13.sp,
                fontWeight = FontWeight.Bold,
                fontFamily = FontFamily.Monospace,
            )
        }

        Text(
            text = st.reclaimedEquiv.ifBlank { "Protecting your calm focus this week" },
            color = tok.ink2,
            fontSize = 12.sp,
        )

        // 7-day bar chart (history + today)
        val bars = buildList {
            for (d in st.dailyHistory.takeLast(6)) add(d)
            add(
                DailyTideDay(
                    day = "Today",
                    usedMins = (guard.totalUsedSecs / 60).toInt(),
                    limitMins = (guard.dailyLimitSecs / 60).toInt().coerceAtLeast(1),
                    isWeekend = guard.weekendFreeActive,
                )
            )
        }

        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(54.dp)
                .clip(RoundedCornerShape(tok.rSmall.dp))
                .background(tok.wellFill)
                .padding(horizontal = 10.dp, vertical = 8.dp)
        ) {
            val count = bars.size.coerceAtLeast(1)
            val gap = 8.dp.toPx()
            val barW = ((size.width - gap * (count - 1)) / count).coerceAtLeast(6f)
            bars.forEachIndexed { i, item ->
                val ratio = (item.usedMins.toFloat() / item.limitMins.toFloat()).coerceIn(0.08f, 1f)
                val barH = size.height * ratio
                val x = i * (barW + gap)
                val color = when {
                    item.isWeekend -> tok.accent
                    item.usedMins * 2 <= item.limitMins -> tok.ok
                    item.usedMins < item.limitMins -> tok.accent
                    else -> tok.warn
                }
                drawRoundRect(
                    color = tok.track,
                    topLeft = Offset(x, 0f),
                    size = Size(barW, size.height),
                    cornerRadius = CornerRadius(4.dp.toPx(), 4.dp.toPx()),
                )
                drawRoundRect(
                    color = color,
                    topLeft = Offset(x, size.height - barH),
                    size = Size(barW, barH),
                    cornerRadius = CornerRadius(4.dp.toPx(), 4.dp.toPx()),
                )
            }
        }

        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(
                "Turn-aways today: ${st.turnAwaysToday} · total ${st.lifetimeTurnAways}",
                color = tok.ink3,
                fontSize = 11.sp,
                fontFamily = FontFamily.Monospace,
            )
            Text(
                "Badges: ${st.badgesUnlocked}/${st.badgesTotal}",
                color = tok.accent,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                fontFamily = FontFamily.Monospace,
            )
        }
    }
}

@Composable
fun BadgesShelfCard(tok: TokV2, st: LiveLinkState) {
    val defs = listOf(
        Triple("first_turn_away", "First Turn-Away", "+5 Pearls"),
        Triple("night_owl_tamed", "Night Owl Tamed", "+15 Pearls"),
        Triple("weekend_zen", "Weekend Zen", "+15 Pearls"),
        Triple("seven_day_tide", "7-Day Tide", "+25 Pearls"),
        Triple("ten_hours_reclaimed", "10h Reclaimed", "+30 Pearls"),
        Triple("deep_focus", "Deep Focus", "+20 Pearls"),
    )
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(tok.rPod.dp))
            .background(tok.surface)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text("Coastal Milestone Badges", color = tok.ink, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
        for (pair in defs.chunked(2)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for ((id, title, bonus) in pair) {
                    val unlocked = st.unlockedBadges.contains(id)
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(tok.rRow.dp))
                            .background(if (unlocked) tok.okWash else tok.wellFill)
                            .padding(horizontal = 10.dp, vertical = 9.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(7.dp),
                    ) {
                        Box(
                            Modifier
                                .size(7.dp)
                                .clip(CircleShape)
                                .background(if (unlocked) tok.ok else tok.ink3.copy(alpha = 0.4f))
                        )
                        Column(Modifier.weight(1f)) {
                            Text(
                                title,
                                color = if (unlocked) tok.ok else tok.ink2,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                if (unlocked) "Unlocked!" else bonus,
                                color = if (unlocked) tok.ok else tok.ink3,
                                fontSize = 10.sp,
                                fontFamily = FontFamily.Monospace,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun AddTreatDialog(tok: TokV2, onDismiss: () -> Unit, onAdd: (String, Long) -> Unit) {
    var title by remember { mutableStateOf("") }
    var costStr by remember { mutableStateOf("35") }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = tok.surface,
        title = { Text("Add Real-Life Treat", color = tok.ink, fontWeight = FontWeight.SemiBold) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("Pin something you genuinely look forward to earning.", color = tok.ink2, fontSize = 12.sp)
                OutlinedTextField(
                    value = title,
                    onValueChange = { title = it },
                    placeholder = { Text("e.g. Matcha latte / Boba run") },
                    singleLine = true,
                )
                OutlinedTextField(
                    value = costStr,
                    onValueChange = { costStr = it.filter { c -> c.isDigit() }.take(4) },
                    label = { Text("Pearl Cost") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                    singleLine = true,
                )
            }
        },
        confirmButton = {
            TextButton(onClick = {
                val c = costStr.toLongOrNull() ?: 35L
                if (title.isNotBlank() && c > 0L) onAdd(title.trim(), c)
            }) {
                Text("Add Treat", color = tok.accent, fontWeight = FontWeight.Bold)
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text("Cancel", color = tok.ink3) }
        },
    )
}
