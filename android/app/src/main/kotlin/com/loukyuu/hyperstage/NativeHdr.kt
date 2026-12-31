package com.loukyuu.hyperstage

import android.app.Activity
import android.app.Dialog
import android.graphics.Color
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.Display.HdrCapabilities
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.Tracks
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

@androidx.media3.common.util.UnstableApi
class NativeHdr(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "hyperstage/hdr")
    private val handler = Handler(Looper.getMainLooper())
    private var reply: MethodChannel.Result? = null
    private var dialog: Dialog? = null
    private var player: ExoPlayer? = null
    private var rendered = false
    private var start = 0L

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "close" -> { close(); result.success(null) }
                "play" -> if (reply != null) result.error("busy", null, null) else {
                    reply = result
                    start = call.argument<Number>("ms")?.toLong() ?: 0L
                    rendered = false
                    runCatching { open(call) }.onFailure { finish("无法启动原生播放器") }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun supportsP5(): Boolean = runCatching { MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos.any { codec ->
        !codec.isEncoder && codec.supportedTypes.any { type ->
            type.equals("video/dolby-vision", true) && codec.getCapabilitiesForType(type).profileLevels.any {
                it.profile == MediaCodecInfo.CodecProfileLevel.DolbyVisionProfileDvheStn
            }
        }
    } }.getOrDefault(false)

    @Suppress("DEPRECATION")
    private fun open(call: MethodCall) {
        if (Build.VERSION.SDK_INT < 24) return finish("系统不支持原生 HDR")
        val types = activity.windowManager.defaultDisplay.hdrCapabilities.supportedHdrTypes
        val dv = HdrCapabilities.HDR_TYPE_DOLBY_VISION in types
        val profile = call.argument<Int>("profile") ?: 0
        val hlg = call.argument<String>("transfer") == "hlg"
        val standard = if (hlg) HdrCapabilities.HDR_TYPE_HLG else HdrCapabilities.HDR_TYPE_HDR10
        if (profile == 5 && (!dv || !supportsP5())) return finish("当前屏幕或解码器不支持杜比视界 P5")
        if (standard !in types && !dv && !(profile == 0 && call.argument<String>("transfer").isNullOrEmpty() && types.isNotEmpty())) {
            return finish("当前屏幕不支持此 HDR 格式")
        }
        val http = DefaultHttpDataSource.Factory()
        call.argument<String>("agent")?.let { http.setUserAgent(it) }
        val exo = ExoPlayer.Builder(activity)
            .setMediaSourceFactory(DefaultMediaSourceFactory(http)).build()
        player = exo
        val window = Dialog(activity, android.R.style.Theme_Black_NoTitleBar_Fullscreen)
        dialog = window
        val root = FrameLayout(activity)
        root.setBackgroundColor(Color.BLACK)
        // PlayerView 默认使用 SurfaceView，避免将 HDR 帧读回 Flutter 纹理。
        val view = PlayerView(activity)
        view.player = exo
        root.addView(view, FrameLayout.LayoutParams(-1, -1))
        val done = Button(activity).apply {
            text = "返回"
            setOnClickListener { close() }
        }
        root.addView(done, FrameLayout.LayoutParams(-2, -2, Gravity.TOP or Gravity.START))
        view.setControllerVisibilityListener(PlayerView.ControllerVisibilityListener { done.visibility = it })
        window.setContentView(root)
        window.setOnCancelListener { close() }
        window.window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.show()
        val timeout = Runnable { if (player === exo && !rendered) finish("原生播放超时，已返回兼容模式") }
        handler.postDelayed(timeout, 20000)
        exo.addListener(object : Player.Listener {
            override fun onTracksChanged(tracks: Tracks) {
                if (tracks.isEmpty) return
                val video = tracks.groups.filter { it.type == C.TRACK_TYPE_VIDEO && it.isSelected }
                val formats = video.flatMap { group ->
                    (0 until group.length).filter { group.isTrackSelected(it) }.map { group.getTrackFormat(it) }
                }
                val p5 = profile == 5 || formats.any { it.codecs?.contains(Regex("dv(he|h1)[.]05")) == true }
                if (formats.isEmpty() || (p5 && (!dv || !supportsP5() ||
                    formats.none { it.sampleMimeType == "video/dolby-vision" }))) {
                    handler.post { if (player === exo) finish("没有可用的原生视频解码器") }
                }
            }
            override fun onRenderedFirstFrame() {
                if (player !== exo) return
                rendered = true
                handler.removeCallbacks(timeout)
            }
            override fun onPlayerError(error: PlaybackException) {
                handler.post { if (player === exo) finish("系统无法播放此片源，已返回兼容模式") }
            }
            override fun onPlaybackStateChanged(state: Int) {
                if (state == Player.STATE_ENDED) handler.post { if (player === exo) finish(ended = true) }
            }
        })
        exo.setMediaItem(MediaItem.fromUri(requireNotNull(call.argument<String>("url"))), start)
        exo.prepare()
        exo.play()
        handler.post(object : Runnable {
            override fun run() {
                if (player !== exo) return
                if (rendered) channel.invokeMethod("progress", mapOf("ms" to exo.currentPosition, "playing" to exo.isPlaying))
                handler.postDelayed(this, 1000)
            }
        })
    }

    fun pause() { player?.pause() }
    fun close() = finish()

    private fun finish(error: String? = null, ended: Boolean = false) {
        val result = reply ?: return
        reply = null
        handler.removeCallbacksAndMessages(null)
        val exo = player
        player = null
        val ms = if (rendered) exo?.currentPosition ?: start else start
        dialog?.dismiss()
        dialog = null
        exo?.release()
        result.success(mapOf("ms" to ms, "error" to error, "ended" to ended))
    }
}

