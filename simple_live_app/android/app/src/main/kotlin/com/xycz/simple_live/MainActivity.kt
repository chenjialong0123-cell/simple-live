package com.xycz.simple_live

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.util.Log
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.xycz.simple_live/playback"
        private const val PIP_CHANNEL = "com.xycz.simple_live/pip"
    }

    private var playbackChannel: MethodChannel? = null
    private var pipChannel: MethodChannel? = null
    private var audioManager: AudioManager? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    private var hasAudioFocus = false

    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        val cmd = when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> "focusLost"
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> "focusDuck"
            AudioManager.AUDIOFOCUS_GAIN -> "focusGain"
            else -> null
        }
        if (cmd != null) {
            runOnUiThread { playbackChannel?.invokeMethod("onAudioFocus", cmd) }
        }
    }

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager

        // 通知栏 / PiP 按钮回调
        PlaybackActionReceiver.onAction = { command ->
            runOnUiThread { playbackChannel?.invokeMethod("onAction", command) }
        }

        playbackChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        playbackChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "startForegroundService" -> {
                    val title = call.argument<String>("title") ?: "Simple Live"
                    val subtitle = call.argument<String>("subtitle") ?: ""
                    val playing = call.argument<Boolean>("playing") ?: true
                    PlaybackForegroundService.startOrUpdate(this, title, subtitle, playing)
                    result.success(true)
                }
                "updateForegroundService" -> {
                    val title = call.argument<String>("title") ?: "Simple Live"
                    val subtitle = call.argument<String>("subtitle") ?: ""
                    val playing = call.argument<Boolean>("playing") ?: true
                    PlaybackForegroundService.update(this, title, subtitle, playing)
                    result.success(true)
                }
                "stopForegroundService" -> {
                    PlaybackForegroundService.stop(this)
                    result.success(true)
                }
                "requestAudioFocus" -> {
                    result.success(requestAudioFocus())
                }
                "abandonAudioFocus" -> {
                    abandonAudioFocus()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PIP_CHANNEL)
        pipChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "setPipParams" -> {
                    // 自动画中画完全由 floating 插件的 OnLeavePiP 负责；
                    // 原生层不再调用 setPictureInPictureParams（会覆盖插件参数）。
                    Log.d("SimpleLivePiP", "setPipParams ignored (handled by floating plugin)")
                    result.success(true)
                }
                "isPipAvailable" -> {
                    result.success(
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
                    )
                }
                "enterPipNow" -> {
                    // 由 Dart 在 AppLifecycleState.inactive 时调用：
                    // 此刻原生 Activity 仍是 resumed，符合 enterPictureInPictureMode 的要求。
                    // 不设置任何 PictureInPictureParams，避免覆盖插件 OnLeavePiP 的参数。
                    val ok = try {
                        // 无参版本沿用插件已设置的 PictureInPictureParams（含比例），
                        // 不会覆盖 autoEnterEnabled / aspectRatio
                        @Suppress("DEPRECATION")
                        enterPictureInPictureMode()
                        true
                    } catch (e: Exception) {
                        Log.d("SimpleLivePiP", "enterPipNow failed: ${e.message}")
                        false
                    }
                    result.success(ok)
                }
                else -> result.notImplemented()
            }
        }

        // 处理「进程被回收后被通知栏按钮拉起」带回的命令：
        // 等 Dart 侧 channel 准备好后再投递（configureFlutterEngine 已由框架执行 Dart 入口）
        intent?.getStringExtra("playback_command")?.let { command ->
            android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                playbackChannel?.invokeMethod("onAction", command)
            }, 1200)
        }
    }

    private fun requestAudioFocus(): Boolean {
        val am = audioManager ?: return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                        .build()
                )
                .setOnAudioFocusChangeListener(focusChangeListener)
                .setAcceptsDelayedFocusGain(true)
                .build()
            audioFocusRequest = request
            val r = am.requestAudioFocus(request)
            hasAudioFocus = r == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            @Suppress("DEPRECATION")
            val r = am.requestAudioFocus(
                focusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            )
            hasAudioFocus = r == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
        return hasAudioFocus
    }

    private fun abandonAudioFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let { am.abandonAudioFocusRequest(it) }
            audioFocusRequest = null
        } else {
            @Suppress("DEPRECATION")
            am.abandonAudioFocus(focusChangeListener)
        }
        hasAudioFocus = false
    }

    private fun pendingIntentFor(action: String, requestCode: Int): android.app.PendingIntent {
        val intent = Intent(this, PlaybackActionReceiver::class.java).apply {
            this.action = action
        }
        return android.app.PendingIntent.getBroadcast(
            this, requestCode, intent,
            android.app.PendingIntent.FLAG_UPDATE_CURRENT or
                android.app.PendingIntent.FLAG_IMMUTABLE
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra("playback_command")?.let { command ->
            playbackChannel?.invokeMethod("onAction", command)
        }
    }

    override fun onDestroy() {
        PlaybackActionReceiver.onAction = null
        abandonAudioFocus()
        PlaybackForegroundService.stop(this)
        super.onDestroy()
    }
}
