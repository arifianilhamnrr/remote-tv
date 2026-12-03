package dev.remotetv.scrcpy_video

import android.media.MediaCodec
import android.media.MediaFormat
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.view.TextureRegistry
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

class ScrcpyVideoPlugin : FlutterPlugin, MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var textureRegistry: TextureRegistry
    private val sessions = ConcurrentHashMap<Long, DecoderSession>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        textureRegistry = binding.textureRegistry
        channel = MethodChannel(binding.binaryMessenger, "dev.remotetv/scrcpy_video")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        for (session in sessions.values) {
            session.dispose()
        }
        sessions.clear()
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "create" -> {
                val width = call.argument<Int>("width") ?: 1280
                val height = call.argument<Int>("height") ?: 720
                val codecName = call.argument<String>("codec") ?: "h264"
                val producer = textureRegistry.createSurfaceProducer()
                producer.setSize(width, height)
                val session = DecoderSession(producer, width, height, codecName)
                val id = producer.id()
                sessions[id] = session
                result.success(id)
            }
            "decode" -> {
                val id = (call.argument<Number>("textureId"))?.toLong()
                val data = call.argument<ByteArray>("data")
                val ptsUs = (call.argument<Number>("ptsUs"))?.toLong() ?: 0L
                val isConfig = call.argument<Boolean>("isConfig") ?: false
                val isKeyFrame = call.argument<Boolean>("isKeyFrame") ?: false
                if (id == null || data == null) {
                    result.error("INVALID_ARGS", "Missing textureId or data", null)
                    return
                }
                val session = sessions[id]
                if (session == null) {
                    result.success(null)
                    return
                }
                session.enqueue(data, ptsUs, isConfig, isKeyFrame)
                result.success(null)
            }
            "resize" -> {
                val id = (call.argument<Number>("textureId"))?.toLong()
                val width = call.argument<Int>("width") ?: 1280
                val height = call.argument<Int>("height") ?: 720
                val session = if (id != null) sessions[id] else null
                session?.resize(width, height)
                result.success(null)
            }
            "dispose" -> {
                val id = (call.argument<Number>("textureId"))?.toLong()
                val session = if (id != null) sessions.remove(id) else null
                session?.dispose()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private class DecoderSession(
        private val producer: TextureRegistry.SurfaceProducer,
        private var width: Int,
        private var height: Int,
        codecWireName: String
    ) {
        private val mimeType: String = when (codecWireName) {
            "h265" -> MediaFormat.MIMETYPE_VIDEO_HEVC
            "av1" -> "video/av01"
            else -> MediaFormat.MIMETYPE_VIDEO_AVC
        }
        private val executor = Executors.newSingleThreadExecutor()
        private var codec: MediaCodec? = null
        private var lastConfig: ByteArray? = null
        @Volatile
        private var released = false

        init {
            executor.execute {
                initCodecLocked(width, height)
            }
        }

        fun enqueue(data: ByteArray, ptsUs: Long, isConfig: Boolean, isKeyFrame: Boolean) {
            if (released) return
            executor.execute {
                if (released) return@execute
                if (isConfig) {
                    lastConfig = data
                }
                val mc = codec ?: return@execute
                try {
                    val inIdx = mc.dequeueInputBuffer(10_000L)
                    if (inIdx >= 0) {
                        val buf = mc.getInputBuffer(inIdx)
                        if (buf != null) {
                            buf.clear()
                            buf.put(data)
                            var flags = 0
                            if (isConfig) flags = flags or MediaCodec.BUFFER_FLAG_CODEC_CONFIG
                            if (isKeyFrame) flags = flags or MediaCodec.BUFFER_FLAG_KEY_FRAME
                            mc.queueInputBuffer(inIdx, 0, data.size, ptsUs, flags)
                        }
                    }
                    drainOutput(mc)
                } catch (_: Exception) {
                    // Recover codec cleanly if surface or format resets.
                }
            }
        }

        fun resize(newWidth: Int, newHeight: Int) {
            if (released) return
            executor.execute {
                if (released) return@execute
                width = newWidth
                height = newHeight
                producer.setSize(newWidth, newHeight)
                releaseCodecLocked()
                initCodecLocked(newWidth, newHeight)
                lastConfig?.let { cfg ->
                    val mc = codec ?: return@let
                    val inIdx = mc.dequeueInputBuffer(10_000L)
                    if (inIdx >= 0) {
                        mc.getInputBuffer(inIdx)?.apply {
                            clear()
                            put(cfg)
                        }
                        mc.queueInputBuffer(inIdx, 0, cfg.size, 0L, MediaCodec.BUFFER_FLAG_CODEC_CONFIG)
                    }
                }
            }
        }

        fun dispose() {
            if (released) return
            released = true
            executor.execute {
                releaseCodecLocked()
                producer.release()
            }
            executor.shutdown()
        }

        private fun initCodecLocked(w: Int, h: Int) {
            try {
                val format = MediaFormat.createVideoFormat(mimeType, w, h)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    format.setInteger(MediaFormat.KEY_LOW_LATENCY, 1)
                }
                val mc = MediaCodec.createDecoderByType(mimeType)
                mc.configure(format, producer.surface, null, 0)
                mc.start()
                codec = mc
            } catch (_: Exception) {
                codec = null
            }
        }

        private fun drainOutput(mc: MediaCodec) {
            val info = MediaCodec.BufferInfo()
            while (true) {
                val outIdx = mc.dequeueOutputBuffer(info, 0L)
                if (outIdx >= 0) {
                    val render = info.size > 0
                    mc.releaseOutputBuffer(outIdx, render)
                } else if (outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    // SurfaceProducer automatically tracks MediaCodec output dimensions.
                } else {
                    break
                }
            }
        }

        private fun releaseCodecLocked() {
            try {
                codec?.stop()
            } catch (_: Exception) {
            }
            try {
                codec?.release()
            } catch (_: Exception) {
            }
            codec = null
        }
    }
}
