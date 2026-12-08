package com.litedl.app

import android.content.Context
import android.media.AudioManager
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/**
 * 播放器设备能力桥：屏幕常亮、窗口亮度、媒体音量。
 *
 * 亮度走 `window.screenBrightness` 窗口级覆盖，不改系统设置、无需 WRITE_SETTINGS；
 * 音量走 `AudioManager` 媒体流，无需运行时权限。
 */
class PlayerControlChannel(
    private val activity: MainActivity,
    flutterEngine: FlutterEngine
) {
    companion object {
        private const val CHANNEL = "com.litedl.app/player"
    }

    private val audioManager =
        activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    @Suppress("unused")
    private val channel =
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "setKeepScreenOn" -> {
                            setKeepScreenOn(call.argument<Boolean>("enabled") ?: false)
                            result.success(null)
                        }
                        "getBrightness" -> result.success(currentBrightness())
                        "setBrightness" -> {
                            setBrightness(call.argument<Double>("value") ?: 0.5)
                            result.success(null)
                        }
                        "clearBrightnessOverride" -> {
                            clearBrightnessOverride()
                            result.success(null)
                        }
                        "getVolume" -> result.success(currentVolumeFraction())
                        "setVolume" -> {
                            setVolume(call.argument<Double>("fraction") ?: 0.5)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("PLAYER_CONTROL_ERROR", e.message ?: "播放器控制失败", null)
                }
            }
        }

    private fun setKeepScreenOn(enabled: Boolean) {
        if (enabled) {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    private fun currentBrightness(): Double {
        val override = activity.window.attributes.screenBrightness
        if (override >= 0f) return override.toDouble().coerceIn(0.0, 1.0)
        val system = runCatching {
            Settings.System.getInt(
                activity.contentResolver,
                Settings.System.SCREEN_BRIGHTNESS
            )
        }.getOrDefault(128)
        return (system / 255.0).coerceIn(0.0, 1.0)
    }

    private fun setBrightness(value: Double) {
        val attrs = activity.window.attributes
        // 0 会让屏幕全黑，保留 1% 下限，用户仍可通过系统手势恢复。
        attrs.screenBrightness = value.toFloat().coerceIn(0.01f, 1f)
        activity.window.attributes = attrs
    }

    private fun clearBrightnessOverride() {
        val attrs = activity.window.attributes
        attrs.screenBrightness = -1f
        activity.window.attributes = attrs
    }

    private fun currentVolumeFraction(): Double {
        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        return (audioManager.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max)
            .coerceIn(0.0, 1.0)
    }

    private fun setVolume(fraction: Double) {
        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
        val index = (fraction.coerceIn(0.0, 1.0) * max).roundToInt()
        audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, index, 0)
    }
}
