package com.hds.app.hds

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

internal object JournalPoster {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    fun install(context: Context, messenger: BinaryMessenger) {
        val cache = context.applicationContext.cacheDir.canonicalFile
        MethodChannel(messenger, "hds/journal/poster").setMethodCallHandler { call, reply ->
            val path = call.argument<String>("path")
            val ms = call.argument<Number>("ms")?.toLong() ?: 0L
            if (call.method != "preview" || path == null) {
                reply.notImplemented()
                return@setMethodCallHandler
            }
            worker.execute {
                val data = try {
                    val clip = File(path).canonicalFile
                    val parent = clip.parentFile
                    require(parent?.parentFile == cache && parent.name.startsWith("hds-playback-"))
                    require(clip.name == "clip.mp4" || clip.name == "clip.webm")
                    preview(clip, ms.coerceAtLeast(0))
                } catch (_: Exception) {
                    null
                } catch (_: OutOfMemoryError) {
                    null
                }
                main.post { reply.success(data) }
            }
        }
    }

    private fun preview(clip: File, ms: Long): ByteArray? {
        val reader = MediaMetadataRetriever()
        try {
            reader.setDataSource(clip.path)
            val time = ms * 1000
            val frame = if (Build.VERSION.SDK_INT >= 27) {
                reader.getScaledFrameAtTime(time, MediaMetadataRetriever.OPTION_CLOSEST, 512, 512)
            } else {
                reader.getFrameAtTime(time, MediaMetadataRetriever.OPTION_CLOSEST)
            } ?: return null
            try {
                val scale = 512f / maxOf(frame.width, frame.height)
                val small = if (scale >= 1) frame else Bitmap.createScaledBitmap(
                    frame, maxOf(1, (frame.width * scale).toInt()), maxOf(1, (frame.height * scale).toInt()), true
                )
                return try {
                    val stream = ByteArrayOutputStream()
                    if (small.compress(Bitmap.CompressFormat.JPEG, 78, stream)) stream.toByteArray() else null
                } finally {
                    if (small !== frame) small.recycle()
                }
            } finally {
                frame.recycle()
            }
        } finally {
            reader.release()
        }
    }
}
