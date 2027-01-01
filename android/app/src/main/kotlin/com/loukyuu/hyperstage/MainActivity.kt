package com.loukyuu.hyperstage

import android.app.PictureInPictureParams
import android.content.res.Configuration
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.provider.Settings
import kotlin.math.roundToInt
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

@androidx.media3.common.util.UnstableApi
class MainActivity : FlutterActivity() {
    private var hdr: NativeHdr? = null

    override fun onStop() {
        hdr?.pause()
        super.onStop()
    }

    override fun onDestroy() {
        hdr?.close()
        super.onDestroy()
    }

    private var pip: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val audio = getSystemService(AudioManager::class.java)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hyperstage/levels").setMethodCallHandler { call, result ->
            try {
                val value = (call.arguments as? Number)?.toDouble()?.coerceIn(0.0, 1.0)
                when (call.method) {
                    "cast" -> {
                        startActivity(Intent(Settings.ACTION_CAST_SETTINGS))
                        result.success(null)
                    }
                    "settings" -> {
                        startActivity(Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:$packageName")))
                        result.success(null)
                    }
                    "brightness" -> {
                        if (value != null && !Settings.System.canWrite(this)) {
                            result.error("permission", "WRITE_SETTINGS", null)
                        } else {
                            val key = Settings.System.SCREEN_BRIGHTNESS
                            if (value != null) {
                                check(Settings.System.putInt(contentResolver, key, (value * 255).roundToInt().coerceAtLeast(1)))
                            }
                            result.success((Settings.System.getInt(contentResolver, key) / 255.0).coerceIn(0.0, 1.0))
                        }
                    }
                    "volume" -> {
                        val stream = AudioManager.STREAM_MUSIC
                        val min = if (Build.VERSION.SDK_INT >= 28) audio.getStreamMinVolume(stream) else 0
                        val steps = audio.getStreamMaxVolume(stream) - min
                        check(!audio.isVolumeFixed && steps > 0)
                        if (value != null) {
                            val target = min + (value * steps).roundToInt()
                            if (target != audio.getStreamVolume(stream)) audio.setStreamVolume(stream, target, 0)
                        }
                        result.success((audio.getStreamVolume(stream) - min).toDouble() / steps)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("unavailable", "System control unavailable", null)
            }
        }
        hdr = NativeHdr(this, flutterEngine.dartExecutor.binaryMessenger)
        pip = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hyperstage/pip").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method != "enter") {
                    result.notImplemented()
                } else if (Build.VERSION.SDK_INT >= 26) {
                    result.success(runCatching {
                        val aspect = if (call.arguments == true) Rational(9, 16) else Rational(16, 9)
                        enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(aspect).build())
                    }.getOrDefault(false))
                } else {
                    result.success(false)
                }
            }
        }
    }

    override fun onPictureInPictureModeChanged(active: Boolean, config: Configuration) {
        super.onPictureInPictureModeChanged(active, config)
        pip?.invokeMethod("changed", active)
    }
}
