package org.myfreedomchat.freedom

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import com.google.firebase.messaging.RemoteMessage
import com.hiennv.flutter_callkit_incoming.CallkitManagerProvider
import com.hiennv.flutter_callkit_incoming.Data
import com.hiennv.flutter_callkit_incoming.addCall
import com.hiennv.flutter_callkit_incoming.getDataActiveCalls
import com.hiennv.flutter_callkit_incoming.removeCall
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingReceiver
import org.json.JSONObject
import java.util.UUID

/**
 * Displays call FCM directly from Android. Starting a Dart background isolate
 * is not reliable enough for time-sensitive calls while the phone is in Doze.
 */
class FreedomFirebaseMessagingReceiver : BroadcastReceiver() {
    companion object {
        private const val TAG = "FreedomFCM"
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val BASE_URL = "https://myfreedomchat.org"
        private const val PREF_CALL_ID = "nativeIncomingCallId"
        private const val PREF_CALLER_ID = "nativeIncomingCallerId"
        private const val PREF_SESSION_ID = "nativeIncomingCallSessionId"
        private const val PREF_CANCELLED_SESSION_ID = "nativeCancelledCallSessionId"
        private const val PREF_CANCELLED_AT = "nativeCancelledCallAt"
        private const val CANCELLED_SESSION_TTL_MS = 2 * 60 * 1000L
    }

    override fun onReceive(context: Context, intent: Intent) {
        val remoteMessage = RemoteMessage(intent.extras ?: run {
            Log.w(TAG, "FCM broadcast ignored: no extras")
            return
        })
        val data = remoteMessage.data
        val type = data["type"]

        Log.i(
            TAG,
            "FCM_RECEIVED type=$type messageId=${remoteMessage.messageId} " +
                "priority=${remoteMessage.priority} originalPriority=${remoteMessage.originalPriority}"
        )

        when (type) {
            "incoming_call" -> showIncomingCall(context.applicationContext, data)
            "call_cancel" -> {
                clearIncomingCall(context.applicationContext, data)
                // A cancel carrying missed-call content must still reach
                // FlutterFire/system notification handling.
                if (data["missedNotification"] == "true") {
                    FlutterFirebaseMessagingReceiver().onReceive(context, intent)
                }
            }
            else -> FlutterFirebaseMessagingReceiver().onReceive(context, intent)
        }
    }

    private fun showIncomingCall(context: Context, payload: Map<String, String>) {
        val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val hasSession = !prefs.getString("flutter.token", null).isNullOrBlank()
        if (!hasSession) {
            Log.w(TAG, "CALL_IGNORED no local login session")
            return
        }

        val callerId = payload["callerId"].orEmpty()
        val sessionId = payload["callSessionId"].orEmpty()
        val createdAt = payload["callCreatedAtMs"]?.toLongOrNull()
        val timeout = payload["callTimeoutMs"]?.toLongOrNull() ?: 30_000L
        val now = System.currentTimeMillis()
        val age = createdAt?.let { now - it } ?: 0L

        if (callerId.isBlank() || sessionId.isBlank()) {
            Log.w(TAG, "CALL_IGNORED invalid payload callerId=$callerId sessionId=$sessionId")
            return
        }
        if (createdAt != null && (age < -5_000L || age >= timeout)) {
            Log.w(TAG, "CALL_IGNORED stale sessionId=$sessionId ageMs=$age timeoutMs=$timeout")
            return
        }
        val cancelledSessionId = prefs.getString(PREF_CANCELLED_SESSION_ID, null)
        val cancelledAt = prefs.getLong(PREF_CANCELLED_AT, 0L)
        if (cancelledSessionId == sessionId && now - cancelledAt < CANCELLED_SESSION_TTL_MS) {
            Log.i(TAG, "CALL_IGNORED cancelled sessionId=$sessionId")
            return
        }
        if (cancelledAt > 0L && now - cancelledAt >= CANCELLED_SESSION_TTL_MS) {
            prefs.edit()
                .remove(PREF_CANCELLED_SESSION_ID)
                .remove(PREF_CANCELLED_AT)
                .apply()
        }
        if (prefs.getString(PREF_SESSION_ID, null) == sessionId) {
            Log.i(TAG, "CALL_IGNORED duplicate sessionId=$sessionId")
            return
        }

        val activeCalls = runCatching { getDataActiveCalls(context) }.getOrDefault(arrayListOf())
        if (activeCalls.isNotEmpty()) {
            val sameSession = activeCalls.any {
                it.extra["callSessionId"]?.toString() == sessionId
            }
            Log.w(TAG, "CALL_IGNORED activeCallExists sameSession=$sameSession count=${activeCalls.size}")
            return
        }

        val withVideo = payload["withVideo"] == "true"
        val callerName = payload["callerName"].orEmpty().ifBlank { "Freedom" }
        val rawAvatar = payload["callerAvatar"].orEmpty()
        val avatar = when {
            rawAvatar.isBlank() -> ""
            rawAvatar.startsWith("http://") || rawAvatar.startsWith("https://") -> rawAvatar
            rawAvatar.startsWith("/") -> "$BASE_URL$rawAvatar"
            else -> "$BASE_URL/$rawAvatar"
        }
        val remainingDuration = (timeout - age.coerceAtLeast(0L)).coerceAtLeast(1_000L)
        val language = prefs.getString("flutter.appLanguage", "en") ?: "en"
        val copy = callCopy(language)
        val callId = UUID.randomUUID().toString()

        val extra = hashMapOf<String, Any?>(
            "callerId" to callerId,
            "withVideo" to withVideo,
            "callerName" to callerName,
            "callerAvatar" to avatar,
            "callSessionId" to sessionId
        )
        val android = hashMapOf<String, Any?>(
            "isCustomNotification" to true,
            "isShowFullLockedScreen" to true,
            "isImportant" to true,
            "isShowLogo" to false,
            "ringtonePath" to "system_ringtone_default",
            "backgroundColor" to "#000000",
            "backgroundUrl" to "",
            "actionColor" to "#4CAF50",
            "incomingCallNotificationChannelName" to copy.incomingCalls,
            "missedCallNotificationChannelName" to copy.missedCalls,
            "ongoingCallNotificationChannelName" to copy.ongoingCalls
        )
        val missed = hashMapOf<String, Any?>(
            "showNotification" to false,
            "isShowCallback" to false,
            "subtitle" to copy.missedCall,
            "callbackText" to copy.callBack
        )
        val args = hashMapOf<String, Any?>(
            "id" to callId,
            "nameCaller" to callerName,
            "appName" to "Freedom",
            "avatar" to avatar,
            "handle" to callerId,
            "type" to if (withVideo) 1 else 0,
            "duration" to remainingDuration,
            "textAccept" to copy.accept,
            "textDecline" to copy.decline,
            "extra" to extra,
            "headers" to hashMapOf<String, Any?>(),
            "missedCallNotification" to missed,
            "callingNotification" to hashMapOf<String, Any?>(
                "showNotification" to true,
                "isShowCallback" to true,
                "subtitle" to copy.activeCall,
                "callbackText" to copy.hangUp
            ),
            "android" to android
        )
        val callData = Data(args)

        try {
            val notificationManager = CallkitManagerProvider.notifications(context)
            notificationManager.createNotificationChanel(callData.toBundle())
            addCall(context, callData)

            prefs.edit()
                .putString(PREF_CALL_ID, callId)
                .putString(PREF_CALLER_ID, callerId)
                .putString(PREF_SESSION_ID, sessionId)
                .putString(
                    "flutter.lastIncomingCallExtra",
                    JSONObject(
                        mapOf(
                            "callerId" to callerId,
                            "withVideo" to withVideo,
                            "callerName" to callerName,
                            "callerAvatar" to rawAvatar,
                            "callSessionId" to sessionId
                        )
                    ).toString()
                )
                .commit()

            notificationManager.showIncomingNotification(callData.toBundle())
            Log.i(TAG, "CALLKIT_SHOWN callerId=$callerId sessionId=$sessionId ageMs=$age")
        } catch (error: Throwable) {
            runCatching { removeCall(context, callData) }
            Log.e(TAG, "CALLKIT_SHOW_FAILED callerId=$callerId sessionId=$sessionId", error)
        }
    }

    private fun clearIncomingCall(context: Context, payload: Map<String, String>) {
        val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        val cancelledSessionId = payload["callSessionId"].orEmpty()
        if (cancelledSessionId.isNotBlank()) {
            prefs.edit()
                .putString(PREF_CANCELLED_SESSION_ID, cancelledSessionId)
                .putLong(PREF_CANCELLED_AT, System.currentTimeMillis())
                .commit()
            Log.i(TAG, "CALL_CANCEL_RECORDED sessionId=$cancelledSessionId")
        }

        val storedCallerId = prefs.getString(PREF_CALLER_ID, null)
        val callerId = payload["callerId"]
        if (!callerId.isNullOrBlank() && !storedCallerId.isNullOrBlank() && callerId != storedCallerId) {
            Log.i(TAG, "CALL_CANCEL_IGNORED caller mismatch incoming=$callerId active=$storedCallerId")
            return
        }

        val callId = prefs.getString(PREF_CALL_ID, null)
        if (callId.isNullOrBlank()) {
            Log.i(TAG, "CALL_CANCEL no native call to clear callerId=$callerId")
            return
        }

        try {
            val call = getDataActiveCalls(context).firstOrNull { it.id == callId }
                ?: Data(
                    hashMapOf<String, Any?>(
                        "id" to callId,
                        "extra" to hashMapOf<String, Any?>(),
                        "headers" to hashMapOf<String, Any?>()
                    )
                )
            CallkitManagerProvider.notifications(context)
                .clearIncomingNotification(call.toBundle(), false)
            removeCall(context, call)
            Log.i(TAG, "CALLKIT_CLEARED callerId=$callerId callId=$callId")
        } catch (error: Throwable) {
            Log.e(TAG, "CALLKIT_CLEAR_FAILED callerId=$callerId callId=$callId", error)
        } finally {
            prefs.edit()
                .remove(PREF_CALL_ID)
                .remove(PREF_CALLER_ID)
                .remove(PREF_SESSION_ID)
                .remove("flutter.lastIncomingCallExtra")
                .apply()
        }
    }

    private fun callCopy(language: String): CallCopy = when (language) {
        "uk" -> CallCopy("Прийняти", "Відхилити", "Пропущений виклик", "Передзвонити", "Вхідні виклики", "Пропущені виклики", "Активний дзвінок", "Завершити", "Активні дзвінки")
        "ru" -> CallCopy("Принять", "Отклонить", "Пропущенный вызов", "Перезвонить", "Входящие вызовы", "Пропущенные вызовы", "Активный звонок", "Завершить", "Активные звонки")
        else -> CallCopy("Accept", "Decline", "Missed call", "Call back", "Incoming calls", "Missed calls", "Active call", "Hang up", "Active calls")
    }

    private data class CallCopy(
        val accept: String,
        val decline: String,
        val missedCall: String,
        val callBack: String,
        val incomingCalls: String,
        val missedCalls: String,
        val activeCall: String,
        val hangUp: String,
        val ongoingCalls: String
    )
}
