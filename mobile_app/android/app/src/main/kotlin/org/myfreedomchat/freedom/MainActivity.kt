package org.myfreedomchat.freedom

import android.app.PictureInPictureParams
import android.app.NotificationManager
import android.app.DownloadManager
import android.content.Context
import android.content.ContentUris
import android.database.Cursor
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Color
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.media.ThumbnailUtils
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.net.Uri
import android.util.Rational
import android.util.Size
import android.view.View
import android.view.Gravity
import android.view.KeyEvent
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.TextView
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.ryanheise.audioservice.AudioServiceActivity
import android.content.Intent
import android.graphics.BitmapFactory
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.app.Person
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsControllerCompat
import java.io.File
import java.io.FileOutputStream
import android.os.Handler
import android.os.Looper

class MainActivity : AudioServiceActivity() {
    companion object {
        const val ACTION_OPEN_ACTIVE_CALL = "org.myfreedomchat.freedom.OPEN_ACTIVE_CALL"
    }

    private val channelName = "freedom/pip"

    private var pipChannel: MethodChannel? = null

    private var callActive = false
    private var videoCallActive = false
    private var callSoundLoopPlayer: MediaPlayer? = null
    private var callSoundEffectPlayer: MediaPlayer? = null
    private var callSoundLoopGeneration = 0
    private var callSoundEffectGeneration = 0
    private var incomingCallVibrator: Vibrator? = null
    private var callHandoffOverlay: FrameLayout? = null
    private val callHandoffHandler = Handler(Looper.getMainLooper())
    private val dismissCallHandoffRunnable = Runnable { dismissCallHandoffOverlay() }
    private var voiceMessageProximityActive = false
    private var voiceMessageNearEar = false
    private var voiceMessageSensorManager: SensorManager? = null
    private var voiceMessageProximitySensor: Sensor? = null
    private val voiceMessageProximityListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            val sensor = voiceMessageProximitySensor ?: return
            val near = event.values.firstOrNull()?.let { it < sensor.maximumRange } ?: false
            if (near == voiceMessageNearEar) return
            voiceMessageNearEar = near
            setVoiceMessageAudioRoute(near)
            pipChannel?.invokeMethod("voiceMessageProximity", near)
        }

        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        WindowCompat.enableEdgeToEdge(window)
        super.onCreate(savedInstanceState)
        updateSystemBars()
        updateLockScreenVisibility(
            isCallAcceptIntent(intent) || shouldShowOverLockForCallHandoff()
        )
        if (isCallAcceptIntent(intent)) {
            showCallHandoffOverlay(intent)
        }
        handleOpenActiveCallIntent(intent)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (
            voiceMessageProximityActive &&
            !callActive &&
            (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP ||
                event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
        ) {
            if (event.action == KeyEvent.ACTION_DOWN) {
                val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                // The app uses one background media player for both routes.
                // Keep the hardware keys on the stream that is audible.
                val stream = AudioManager.STREAM_MUSIC
                val direction = if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP) {
                    AudioManager.ADJUST_RAISE
                } else {
                    AudioManager.ADJUST_LOWER
                }

                audioManager.adjustStreamVolume(
                    stream,
                    direction,
                    AudioManager.FLAG_SHOW_UI
                )
            }

            // Consume both DOWN and UP so Android does not additionally change
            // the ring/default stream after handling the selected playback stream.
            return true
        }

        return super.dispatchKeyEvent(event)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) {
            updateSystemBars()
        }
    }

    override fun onResume() {
        super.onResume()
        updateLockScreenVisibility(
            isCallAcceptIntent(intent) || shouldShowOverLockForCallHandoff()
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (isCallAcceptIntent(intent) || shouldShowOverLockForCallHandoff()) {
            updateLockScreenVisibility(true)
        }
        if (isCallAcceptIntent(intent)) {
            showCallHandoffOverlay(intent)
        }
        handleOpenActiveCallIntent(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        pipChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelName
        )

        pipChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "startCallForegroundService" -> {
                    try {
                        val intent = Intent(this, CallForegroundService::class.java).apply {
                            putExtra("callerId", call.argument<String>("callerId"))
                            putExtra("callerName", call.argument<String>("callerName"))
                            putExtra("callerAvatar", call.argument<String>("callerAvatar"))
                            putExtra("isVideo", call.argument<Boolean>("isVideo") ?: false)
                        }
                        ContextCompat.startForegroundService(this, intent)
                        result.success(true)
                    } catch (error: Exception) {
                        result.error(
                            "call_foreground_service_start_failed",
                            error.message,
                            error.javaClass.simpleName
                        )
                    }
                }

                "stopCallForegroundService" -> {
                    val intent = Intent(this, CallForegroundService::class.java)
                    stopService(intent)
                    result.success(true)
                }

                "isCallForegroundServiceRunning" -> {
                    result.success(CallForegroundService.isRunning)
                }

                "moveTaskToBack" -> {
                    result.success(moveTaskToBack(true))
                }

                "startIncomingCallVibration" -> {
                    startIncomingCallVibration()
                    result.success(true)
                }

                "stopIncomingCallVibration" -> {
                    stopIncomingCallVibration()
                    result.success(true)
                }

                "isIgnoringBatteryOptimizations" -> {
                    val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
                    result.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                            powerManager.isIgnoringBatteryOptimizations(packageName)
                    )
                }

                "requestIgnoreBatteryOptimizations" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                        result.success(true)
                    } else {
                        try {
                            startActivity(
                                Intent(
                                    Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                    Uri.parse("package:$packageName")
                                )
                            )
                            result.success(true)
                        } catch (_: Exception) {
                            startActivity(
                                Intent(
                                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                    Uri.parse("package:$packageName")
                                )
                            )
                            result.success(false)
                        }
                    }
                }

                "setCallActive" -> {
                    callActive = call.argument<Boolean>("active") ?: false
                    videoCallActive = call.argument<Boolean>("isVideo") ?: false
                    setVolumeControlStream(
                        when {
                            !callActive -> AudioManager.USE_DEFAULT_STREAM_TYPE
                            videoCallActive -> AudioManager.STREAM_MUSIC
                            else -> AudioManager.STREAM_VOICE_CALL
                        }
                    )
                    updateLockScreenVisibility(callActive)
                    result.success(true)
                }

                "setCallRinging" -> {
                    val ringing = call.argument<Boolean>("ringing") ?: false
                    setVolumeControlStream(
                        if (ringing) {
                            AudioManager.STREAM_VOICE_CALL
                        } else {
                            when {
                                !callActive -> AudioManager.USE_DEFAULT_STREAM_TYPE
                                videoCallActive -> AudioManager.STREAM_MUSIC
                                else -> AudioManager.STREAM_VOICE_CALL
                            }
                        }
                    )
                    result.success(true)
                }

                "dismissCallHandoff" -> {
                    dismissCallHandoffOverlay()
                    result.success(true)
                }

                "enterPiP" -> {
                    enterPiP()
                    result.success(true)
                }

                "queryMusic" -> {
                    val args = call.arguments as? Map<*, *>
                    result.success(queryMusic(args))
                }

                "queryMusicFolders" -> {
                    result.success(queryMusicFolders())
                }

                "prepareFileForUpload" -> {
                    val args = call.arguments as? Map<*, *>
                    val sourcePath = args?.get("path") as? String
                    val displayName = args?.get("name") as? String
                    if (sourcePath.isNullOrBlank()) {
                        result.error("missing_path", "A source file path is required", null)
                    } else {
                        try {
                            result.success(prepareFileForUpload(sourcePath, displayName))
                        } catch (error: Exception) {
                            result.error("prepare_upload_failed", error.message, null)
                        }
                    }
                }

                "startVoiceMessageProximity" -> {
                    startVoiceMessageProximity()
                    result.success(true)
                }

                "stopVoiceMessageProximity" -> {
                    stopVoiceMessageProximity()
                    result.success(true)
                }

                "queryGallery" -> {
                    val args = call.arguments as? Map<*, *>
                    result.success(queryGallery(args))
                }

                "queryGalleryAlbums" -> {
                    result.success(queryGalleryAlbums())
                }

                "galleryThumbnail" -> {
                    val args = call.arguments as? Map<*, *>
                    val id = (args?.get("id") as? Number)?.toLong()
                    val path = args?.get("path") as? String
                    val contentUri = args?.get("contentUri") as? String
                    val isVideo = args?.get("isVideo") as? Boolean ?: false
                    result.success(
                        if (id != null) galleryThumbnailPath(id, contentUri, path, isVideo) else null
                    )
                }

                "copyGalleryMediaToCache" -> {
                    val args = call.arguments as? Map<*, *>
                    Thread {
                        val copiedPath = copyGalleryMediaToCache(args)
                        runOnUiThread { result.success(copiedPath) }
                    }.start()
                }

                "queryFiles" -> {
                    val args = call.arguments as? Map<*, *>
                    result.success(queryFiles(args))
                }

                "downloadUrl" -> {
                    val args = call.arguments as? Map<*, *>
                    val url = args?.get("url") as? String
                    val name = args?.get("name") as? String
                    result.success(if (url != null) downloadUrl(url, name) else false)
                }

                "shareText" -> {
                    val args = call.arguments as? Map<*, *>
                    val text = args?.get("text") as? String
                    if (text == null) {
                        result.success(false)
                    } else {
                        shareText(text)
                        result.success(true)
                    }
                }

                "shareFile" -> {
                    val args = call.arguments as? Map<*, *>
                    val path = args?.get("path") as? String
                    val name = args?.get("name") as? String
                    val mimeType = args?.get("mimeType") as? String
                    result.success(
                        if (path.isNullOrBlank()) false
                        else shareFile(path, name, mimeType)
                    )
                }

                "createConversationShortcut" -> {
                    val args = call.arguments as? Map<*, *>
                    val conversationId = args?.get("conversationId") as? String
                    val name = args?.get("name") as? String
                    val avatarPath = args?.get("avatarPath") as? String
                    result.success(createConversationShortcut(conversationId, name, avatarPath))
                }

                "cancelMessageNotification" -> {
                    val conversationId = call.argument<String>("conversationId")
                    result.success(cancelMessageNotifications(conversationId))
                }

                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "freedom/call_sounds"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "playLoop" -> {
                    playCallSound(call.argument<String>("asset"), loop = true)
                    result.success(true)
                }

                "playEffect" -> {
                    playCallSound(call.argument<String>("asset"), loop = false)
                    result.success(true)
                }

                "stopLoop" -> {
                    stopCallSoundLoop()
                    result.success(true)
                }

                "stopAll" -> {
                    stopCallSounds()
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }

        handleOpenActiveCallIntent(intent)
    }

    private fun playCallSound(assetPath: String?, loop: Boolean) {
        if (assetPath.isNullOrBlank()) return

        val generation = if (loop) {
            callSoundLoopGeneration++
            callSoundEffectGeneration++
            releaseCallSoundLoopPlayer()
            releaseCallSoundEffectPlayer()
            callSoundLoopGeneration
        } else {
            callSoundEffectGeneration++
            releaseCallSoundEffectPlayer()
            callSoundEffectGeneration
        }

        val player = MediaPlayer()
        if (loop) {
            callSoundLoopPlayer = player
        } else {
            callSoundEffectPlayer = player
        }

        try {
            player.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION_SIGNALLING)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            val assetKey = FlutterInjector.instance()
                .flutterLoader()
                .getLookupKeyForAsset(assetPath)
            assets.openFd(assetKey).use { descriptor ->
                player.setDataSource(
                    descriptor.fileDescriptor,
                    descriptor.startOffset,
                    descriptor.length
                )
            }
            player.isLooping = loop
            player.setVolume(1.0f, 1.0f)
            player.setOnPreparedListener { preparedPlayer ->
                val currentPlayer = if (loop) callSoundLoopPlayer else callSoundEffectPlayer
                val currentGeneration = if (loop) {
                    callSoundLoopGeneration
                } else {
                    callSoundEffectGeneration
                }
                if (currentPlayer === preparedPlayer && currentGeneration == generation) {
                    try {
                        preparedPlayer.start()
                    } catch (_: IllegalStateException) {
                        releaseCallSoundPlayer(preparedPlayer)
                    }
                } else {
                    releaseCallSoundPlayer(preparedPlayer)
                }
            }
            if (!loop) {
                player.setOnCompletionListener { completedPlayer ->
                    if (callSoundEffectPlayer === completedPlayer) {
                        callSoundEffectPlayer = null
                    }
                    releaseCallSoundPlayer(completedPlayer)
                }
            }
            player.setOnErrorListener { failedPlayer, _, _ ->
                if (callSoundLoopPlayer === failedPlayer) callSoundLoopPlayer = null
                if (callSoundEffectPlayer === failedPlayer) callSoundEffectPlayer = null
                releaseCallSoundPlayer(failedPlayer)
                true
            }
            player.prepareAsync()
        } catch (_: Exception) {
            if (callSoundLoopPlayer === player) callSoundLoopPlayer = null
            if (callSoundEffectPlayer === player) callSoundEffectPlayer = null
            releaseCallSoundPlayer(player)
        }
    }

    private fun stopCallSoundLoop() {
        callSoundLoopGeneration++
        releaseCallSoundLoopPlayer()
    }

    private fun stopCallSounds() {
        callSoundLoopGeneration++
        callSoundEffectGeneration++
        releaseCallSoundLoopPlayer()
        releaseCallSoundEffectPlayer()
    }

    private fun releaseCallSoundLoopPlayer() {
        val player = callSoundLoopPlayer
        callSoundLoopPlayer = null
        releaseCallSoundPlayer(player)
    }

    private fun releaseCallSoundEffectPlayer() {
        val player = callSoundEffectPlayer
        callSoundEffectPlayer = null
        releaseCallSoundPlayer(player)
    }

    private fun releaseCallSoundPlayer(player: MediaPlayer?) {
        if (player == null) return
        try {
            player.stop()
        } catch (_: IllegalStateException) {
            // The player may still be preparing; release is sufficient.
        }
        try {
            player.release()
        } catch (_: Exception) {
            // Already released.
        }
    }

    private fun handleOpenActiveCallIntent(intent: Intent?) {
        if (intent?.action != ACTION_OPEN_ACTIVE_CALL) return

        pipChannel?.invokeMethod("openActiveCall", null)
        intent.action = null
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()

        if (callActive && videoCallActive) {
            enterPiP()
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)

        pipChannel?.invokeMethod(
            "pipChanged",
            mapOf("isInPip" to isInPictureInPictureMode)
        )
    }

    override fun onDestroy() {
        callHandoffHandler.removeCallbacks(dismissCallHandoffRunnable)
        callHandoffOverlay = null
        stopCallSounds()
        stopIncomingCallVibration()
        stopVoiceMessageProximity()
        super.onDestroy()
    }

    private fun showCallHandoffOverlay(sourceIntent: Intent?) {
        if (callHandoffOverlay != null) return

        val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        val language = prefs.getString("flutter.appLanguage", "en") ?: "en"
        val connectingText = when (language) {
            "uk" -> "Підключення..."
            "ru" -> "Подключение..."
            else -> "Connecting..."
        }
        val bundle = sourceIntent?.getBundleExtra("EXTRA_CALLKIT_CALL_DATA")
        val callerName = bundle?.getString("EXTRA_CALLKIT_NAME_CALLER").orEmpty()

        val overlay = FrameLayout(this).apply {
            setBackgroundColor(Color.rgb(17, 20, 24))
            isClickable = true
            isFocusable = true
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
            alpha = 0f
        }
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(48, 48, 48, 48)
        }
        if (callerName.isNotEmpty()) {
            content.addView(TextView(this).apply {
                text = callerName
                setTextColor(Color.WHITE)
                textSize = 25f
                gravity = Gravity.CENTER
            })
        }
        content.addView(ProgressBar(this).apply {
            isIndeterminate = true
        }, LinearLayout.LayoutParams(72, 72).apply {
            gravity = Gravity.CENTER_HORIZONTAL
            topMargin = if (callerName.isEmpty()) 0 else 32
        })
        content.addView(TextView(this).apply {
            text = connectingText
            setTextColor(Color.argb(210, 255, 255, 255))
            textSize = 16f
            gravity = Gravity.CENTER
        }, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT,
            LinearLayout.LayoutParams.WRAP_CONTENT
        ).apply { topMargin = 20 })

        overlay.addView(content, FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.WRAP_CONTENT,
            FrameLayout.LayoutParams.WRAP_CONTENT,
            Gravity.CENTER
        ))

        findViewById<ViewGroup>(android.R.id.content).addView(
            overlay,
            ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
            )
        )
        callHandoffOverlay = overlay
        overlay.animate().alpha(1f).setDuration(140L).start()
        callHandoffHandler.removeCallbacks(dismissCallHandoffRunnable)
        callHandoffHandler.postDelayed(dismissCallHandoffRunnable, 15_000L)
    }

    private fun dismissCallHandoffOverlay() {
        val overlay = callHandoffOverlay ?: return
        callHandoffOverlay = null
        callHandoffHandler.removeCallbacks(dismissCallHandoffRunnable)
        overlay.animate()
            .alpha(0f)
            .setDuration(220L)
            .withEndAction {
                (overlay.parent as? ViewGroup)?.removeView(overlay)
                updateSystemBars()
            }
            .start()
    }

    @Suppress("DEPRECATION")
    private fun startIncomingCallVibration() {
        stopIncomingCallVibration()

        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val manager = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
            manager.defaultVibrator
        } else {
            getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }

        incomingCallVibrator = vibrator
        val pattern = longArrayOf(0L, 900L, 700L, 900L, 1200L)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(
                VibrationEffect.createWaveform(
                    pattern,
                    intArrayOf(0, 255, 0, 255, 0),
                    0
                )
            )
        } else {
            vibrator.vibrate(pattern, 0)
        }
    }

    private fun stopIncomingCallVibration() {
        incomingCallVibrator?.cancel()
        incomingCallVibrator = null
    }

    @Suppress("DEPRECATION")
    private fun updateLockScreenVisibility(enabled: Boolean) {
        val callFlags = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
            WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(enabled)
            setTurnScreenOn(enabled)
        }

        if (enabled) {
            window.addFlags(callFlags)
        } else {
            window.clearFlags(callFlags)
        }
    }

    private fun shouldShowOverLockForCallHandoff(): Boolean {
        if (callActive) return true

        val prefs = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)

        return prefs.contains("flutter.acceptedCallCallerId") ||
            prefs.contains("flutter.pendingAcceptedCall")
    }

    private fun isCallAcceptIntent(intent: Intent?): Boolean {
        return intent?.action ==
            "com.hiennv.flutter_callkit_incoming.ACTION_CALL_ACCEPT"
    }

    private fun updateSystemBars() {
        val isDarkMode =
            (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }

        WindowInsetsControllerCompat(window, window.decorView).apply {
            isAppearanceLightStatusBars = !isDarkMode
            isAppearanceLightNavigationBars = !isDarkMode
        }
    }

    private fun enterPiP() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (isInPictureInPictureMode) return

            val params = PictureInPictureParams.Builder()
                .setAspectRatio(Rational(9, 16))
                .build()

            enterPictureInPictureMode(params)
        }
    }

    private fun startVoiceMessageProximity() {
        if (voiceMessageProximityActive || callActive) return
        val sensorManager = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        val sensor = sensorManager.getDefaultSensor(Sensor.TYPE_PROXIMITY) ?: return
        voiceMessageSensorManager = sensorManager
        voiceMessageProximitySensor = sensor
        voiceMessageProximityActive = true
        voiceMessageNearEar = false
        sensorManager.registerListener(
            voiceMessageProximityListener,
            sensor,
            SensorManager.SENSOR_DELAY_NORMAL
        )
        setVoiceMessageAudioRoute(false)
    }

    private fun stopVoiceMessageProximity() {
        voiceMessageSensorManager?.unregisterListener(voiceMessageProximityListener)
        voiceMessageSensorManager = null
        voiceMessageProximitySensor = null
        voiceMessageProximityActive = false
        voiceMessageNearEar = false
        if (!callActive) {
            val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                audioManager.clearCommunicationDevice()
            }
            @Suppress("DEPRECATION")
            run { audioManager.isSpeakerphoneOn = false }
            audioManager.mode = AudioManager.MODE_NORMAL
            setVolumeControlStream(AudioManager.USE_DEFAULT_STREAM_TYPE)
        }
    }

    private fun setVoiceMessageAudioRoute(near: Boolean) {
        if (!voiceMessageProximityActive || callActive) return
        val audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
        if (near) {
            audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val earpiece = audioManager.availableCommunicationDevices.firstOrNull {
                    it.type == android.media.AudioDeviceInfo.TYPE_BUILTIN_EARPIECE
                }
                if (earpiece != null) audioManager.setCommunicationDevice(earpiece)
            }
            @Suppress("DEPRECATION")
            run { audioManager.isSpeakerphoneOn = false }
            // The same media player is routed to the earpiece.
            setVolumeControlStream(AudioManager.STREAM_MUSIC)
        } else {
            // Reset communication routing and return the same player to the
            // loud speaker.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                audioManager.clearCommunicationDevice()
            }
            @Suppress("DEPRECATION")
            run { audioManager.isSpeakerphoneOn = false }
            audioManager.mode = AudioManager.MODE_NORMAL
            setVolumeControlStream(AudioManager.STREAM_MUSIC)
        }
    }

    private fun queryMusic(args: Map<*, *>?): List<Map<String, Any?>> {
        val limit = (args?.get("limit") as? Number)?.toInt() ?: 20
        val offset = (args?.get("offset") as? Number)?.toInt() ?: 0
        val search = (args?.get("search") as? String)?.trim().orEmpty()
        val folder = (args?.get("folder") as? String)?.takeIf { it.isNotBlank() }
        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        }

        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.DISPLAY_NAME
        )

        val selectionParts = mutableListOf("${MediaStore.Audio.Media.IS_MUSIC} != 0")
        val selectionArgs = mutableListOf<String>()
        if (search.isNotBlank()) {
            selectionParts.add("(${MediaStore.Audio.Media.TITLE} LIKE ? OR ${MediaStore.Audio.Media.ARTIST} LIKE ? OR ${MediaStore.Audio.Media.DISPLAY_NAME} LIKE ?)")
            repeat(3) { selectionArgs.add("%$search%") }
        }
        if (folder != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                selectionParts.add("${MediaStore.Audio.Media.RELATIVE_PATH} = ?")
                selectionArgs.add(folder)
            } else {
                selectionParts.add("${MediaStore.Audio.Media.DATA} LIKE ?")
                selectionArgs.add("$folder/%")
            }
        }
        val selection = selectionParts.joinToString(" AND ")
        val sortOrder = "${MediaStore.Audio.Media.DISPLAY_NAME} COLLATE NOCASE ASC"
        val tracks = mutableListOf<Map<String, Any?>>()
        var skipped = 0

        contentResolver.query(uri, projection, selection, selectionArgs.toTypedArray(), sortOrder)?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val durationColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            val dataColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
            val displayNameColumn = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media.DISPLAY_NAME)

            while (cursor.moveToNext()) {
                val path = cursor.getStringOrNull(dataColumn).orEmpty()
                val id = cursor.getLong(idColumn)
                val contentUri = ContentUris.withAppendedId(uri, id).toString()
                if (skipped < offset) {
                    skipped++
                    continue
                }
                if (tracks.size >= limit) break

                tracks.add(
                    mapOf(
                        "id" to cursor.getLong(idColumn),
                        "title" to cursor.getStringOrNull(titleColumn),
                        "artist" to cursor.getStringOrNull(artistColumn),
                        "duration" to cursor.getLongOrNull(durationColumn),
                        "path" to path,
                        "uri" to contentUri,
                        "name" to cursor.getStringOrNull(displayNameColumn)
                    )
                )
            }
        }

        return tracks
    }

    private fun queryMusicFolders(): List<Map<String, Any?>> {
        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        }
        val projection = mutableListOf(
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.DATE_ADDED
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            projection.add(MediaStore.Audio.Media.RELATIVE_PATH)
        }

        val folders = linkedMapOf<String, MutableMap<String, Any?>>()
        contentResolver.query(
            uri,
            projection.toTypedArray(),
            "${MediaStore.Audio.Media.IS_MUSIC} != 0",
            null,
            "${MediaStore.Audio.Media.DATE_ADDED} DESC"
        )?.use { cursor ->
            val dataColumn = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)
            val dateColumn = cursor.getColumnIndex(MediaStore.Audio.Media.DATE_ADDED)
            val relativeColumn = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                cursor.getColumnIndex(MediaStore.Audio.Media.RELATIVE_PATH)
            } else {
                -1
            }
            while (cursor.moveToNext()) {
                val path = if (dataColumn >= 0) cursor.getStringOrNull(dataColumn).orEmpty() else ""
                val relativePath = if (relativeColumn >= 0) {
                    cursor.getStringOrNull(relativeColumn)?.takeIf { it.isNotBlank() }
                } else {
                    null
                }
                val id = relativePath ?: File(path).parent.orEmpty()
                if (id.isBlank()) continue
                val normalized = id.trimEnd('/', '\\')
                val name = File(normalized).name.ifBlank { normalized }
                val date = if (dateColumn >= 0) cursor.getLongOrNull(dateColumn) ?: 0L else 0L
                val entry = folders.getOrPut(id) {
                    mutableMapOf(
                        "id" to id,
                        "name" to name,
                        "count" to 0,
                        "latest" to date
                    )
                }
                entry["count"] = ((entry["count"] as? Int) ?: 0) + 1
                if (date > ((entry["latest"] as? Long) ?: 0L)) entry["latest"] = date
            }
        }

        return folders.values
            .sortedByDescending { (it["latest"] as? Long) ?: 0L }
            .map { mapOf("id" to it["id"], "name" to it["name"], "count" to it["count"]) }
    }

    /**
     * MediaStore paths can be listed by the picker but unreadable by Dart on
     * Android 10+ scoped storage. Copy through ContentResolver into this app's
     * cache before multipart upload.
     */
    private fun prepareFileForUpload(sourcePath: String, displayName: String?): String {
        val directFile = File(sourcePath)
        val filesUri = MediaStore.Files.getContentUri("external")
        val projection = arrayOf(MediaStore.Files.FileColumns._ID)
        var contentUri: Uri? = null
        contentResolver.query(
            filesUri,
            projection,
            "${MediaStore.Files.FileColumns.DATA} = ?",
            arrayOf(sourcePath),
            null
        )?.use { cursor ->
            if (cursor.moveToFirst()) {
                val id = cursor.getLong(cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns._ID))
                contentUri = ContentUris.withAppendedId(filesUri, id)
            }
        }

        // Prefer ContentResolver for MediaStore assets even when their legacy
        // DATA path exists: scoped storage can make that path fail later in a
        // Dart multipart upload.
        val sourceUri = contentUri
        if (sourceUri == null) {
            if (directFile.isFile && directFile.canRead()) {
                return directFile.absolutePath
            }
            throw IllegalStateException("The selected file is no longer available")
        }
        val safeName = (displayName ?: directFile.name.ifBlank { "attachment" })
            .replace(Regex("[^A-Za-z0-9._-]"), "_")
            .takeLast(100)
        val destination = File(cacheDir, "upload_${System.currentTimeMillis()}_$safeName")
        contentResolver.openInputStream(sourceUri)?.use { input ->
            FileOutputStream(destination).use { output -> input.copyTo(output) }
        } ?: throw IllegalStateException("Cannot read the selected file")
        return destination.absolutePath
    }

    private fun queryGallery(args: Map<*, *>?): List<Map<String, Any?>> {
        val limit = (args?.get("limit") as? Number)?.toInt() ?: 20
        val offset = (args?.get("offset") as? Number)?.toInt() ?: 0
        val albumId = (args?.get("albumId") as? String)?.takeIf { it.isNotBlank() }
        val media = mutableListOf<Map<String, Any?>>()
        media.addAll(queryImages(albumId))
        media.addAll(queryVideos(albumId))
        return media
            .sortedByDescending { (it["dateAdded"] as? Long) ?: 0L }
            .drop(offset)
            .take(limit)
    }

    private fun queryGalleryAlbums(): List<Map<String, Any?>> {
        val albums = linkedMapOf<String, MutableMap<String, Any?>>()

        fun collectAlbums(uri: Uri, bucketIdColumn: String, bucketNameColumn: String, dateColumn: String) {
            val projection = arrayOf(bucketIdColumn, bucketNameColumn, dateColumn)
            contentResolver.query(uri, projection, null, null, "$dateColumn DESC")?.use { cursor ->
                val idIndex = cursor.getColumnIndexOrThrow(bucketIdColumn)
                val nameIndex = cursor.getColumnIndexOrThrow(bucketNameColumn)
                val dateIndex = cursor.getColumnIndexOrThrow(dateColumn)
                while (cursor.moveToNext()) {
                    val id = cursor.getLong(idIndex).toString()
                    val name = cursor.getStringOrNull(nameIndex)?.takeIf { it.isNotBlank() } ?: "Gallery"
                    val date = cursor.getLongOrNull(dateIndex) ?: 0L
                    val album = albums.getOrPut(id) {
                        mutableMapOf(
                            "id" to id,
                            "name" to name,
                            "count" to 0,
                            "latest" to date
                        )
                    }
                    album["count"] = ((album["count"] as? Int) ?: 0) + 1
                    if (date > ((album["latest"] as? Long) ?: 0L)) album["latest"] = date
                }
            }
        }

        val imageUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }
        val videoUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        }

        collectAlbums(
            imageUri,
            MediaStore.Images.Media.BUCKET_ID,
            MediaStore.Images.Media.BUCKET_DISPLAY_NAME,
            MediaStore.Images.Media.DATE_ADDED
        )
        collectAlbums(
            videoUri,
            MediaStore.Video.Media.BUCKET_ID,
            MediaStore.Video.Media.BUCKET_DISPLAY_NAME,
            MediaStore.Video.Media.DATE_ADDED
        )

        return albums.values
            .sortedByDescending { (it["latest"] as? Long) ?: 0L }
            .map { mapOf("id" to it["id"], "name" to it["name"], "count" to it["count"]) }
    }

    private fun queryImages(albumId: String? = null): List<Map<String, Any?>> {
        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }

        val projection = arrayOf(
            MediaStore.Images.Media._ID,
            MediaStore.Images.Media.DATA,
            MediaStore.Images.Media.DISPLAY_NAME,
            MediaStore.Images.Media.MIME_TYPE,
            MediaStore.Images.Media.DATE_ADDED
        )

        val images = mutableListOf<Map<String, Any?>>()
        val selection = albumId?.let { "${MediaStore.Images.Media.BUCKET_ID} = ?" }
        val selectionArgs = albumId?.let { arrayOf(it) }
        contentResolver.query(
            uri,
            projection,
            selection,
            selectionArgs,
            "${MediaStore.Images.Media.DATE_ADDED} DESC"
        )?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Images.Media._ID)
            val dataColumn = cursor.getColumnIndexOrThrow(MediaStore.Images.Media.DATA)
            val nameColumn = cursor.getColumnIndexOrThrow(MediaStore.Images.Media.DISPLAY_NAME)
            val mimeColumn = cursor.getColumnIndexOrThrow(MediaStore.Images.Media.MIME_TYPE)
            val dateColumn = cursor.getColumnIndexOrThrow(MediaStore.Images.Media.DATE_ADDED)

            while (cursor.moveToNext()) {
                val id = cursor.getLong(idColumn)
                val path = cursor.getStringOrNull(dataColumn).orEmpty()
                val contentUri = ContentUris.withAppendedId(uri, id).toString()

                images.add(
                    mapOf(
                        "id" to id,
                        "path" to path,
                        "contentUri" to contentUri,
                        "thumbnailPath" to null,
                        "name" to cursor.getStringOrNull(nameColumn),
                        "mime" to cursor.getStringOrNull(mimeColumn),
                        "dateAdded" to cursor.getLongOrNull(dateColumn),
                        "isVideo" to false,
                        "duration" to 0L
                    )
                )
            }
        }

        return images
    }

    private fun queryVideos(albumId: String? = null): List<Map<String, Any?>> {
        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        } else {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        }

        val projection = arrayOf(
            MediaStore.Video.Media._ID,
            MediaStore.Video.Media.DATA,
            MediaStore.Video.Media.DISPLAY_NAME,
            MediaStore.Video.Media.MIME_TYPE,
            MediaStore.Video.Media.DATE_ADDED,
            MediaStore.Video.Media.DURATION
        )

        val videos = mutableListOf<Map<String, Any?>>()
        val selection = albumId?.let { "${MediaStore.Video.Media.BUCKET_ID} = ?" }
        val selectionArgs = albumId?.let { arrayOf(it) }
        contentResolver.query(
            uri,
            projection,
            selection,
            selectionArgs,
            "${MediaStore.Video.Media.DATE_ADDED} DESC"
        )?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Video.Media._ID)
            val dataColumn = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DATA)
            val nameColumn = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DISPLAY_NAME)
            val mimeColumn = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.MIME_TYPE)
            val dateColumn = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DATE_ADDED)
            val durationColumn = cursor.getColumnIndexOrThrow(MediaStore.Video.Media.DURATION)

            while (cursor.moveToNext()) {
                val path = cursor.getStringOrNull(dataColumn).orEmpty()
                val id = cursor.getLong(idColumn)
                val contentUri = ContentUris.withAppendedId(uri, id).toString()
                videos.add(
                    mapOf(
                        "id" to id,
                        "path" to path,
                        "contentUri" to contentUri,
                        "thumbnailPath" to null,
                        "name" to cursor.getStringOrNull(nameColumn),
                        "mime" to cursor.getStringOrNull(mimeColumn),
                        "dateAdded" to cursor.getLongOrNull(dateColumn),
                        "isVideo" to true,
                        "duration" to cursor.getLongOrNull(durationColumn)
                    )
                )
            }
        }

        return videos
    }

    private fun queryFiles(args: Map<*, *>?): List<Map<String, Any?>> {
        val limit = (args?.get("limit") as? Number)?.toInt() ?: 20
        val offset = (args?.get("offset") as? Number)?.toInt() ?: 0
        val search = (args?.get("search") as? String)?.trim().orEmpty()
        val uri = MediaStore.Files.getContentUri("external")
        val projection = arrayOf(
            MediaStore.Files.FileColumns._ID,
            MediaStore.Files.FileColumns.DATA,
            MediaStore.Files.FileColumns.DISPLAY_NAME,
            MediaStore.Files.FileColumns.MIME_TYPE,
            MediaStore.Files.FileColumns.SIZE,
            MediaStore.Files.FileColumns.DATE_ADDED,
            MediaStore.Files.FileColumns.DATE_MODIFIED,
            MediaStore.Files.FileColumns.MEDIA_TYPE
        )

        val selectionParts = mutableListOf("${MediaStore.Files.FileColumns.SIZE} > 0")
        val selectionArgs = mutableListOf<String>()
        if (search.isNotBlank()) {
            selectionParts.add("(${MediaStore.Files.FileColumns.DISPLAY_NAME} LIKE ? OR ${MediaStore.Files.FileColumns.MIME_TYPE} LIKE ?)")
            selectionArgs.add("%$search%")
            selectionArgs.add("%$search%")
        }
        val selection = selectionParts.joinToString(" AND ")
        val files = mutableListOf<Map<String, Any?>>()
        var skipped = 0

        contentResolver.query(
            uri,
            projection,
            selection,
            selectionArgs.toTypedArray(),
            "${MediaStore.Files.FileColumns.DATE_MODIFIED} DESC, ${MediaStore.Files.FileColumns.DATE_ADDED} DESC"
        )?.use { cursor ->
            val idColumn = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns._ID)
            val dataColumn = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns.DATA)
            val nameColumn = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns.DISPLAY_NAME)
            val mimeColumn = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns.MIME_TYPE)
            val sizeColumn = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns.SIZE)
            val dateColumn = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns.DATE_ADDED)
            val modifiedColumn = cursor.getColumnIndexOrThrow(MediaStore.Files.FileColumns.DATE_MODIFIED)

            while (cursor.moveToNext()) {
                val path = cursor.getStringOrNull(dataColumn)
                val name = cursor.getStringOrNull(nameColumn)
                val mime = cursor.getStringOrNull(mimeColumn)
                if (path.isNullOrBlank() || name.isNullOrBlank()) continue
                if (!isUserVisibleFile(path, name, mime)) continue
                if (skipped < offset) {
                    skipped++
                    continue
                }
                if (files.size >= limit) break

                files.add(
                    mapOf(
                        "id" to cursor.getLong(idColumn),
                        "path" to path,
                        "name" to name,
                        "mime" to mime,
                        "size" to cursor.getLongOrNull(sizeColumn),
                        "dateAdded" to cursor.getLongOrNull(dateColumn),
                        "dateModified" to cursor.getLongOrNull(modifiedColumn)
                    )
                )
            }
        }

        return files
    }

    private fun isUserVisibleFile(path: String, name: String, mime: String?): Boolean {
        val lowerName = name.lowercase()
        val lowerPath = path.lowercase()
        if (lowerName.startsWith(".")) return false
        if (lowerPath.contains("/android/data/") || lowerPath.contains("/android/obb/")) return false

        val hiddenExtensions = setOf(
            "m3u",
            "m3u8",
            "smi",
            "nomedia",
            "db",
            "log",
            "tmp",
            "temp",
            "exo",
            "idx",
            "cue"
        )
        val extension = lowerName.substringAfterLast('.', missingDelimiterValue = "")
        if (extension in hiddenExtensions) return false

        if (mime == "application/octet-stream" && extension.isBlank()) return false
        return true
    }

    @Suppress("DEPRECATION")
    private fun galleryThumbnailPath(
        id: Long,
        contentUri: String?,
        path: String?,
        isVideo: Boolean
    ): String? {
        val thumbnailFile = File(cacheDir, "gallery_thumb_${if (isVideo) "v" else "i"}_$id.jpg")
        if (thumbnailFile.exists()) return thumbnailFile.absolutePath

        val bitmap: Bitmap = try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && !contentUri.isNullOrBlank()) {
                contentResolver.loadThumbnail(Uri.parse(contentUri), Size(360, 360), null)
            } else if (isVideo && !path.isNullOrBlank()) {
                ThumbnailUtils.createVideoThumbnail(
                    path,
                    MediaStore.Video.Thumbnails.MINI_KIND
                ) ?: return null
            } else if (!path.isNullOrBlank()) {
                BitmapFactory.decodeFile(path) ?: return null
            } else {
                return null
            }
        } catch (_: Exception) {
            return null
        }

        return try {
            FileOutputStream(thumbnailFile).use { stream ->
                bitmap.compress(Bitmap.CompressFormat.JPEG, 82, stream)
            }
            thumbnailFile.absolutePath
        } catch (_: Exception) {
            null
        } finally {
            bitmap.recycle()
        }
    }

    private fun copyGalleryMediaToCache(args: Map<*, *>?): String? {
        val contentUri = (args?.get("contentUri") as? String)?.takeIf { it.isNotBlank() }
            ?: return null
        val id = (args["id"] as? Number)?.toLong() ?: System.currentTimeMillis()
        val requestedName = (args["name"] as? String).orEmpty()
        val isVideo = args["isVideo"] as? Boolean ?: false
        val fallbackExtension = if (isVideo) "mp4" else "jpg"
        val extension = requestedName.substringAfterLast('.', fallbackExtension)
            .lowercase()
            .replace(Regex("[^a-z0-9]"), "")
            .ifBlank { fallbackExtension }
        val directory = File(cacheDir, "selected_media").apply { mkdirs() }
        val destination = File(directory, "gallery_${id}_${System.currentTimeMillis()}.$extension")

        return try {
            contentResolver.openInputStream(Uri.parse(contentUri))?.use { input ->
                FileOutputStream(destination).use { output -> input.copyTo(output) }
            } ?: return null
            destination.absolutePath
        } catch (_: Exception) {
            destination.delete()
            null
        }
    }

    private fun downloadUrl(url: String, name: String?): Boolean {
        return try {
            val request = DownloadManager.Request(Uri.parse(url))
                .setTitle(name ?: "Freedom file")
                .setNotificationVisibility(
                    DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED
                )
                .setDestinationInExternalPublicDir(
                    android.os.Environment.DIRECTORY_DOWNLOADS,
                    name ?: Uri.parse(url).lastPathSegment ?: "freedom-file"
                )
                .setAllowedOverMetered(true)
                .setAllowedOverRoaming(true)

            val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            manager.enqueue(request)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun shareText(text: String) {
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(Intent.createChooser(intent, null))
    }

    private fun shareFile(pathOrUri: String, name: String?, requestedMimeType: String?): Boolean {
        return try {
            val parsed = Uri.parse(pathOrUri)
            val shareUri = if (parsed.scheme == "content") {
                parsed
            } else {
                val file = if (parsed.scheme == "file") File(parsed.path.orEmpty()) else File(pathOrUri)
                if (!file.isFile || !file.canRead()) return false
                FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
            }
            val resolvedMime = requestedMimeType
                ?.takeIf { it.isNotBlank() }
                ?: contentResolver.getType(shareUri)
                ?: "application/octet-stream"
            val intent = Intent(Intent.ACTION_SEND).apply {
                type = resolvedMime
                putExtra(Intent.EXTRA_STREAM, shareUri)
                if (!name.isNullOrBlank()) putExtra(Intent.EXTRA_TITLE, name)
                clipData = android.content.ClipData.newRawUri(name ?: "Freedom", shareUri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(intent, null))
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun createConversationShortcut(
        conversationId: String?,
        name: String?,
        avatarPath: String?
    ): Boolean {
        if (conversationId.isNullOrBlank() || name.isNullOrBlank()) return false

        return try {
            val shortcutId = "conversation_$conversationId"
            val avatarBitmap = avatarPath
                ?.takeIf { it.isNotBlank() }
                ?.let { BitmapFactory.decodeFile(it) }
            val icon = avatarBitmap
                ?.let { IconCompat.createWithAdaptiveBitmap(it) }
                ?: IconCompat.createWithResource(this, R.mipmap.ic_launcher)

            val person = Person.Builder()
                .setName(name)
                .setKey(conversationId)
                .setIcon(icon)
                .setImportant(true)
                .build()

            val intent = Intent(this, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                putExtra("conversationId", conversationId)
                addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }

            val shortcut = ShortcutInfoCompat.Builder(this, shortcutId)
                .setShortLabel(name)
                .setLongLabel(name)
                .setIcon(icon)
                .setIntent(intent)
                .setCategories(setOf("android.shortcut.conversation"))
                .setLongLived(true)
                .setPerson(person)
                .build()

            ShortcutManagerCompat.pushDynamicShortcut(this, shortcut)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun cancelMessageNotifications(conversationId: String?): Boolean {
        if (conversationId.isNullOrBlank()) return false

        return try {
            val tag = "conversation_$conversationId"
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                notificationManager.activeNotifications
                    .filter { it.tag == tag }
                    .forEach { notificationManager.cancel(it.tag, it.id) }
            } else {
                // FCM uses the supplied tag with its default notification id
                // on older Android releases.
                notificationManager.cancel(tag, 0)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun Cursor.getStringOrNull(column: Int): String? {
        return if (isNull(column)) null else getString(column)
    }

    private fun Cursor.getLongOrNull(column: Int): Long? {
        return if (isNull(column)) null else getLong(column)
    }
}
