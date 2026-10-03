package org.myfreedomchat.freedom

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.app.ServiceCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import java.net.HttpURLConnection
import java.net.URL

class CallForegroundService : Service() {
    companion object {
        private const val TAG = "CallForegroundService"
        private const val NOTIFICATION_ID = 101

        @Volatile
        var isRunning: Boolean = false
            private set
    }

    private var callerId: String? = null
    private var callerName: String? = null
    private var callerAvatar: String? = null
    private var isVideo: Boolean = false
    private var avatarBitmap: Bitmap? = null
    private var callWakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        callerId = intent?.getStringExtra("callerId")?.takeIf { it.isNotBlank() }
            ?: callerId
        callerName = intent?.getStringExtra("callerName")?.takeIf { it.isNotBlank() }
            ?: callerName
        callerAvatar = intent?.getStringExtra("callerAvatar")?.takeIf { it.isNotBlank() }
            ?: callerAvatar
        isVideo = intent?.getBooleanExtra("isVideo", isVideo) ?: isVideo
        val copy = localizedCopy()
        createChannel(copy.channel)
        val notification = buildNotification(copy)

        try {
            var foregroundServiceType = 0
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                foregroundServiceType = foregroundServiceType or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            }
            if (isVideo && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                foregroundServiceType = foregroundServiceType or
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
            }
            ServiceCompat.startForeground(
                this,
                NOTIFICATION_ID,
                notification,
                foregroundServiceType
            )
            isRunning = true
            ensureCallWakeLock()
        } catch (e: SecurityException) {
            isRunning = false
            Log.e(TAG, "Unable to start foreground service", e)
            stopSelf(startId)
            return START_NOT_STICKY
        } catch (e: RuntimeException) {
            isRunning = false
            Log.e(TAG, "Unable to start foreground service", e)
            stopSelf(startId)
            return START_NOT_STICKY
        }

        loadAvatarAndRefresh(copy)

        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        Log.i(TAG, "App task removed while call foreground service is active")
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        isRunning = false
        releaseCallWakeLock()
        avatarBitmap?.recycle()
        avatarBitmap = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    private fun ensureCallWakeLock() {
        if (callWakeLock?.isHeld == true) return
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        callWakeLock = powerManager.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "$packageName:active_call"
        ).apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseCallWakeLock() {
        val wakeLock = callWakeLock
        callWakeLock = null
        if (wakeLock?.isHeld == true) {
            wakeLock.release()
        }
    }

    private fun buildNotification(copy: NotificationCopy): android.app.Notification {
        val builder = NotificationCompat.Builder(this, "freedom_call_channel")
            .setContentTitle(callerName ?: copy.title)
            .setContentText(copy.body)
            .setSmallIcon(R.drawable.ic_stat_freedom)
            .setContentIntent(openCallPendingIntent())
            .setOngoing(true)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)

        val bitmap = avatarBitmap
        val id = callerId
        if (bitmap != null && !id.isNullOrBlank()) {
            val caller = Person.Builder()
                .setName(callerName ?: copy.title)
                .setKey(id)
                .setIcon(IconCompat.createWithBitmap(bitmap))
                .setImportant(true)
                .build()
            val owner = Person.Builder()
                .setName("Freedom")
                .setKey("freedom_user")
                .build()
            val style = NotificationCompat.MessagingStyle(owner)
                .addMessage(copy.body, System.currentTimeMillis(), caller)

            builder
                .setShortcutId(callShortcutId(id))
                .setStyle(style)
        }

        return builder.build()
    }

    private fun openCallPendingIntent(): PendingIntent {
        val openCallIntent = Intent(this, MainActivity::class.java).apply {
            action = MainActivity.ACTION_OPEN_ACTIVE_CALL
            addFlags(
                Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
            )
        }
        return PendingIntent.getActivity(
            this,
            102,
            openCallIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun loadAvatarAndRefresh(copy: NotificationCopy) {
        val avatarUrl = callerAvatar ?: return
        if (avatarBitmap != null) return

        Thread {
            val bitmap = downloadCircularAvatar(avatarUrl) ?: return@Thread
            avatarBitmap = bitmap
            publishCallShortcut(bitmap)
            val manager = getSystemService(NotificationManager::class.java)
            manager.notify(NOTIFICATION_ID, buildNotification(copy))
        }.apply {
            name = "FreedomCallAvatar"
            isDaemon = true
            start()
        }
    }

    private fun publishCallShortcut(bitmap: Bitmap) {
        val id = callerId ?: return
        val name = callerName ?: return
        val icon = IconCompat.createWithBitmap(bitmap)
        val person = Person.Builder()
            .setName(name)
            .setKey(id)
            .setIcon(icon)
            .setImportant(true)
            .build()
        val intent = Intent(this, MainActivity::class.java).apply {
            action = MainActivity.ACTION_OPEN_ACTIVE_CALL
            addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val shortcut = ShortcutInfoCompat.Builder(this, callShortcutId(id))
            .setShortLabel(name)
            .setLongLabel(name)
            .setIcon(icon)
            .setIntent(intent)
            .setCategories(setOf("android.shortcut.conversation"))
            .setLongLived(true)
            .setPerson(person)
            .build()

        ShortcutManagerCompat.pushDynamicShortcut(this, shortcut)
    }

    private fun callShortcutId(id: String) = "conversation_call_$id"

    private fun downloadCircularAvatar(imageUrl: String): Bitmap? {
        var connection: HttpURLConnection? = null
        return try {
            connection = URL(imageUrl).openConnection() as HttpURLConnection
            connection.connectTimeout = 5_000
            connection.readTimeout = 5_000
            connection.instanceFollowRedirects = true
            connection.connect()
            if (connection.responseCode !in 200..299) return null

            val source = connection.inputStream.use(BitmapFactory::decodeStream) ?: return null
            val size = minOf(source.width, source.height)
            val left = (source.width - size) / 2
            val top = (source.height - size) / 2
            val cropped = Bitmap.createBitmap(source, left, top, size, size)
            val outputSize = 192
            val output = Bitmap.createBitmap(outputSize, outputSize, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(output)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            val rect = RectF(0f, 0f, outputSize.toFloat(), outputSize.toFloat())
            canvas.clipPath(Path().apply { addOval(rect, Path.Direction.CW) })
            canvas.drawBitmap(cropped, null, rect, paint)

            if (cropped !== source) cropped.recycle()
            source.recycle()
            output
        } catch (error: Exception) {
            Log.w(TAG, "Unable to load caller avatar: $imageUrl", error)
            null
        } finally {
            connection?.disconnect()
        }
    }

    private fun createChannel(channelName: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "freedom_call_channel",
                channelName,
                NotificationManager.IMPORTANCE_HIGH
            )

            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(channel)
        }
    }

    private fun localizedCopy(): NotificationCopy {
        val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        return when (prefs.getString("flutter.appLanguage", "en")) {
            "uk" -> NotificationCopy(
                "Активний дзвінок Freedom",
                if (isVideo) "Відеодзвінок триває" else "Аудіодзвінок триває",
                "Дзвінки Freedom"
            )
            "ru" -> NotificationCopy(
                "Активный звонок Freedom",
                if (isVideo) "Видеозвонок продолжается" else "Аудиозвонок продолжается",
                "Звонки Freedom"
            )
            else -> NotificationCopy(
                "Freedom call",
                if (isVideo) "Video call is active" else "Audio call is active",
                "Freedom calls"
            )
        }
    }

    private data class NotificationCopy(
        val title: String,
        val body: String,
        val channel: String
    )
}
