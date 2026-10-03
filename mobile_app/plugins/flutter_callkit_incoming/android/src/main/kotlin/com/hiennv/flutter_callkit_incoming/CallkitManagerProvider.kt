package com.hiennv.flutter_callkit_incoming

import android.content.Context

/** Keeps one ringtone/vibrator instance across FCM, notification and Flutter. */
object CallkitManagerProvider {
    @Volatile
    private var soundPlayer: CallkitSoundPlayerManager? = null

    @Volatile
    private var notificationManager: CallkitNotificationManager? = null

    @Synchronized
    fun sound(context: Context): CallkitSoundPlayerManager {
        return soundPlayer ?: CallkitSoundPlayerManager(context.applicationContext).also {
            soundPlayer = it
        }
    }

    @Synchronized
    fun notifications(context: Context): CallkitNotificationManager {
        return notificationManager
            ?: CallkitNotificationManager(context.applicationContext, sound(context)).also {
                notificationManager = it
            }
    }
}
