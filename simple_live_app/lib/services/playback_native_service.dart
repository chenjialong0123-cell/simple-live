import 'dart:io';

import 'package:flutter/services.dart';
import 'package:simple_live_app/app/log.dart';

/// Android 后台播放 / 小窗能力的原生桥接。
///
/// 对应原生侧 [MainActivity] 的两个 MethodChannel：
/// - com.xycz.simple_live/playback：前台服务通知栏、音频焦点
/// - com.xycz.simple_live/pip：按 Home 自动进小窗、小窗按钮、精确比例
class PlaybackNativeService {
  PlaybackNativeService._();

  static final PlaybackNativeService instance = PlaybackNativeService._();

  static const _playback = MethodChannel('com.xycz.simple_live/playback');
  static const _pip = MethodChannel('com.xycz.simple_live/pip');

  bool get _supported => Platform.isAndroid;

  /// 原生侧（通知栏 / 小窗按钮）发来的控制命令回调
  void Function(String command)? onCommand;

  /// 音频焦点变化回调：focusLost / focusDuck / focusGain
  void Function(String event)? onAudioFocus;

  bool _initialized = false;

  void init() {
    if (!_supported || _initialized) return;
    _initialized = true;
    _playback.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onAction':
          final cmd = call.arguments as String?;
          if (cmd != null) {
            Log.d("原生播放命令: $cmd");
            onCommand?.call(cmd);
          }
          break;
        case 'onAudioFocus':
          final ev = call.arguments as String?;
          if (ev != null) {
            Log.d("音频焦点变化: $ev");
            onAudioFocus?.call(ev);
          }
          break;
      }
      return null;
    });
  }

  Future<void> startForeground({
    required String title,
    required String subtitle,
    bool playing = true,
  }) async {
    if (!_supported) return;
    try {
      await _playback.invokeMethod('startForegroundService', {
        'title': title,
        'subtitle': subtitle,
        'playing': playing,
      });
    } catch (e) {
      Log.logPrint(e);
    }
  }

  Future<void> updateForeground({
    required String title,
    required String subtitle,
    bool playing = true,
  }) async {
    if (!_supported) return;
    try {
      await _playback.invokeMethod('updateForegroundService', {
        'title': title,
        'subtitle': subtitle,
        'playing': playing,
      });
    } catch (e) {
      Log.logPrint(e);
    }
  }

  Future<void> stopForeground() async {
    if (!_supported) return;
    try {
      await _playback.invokeMethod('stopForegroundService');
    } catch (e) {
      Log.logPrint(e);
    }
  }

  Future<bool> requestAudioFocus() async {
    if (!_supported) return false;
    try {
      return await _playback.invokeMethod<bool>('requestAudioFocus') ?? false;
    } catch (e) {
      Log.logPrint(e);
      return false;
    }
  }

  Future<void> abandonAudioFocus() async {
    if (!_supported) return;
    try {
      await _playback.invokeMethod('abandonAudioFocus');
    } catch (e) {
      Log.logPrint(e);
    }
  }

  Future<bool> isPipAvailable() async {
    if (!_supported) return false;
    try {
      return await _pip.invokeMethod<bool>('isPipAvailable') ?? false;
    } catch (e) {
      return false;
    }
  }

  /// 主动立即进入画中画。
  /// 仅由 Dart 在 AppLifecycleState.inactive 时调用（此时原生 Activity 仍 resumed）。
  Future<bool> enterPipNow() async {
    if (!_supported) return false;
    try {
      return await _pip.invokeMethod<bool>('enterPipNow') ?? false;
    } catch (e) {
      Log.logPrint(e);
      return false;
    }
  }
}
