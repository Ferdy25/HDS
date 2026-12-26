package com.hds.app.hds

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.speech.RecognizerIntent
import android.system.Os
import android.system.OsConstants
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.sqrt

/** Android owns the picker and speech UI. All PDF work is confined to one worker. */
internal class JournalInput(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "hds/journal/input")
    private val executor = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var request = 0
    private var document: PdfRenderer? = null
    private var documentId = 0
    @Volatile private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val tag = if (call.argument<String>("lang") == "en-US") "en-US" else "id-ID"
                    launch(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                        putExtra(RecognizerIntent.EXTRA_LANGUAGE, tag)
                        putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                    }, SPEECH, result)
                }
                "pickPdf" -> launch(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "application/pdf"
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }, PDF, result)
                "page" -> {
                    val id = call.argument<Int>("id")
                    val index = call.argument<Int>("index") ?: -1
                    val thumbnail = call.argument<Boolean>("thumbnail") == true
                    work(result) {
                        val pdf = checkNotNull(document)
                        check(id == documentId && index in 0 until pdf.pageCount)
                        pdf.openPage(index).use { render(it, thumbnail) }
                    }
                }
                "closePdf" -> {
                    val id = call.argument<Int>("id")
                    work(result) {
                        if (id == documentId) releasePdf()
                        null
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun launch(intent: Intent, code: Int, reply: MethodChannel.Result) {
        if (pending != null || closed) {
            reply.error("busy", "Another input is in use", null)
            return
        }
        request = code
        pending = reply
        try {
            activity.startActivityForResult(intent, code)
        } catch (failure: Exception) {
            pending = null
            reply.error("unavailable", "No compatible activity available", null)
        }
    }

    fun receive(code: Int, resultCode: Int, data: Intent?): Boolean {
        if (code != request) return false
        val reply = pending ?: return false
        pending = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            reply.success(null)
        } else if (code == SPEECH) {
            val spoken = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                ?.firstOrNull { it.isNotBlank() }
            reply.success(spoken)
        } else {
            val uri = data.data
            if (uri == null || uri.scheme != "content") {
                reply.error("provider", "Unable to read this document", null)
                return true
            }
            work(reply) {
                releasePdf()
                val fd = seekable(uri)
                val pdf = try {
                    PdfRenderer(fd)
                } catch (failure: Throwable) {
                    runCatching { fd.close() }
                    throw failure
                }
                document = pdf
                if (pdf.pageCount <= 0) {
                    releasePdf()
                    throw IOException("Empty PDF")
                }
                documentId++
                mapOf("id" to documentId, "count" to pdf.pageCount)
            }
        }
        return true
    }

    // Storage providers can return a non-seekable pipe for a cloud document.
    // Unlink the private fallback immediately. The FD owns it until close.
    private fun seekable(uri: Uri): ParcelFileDescriptor {
        val fd = activity.contentResolver.openFileDescriptor(uri, "r")
            ?: throw IOException("No file descriptor")
        if (runCatching { Os.lseek(fd.fileDescriptor, 0L, OsConstants.SEEK_SET) }.isSuccess) return fd
        ParcelFileDescriptor.AutoCloseInputStream(fd).use { input ->
            val scratch = File.createTempFile("hds-page-", ".tmp", activity.cacheDir)
            try {
                val reader = ParcelFileDescriptor.open(scratch, ParcelFileDescriptor.MODE_READ_ONLY)
                try {
                    scratch.outputStream().use { output ->
                        check(scratch.delete())
                        val buffer = ByteArray(65536)
                        while (!closed) {
                            val count = input.read(buffer)
                            if (count < 0) break
                            output.write(buffer, 0, count)
                        }
                        check(!closed)
                    }
                    return reader
                } catch (failure: Throwable) {
                    reader.close()
                    throw failure
                }
            } finally {
                scratch.delete()
            }
        }
    }

    private fun render(page: PdfRenderer.Page, thumb: Boolean): Map<String, Any> {
        val w = page.width
        val h = page.height
        require(w > 0 && h > 0)
        val scale = if (thumb) 460.0 / max(w, h) else
            minOf(2160.0 / max(w, h), sqrt(3300000.0 / (w.toDouble() * h)))
        val bitmap = Bitmap.createBitmap(max(1, (w * scale).roundToInt()),
            max(1, (h * scale).roundToInt()), Bitmap.Config.ARGB_8888)
        try {
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            val output = ByteArrayOutputStream()
            // Keep text, charts and linework lossless. Compress dense scans separately.
            check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, output))
            if (!thumb && output.size() > 900_000) {
                val photo = ByteArrayOutputStream()
                check(bitmap.compress(Bitmap.CompressFormat.JPEG, 93, photo))
                if (photo.size() < output.size()) {
                    return mapOf("width" to w, "height" to h, "bytes" to photo.toByteArray())
                }
            }
            return mapOf("width" to w, "height" to h, "bytes" to output.toByteArray())
        } finally {
            bitmap.recycle()
        }
    }

    private fun work(reply: MethodChannel.Result, op: () -> Any?) {
        executor.execute {
            try {
                if (!closed) {
                    val value = op()
                    if (!closed) reply.success(value)
                }
            } catch (_: OutOfMemoryError) {
                if (!closed) reply.error("memory", "Page too complex", null)
            } catch (_: SecurityException) {
                if (!closed) reply.error("protected", "Protected or inaccessible PDF", null)
            } catch (_: Exception) {
                if (!closed) reply.error("pdf", "Unable to read PDF page", null)
            }
        }
    }

    private fun releasePdf() {
        val old = document
        document = null
        old?.close()
    }

    fun dispose() {
        closed = true
        pending?.success(null)
        pending = null
        channel.setMethodCallHandler(null)
        executor.execute { releasePdf() }
        executor.shutdown()
    }

    private companion object {
        const val SPEECH = 0x4d31
        const val PDF = 0x4d32
    }
}
