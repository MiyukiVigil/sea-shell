package tech.miyukivigil.seaphone

import android.app.Notification
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Base64
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.util.concurrent.ConcurrentHashMap

class NotificationBridgeService : NotificationListenerService() {

    private data class ReplyAction(val pendingIntent: PendingIntent, val remoteInput: RemoteInput)

    companion object {
        @Volatile
        var instance: NotificationBridgeService? = null
            private set
    }

    private val replyMap = ConcurrentHashMap<String, ReplyAction>()

    override fun onListenerConnected() {
        instance = this
        // Push currently active non-ongoing notifications when connected
        try {
            activeNotifications?.forEach { forwardPosted(it, silent = true) }
        } catch (_: Exception) {}
    }

    override fun onListenerDisconnected() {
        instance = null
        replyMap.clear()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn != null) forwardPosted(sbn, silent = false)
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val key = sbn.key
        replyMap.remove(key)
        PhoneLinkService.instance?.sendControl(
            JSONObject().put("type", "notif_dismiss").put("id", key)
        )
    }

    fun replyTo(notifId: String, text: String): Pair<Boolean, String?> {
        val action = replyMap[notifId]
            ?: return Pair(false, "Notification no longer supports quick reply")
        return try {
            val intent = Intent()
            val bundle = Bundle()
            bundle.putCharSequence(action.remoteInput.resultKey, text)
            RemoteInput.addResultsToIntent(arrayOf(action.remoteInput), intent, bundle)
            action.pendingIntent.send(this, 0, intent)
            Pair(true, null)
        } catch (e: Exception) {
            Pair(false, e.message ?: "Reply failed")
        }
    }

    fun dismiss(notifId: String) {
        try {
            cancelNotification(notifId)
            replyMap.remove(notifId)
        } catch (_: Exception) {}
    }

    private fun forwardPosted(sbn: StatusBarNotification, silent: Boolean) {
        if (sbn.packageName == packageName) return
        val notif = sbn.notification ?: return
        if ((notif.flags and Notification.FLAG_ONGOING_EVENT) != 0) return
        if ((notif.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

        val extras = notif.extras ?: Bundle()
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val text = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim()
            ?: extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        if (title.isEmpty() && text.isEmpty()) return

        val appName = try {
            val ai = packageManager.getApplicationInfo(sbn.packageName, 0)
            packageManager.getApplicationLabel(ai).toString()
        } catch (_: Exception) {
            sbn.packageName
        }

        // Detect Android RemoteInput action for inline replies (WhatsApp, Telegram, Discord, SMS, etc.)
        var canReply = false
        notif.actions?.forEach { act ->
            val ri = act.remoteInputs?.firstOrNull()
            if (ri != null && act.actionIntent != null) {
                replyMap[sbn.key] = ReplyAction(act.actionIntent, ri)
                canReply = true
            }
        }

        val iconB64 = try {
            drawableToSmallPngB64(packageManager.getApplicationIcon(sbn.packageName))
        } catch (_: Exception) {
            null
        }

        val msg = JSONObject()
            .put("type", "notif_post")
            .put("id", sbn.key)
            .put("app", appName)
            .put("package", sbn.packageName)
            .put("title", title)
            .put("body", text)
            .put("time_ms", sbn.postTime)
            .put("can_reply", canReply)
            .put("silent", silent)
        if (iconB64 != null) msg.put("icon_b64", iconB64)

        PhoneLinkService.instance?.sendControl(msg)
    }

    private fun drawableToSmallPngB64(drawable: Drawable): String {
        val size = 48
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        drawable.setBounds(0, 0, size, size)
        drawable.draw(canvas)
        val baos = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 85, baos)
        bmp.recycle()
        return Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP)
    }
}
