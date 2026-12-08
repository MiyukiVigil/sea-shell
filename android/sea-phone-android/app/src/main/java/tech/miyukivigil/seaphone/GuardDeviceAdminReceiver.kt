package tech.miyukivigil.seaphone

import android.app.admin.DeviceAdminReceiver
import android.content.Context
import android.content.Intent

class GuardDeviceAdminReceiver : DeviceAdminReceiver() {
    override fun onDisableRequested(context: Context, intent: Intent): CharSequence {
        return "Sea Guard protects against impulsive uninstalls. Use the Master Key to unlock."
    }
}
