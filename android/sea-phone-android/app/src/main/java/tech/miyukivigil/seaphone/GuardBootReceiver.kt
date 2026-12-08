package tech.miyukivigil.seaphone

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.VpnService
import androidx.core.content.ContextCompat

class GuardBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED || action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            try {
                ContextCompat.startForegroundService(
                    context,
                    Intent(context, RelayLinkService::class.java).setAction(RelayLinkService.ACTION_START)
                )
            } catch (_: Throwable) {
            }
            if (VpnService.prepare(context) == null) {
                try {
                    ContextCompat.startForegroundService(
                        context,
                        Intent(context, GuardVpnService::class.java).setAction(GuardVpnService.ACTION_START)
                    )
                } catch (_: Throwable) {
                }
            }
        }
    }
}
