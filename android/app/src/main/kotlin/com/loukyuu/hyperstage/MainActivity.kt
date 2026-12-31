package com.loukyuu.hyperstage

import android.app.PictureInPictureParams
import android.content.res.Configuration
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
