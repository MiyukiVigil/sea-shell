package tech.miyukivigil.seaphone

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.telephony.TelephonyManager
import org.json.JSONObject
import java.util.UUID

class SmsCallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val svc = PhoneLinkService.instance ?: return
        when (intent.action) {
            Telephony.Sms.Intents.SMS_RECEIVED_ACTION -> {
                val msgs = Telephony.Sms.Intents.getMessagesFromIntent(intent) ?: return
                val grouped = msgs.groupBy { it.originatingAddress.orEmpty() }
                for ((addr, parts) in grouped) {
                    val body = parts.joinToString("") { it.messageBody.orEmpty() }
                    svc.sendControl(
                        JSONObject()
                            .put("type", "sms_received")
                            .put("id", UUID.randomUUID().toString())
                            .put("sender", addr)
                            .put("address", addr)
                            .put("body", body)
                            .put("time_ms", System.currentTimeMillis())
                    )
                }
            }
            TelephonyManager.ACTION_PHONE_STATE_CHANGED -> {
                val stateStr = intent.getStringExtra(TelephonyManager.EXTRA_STATE) ?: return
                @Suppress("DEPRECATION")
                val number = intent.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER).orEmpty()
                val mapped = when (stateStr) {
                    TelephonyManager.EXTRA_STATE_RINGING -> "ringing"
                    TelephonyManager.EXTRA_STATE_OFFHOOK -> "talking"
                    TelephonyManager.EXTRA_STATE_IDLE -> "ended"
                    else -> return
                }
                svc.sendControl(
                    JSONObject()
                        .put("type", "call_state")
                        .put("state", mapped)
                        .put("caller", number)
                        .put("number", number)
                )
            }
        }
    }
}
