package com.xycz.simple_live

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * 接收通知栏按钮、PiP 小窗按钮的广播，转发给 MainActivity 的 MethodChannel。
 * 用广播而不是直接在 Service 里操作播放器，是为了保持「原生只做壳、Dart 控播放」的分层。
 */
class PlaybackActionReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_CMD_PLAY = "com.xycz.simple_live.ACTION_PLAY"
        const val ACTION_CMD_PAUSE = "com.xycz.simple_live.ACTION_PAUSE"
        const val ACTION_CMD_STOP = "com.xycz.simple_live.ACTION_STOP"
        const val ACTION_CMD_NEXT_LINE = "com.xycz.simple_live.ACTION_NEXT_LINE"

        /** MainActivity 注册的静态回调，避免 receiver 持有 Activity 引用 */
        var onAction: ((String) -> Unit)? = null
    }

    override fun onReceive(context: Context, intent: Intent) {
        val command = when (intent.action) {
            ACTION_CMD_PLAY -> "play"
            ACTION_CMD_PAUSE -> "pause"
            ACTION_CMD_STOP -> "stop"
            ACTION_CMD_NEXT_LINE -> "nextLine"
            else -> null
        } ?: return

        // 先尝试直接回调（App 在前台/进程存活）
        val callback = onAction
        if (callback != null) {
            callback(command)
            return
        }
        // 进程被回收后，通过拉起 Activity 携带命令（onNewIntent / onCreate 处理）
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK
            putExtra("playback_command", command)
        }
        if (launch != null) {
            context.startActivity(launch)
        }
    }
}
