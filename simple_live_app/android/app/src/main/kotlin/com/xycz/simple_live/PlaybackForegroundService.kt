package com.xycz.simple_live

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

/**
 * 后台播放前台服务。
 *
 * 只负责：保活、通知栏展示、通知栏/小窗按钮转发。
 * 实际的音视频解码仍在 Flutter（media_kit）侧，本服务不持有播放器实例。
 * 控制按钮通过广播 [PlaybackActionReceiver] 转到 MainActivity 的 MethodChannel。
 *
 * 刻意不依赖 media3 / support-v4 MediaSession，仅用系统通知 API，
 * 避免引入额外 Maven 依赖导致构建失败。
 */
class PlaybackForegroundService : Service() {

    companion object {
        const val CHANNEL_ID = "simple_live_playback"
        const val NOTIFICATION_ID = 20261210

        const val ACTION_START = "com.xycz.simple_live.PLAYBACK_START"
        const val ACTION_STOP = "com.xycz.simple_live.PLAYBACK_STOP"
        const val ACTION_UPDATE = "com.xycz.simple_live.PLAYBACK_UPDATE"

        const val ACTION_PLAY = PlaybackActionReceiver.ACTION_CMD_PLAY
        const val ACTION_PAUSE = PlaybackActionReceiver.ACTION_CMD_PAUSE
        const val ACTION_CLOSE = PlaybackActionReceiver.ACTION_CMD_STOP

        const val EXTRA_TITLE = "title"
        const val EXTRA_SUBTITLE = "subtitle"
        const val EXTRA_PLAYING = "playing"

        fun startOrUpdate(context: Context, title: String, subtitle: String, playing: Boolean) {
            val intent = Intent(context, PlaybackForegroundService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_SUBTITLE, subtitle)
                putExtra(EXTRA_PLAYING, playing)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun update(context: Context, title: String, subtitle: String, playing: Boolean) {
            val intent = Intent(context, PlaybackForegroundService::class.java).apply {
                action = ACTION_UPDATE
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_SUBTITLE, subtitle)
                putExtra(EXTRA_PLAYING, playing)
            }
            try {
                context.startService(intent)
            } catch (_: Exception) {
            }
        }

        fun stop(context: Context) {
            val intent = Intent(context, PlaybackForegroundService::class.java).apply {
                action = ACTION_STOP
            }
            try {
                context.startService(intent)
            } catch (_: Exception) {
            }
        }
    }

    private var currentTitle = "Simple Live"
    private var currentSubtitle = ""
    private var currentPlaying = true

    override fun onCreate() {
        super.onCreate()
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_UPDATE -> {
                currentTitle = intent.getStringExtra(EXTRA_TITLE) ?: currentTitle
                currentSubtitle = intent.getStringExtra(EXTRA_SUBTITLE) ?: currentSubtitle
                currentPlaying = intent.getBooleanExtra(EXTRA_PLAYING, currentPlaying)
                showNotification()
            }
            ACTION_START -> {
                currentTitle = intent.getStringExtra(EXTRA_TITLE) ?: currentTitle
                currentSubtitle = intent.getStringExtra(EXTRA_SUBTITLE) ?: currentSubtitle
                currentPlaying = intent.getBooleanExtra(EXTRA_PLAYING, currentPlaying)
                startForegroundCompat()
            }
        }
        return START_STICKY
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "后台播放",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "直播后台播放控制"
                setSound(null, null)
                enableVibration(false)
            }
            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
    }

    private fun startForegroundCompat() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }

    private fun showNotification() {
        getSystemService(NotificationManager::class.java)
            .notify(NOTIFICATION_ID, buildNotification())
    }

    private fun buildNotification(): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this, 0, launchIntent ?: Intent(),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        fun actionPendingIntent(action: String, requestCode: Int): PendingIntent {
            val intent = Intent(this, PlaybackActionReceiver::class.java).apply {
                this.action = action
            }
            return PendingIntent.getBroadcast(
                this, requestCode, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(currentTitle)
            .setContentText(currentSubtitle)
            .setContentIntent(contentPendingIntent)
            .setOngoing(currentPlaying)
            .setOnlyAlertOnce(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .addAction(
                if (currentPlaying) android.R.drawable.ic_media_pause
                else android.R.drawable.ic_media_play,
                if (currentPlaying) "暂停" else "播放",
                actionPendingIntent(
                    if (currentPlaying) ACTION_PAUSE else ACTION_PLAY, 1
                )
            )
            .addAction(
                android.R.drawable.ic_menu_close_clear_cancel,
                "停止",
                actionPendingIntent(ACTION_CLOSE, 2)
            )
            .build()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
