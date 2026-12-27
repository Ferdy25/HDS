package com.hds.app.hds

import android.content.Context
import android.os.Handler
import android.os.Looper
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import kotlin.concurrent.thread

/** Explicit, one-time download. No audio or account details cross this connection. */
internal class VoicePack(context: Context) {
    val dir = File(context.noBackupFilesDir, "hds-whisper-base-bb53ee2")
    private val base = "https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base/resolve/bb53ee204431c90d314c1cc08d28d23e5b7927cc/"
    private val files = linkedMapOf(
        "base-encoder.int8.onnx" to "0b8fb1304b6109976038efff5ace81720e00386f3ff6b54ee8c75291ca0a1e11",
        "base-decoder.int8.onnx" to "9759d217388a01b3a4c7c15533201067b48ae819c4daafc8624e64b9409dc02d",
        "base-tokens.txt" to ""
    )
    private val main = Handler(Looper.getMainLooper())
    @Volatile private var cancelled = false
    @Volatile private var connection: HttpURLConnection? = null
    var busy = false
        private set
    fun ready() = files.keys.all { File(dir, it).isFile }
    fun remove() = !busy && (!dir.exists() || dir.deleteRecursively())
    fun cancel() {
        cancelled = true
        connection?.let { c -> thread { runCatching { c.disconnect() } } }
    }

    fun install(progress: (Int) -> Unit, done: (Boolean) -> Unit) {
        busy = true
        cancelled = false
        thread(name = "hds-speech-model") {
            var success = false
            val tmp = File(dir, "download.part")
            try {
                check(dir.isDirectory || dir.mkdirs())
                var size = 0L
                var last = -1
                for ((name, expected) in files) {
                    check(!cancelled)
                    val target = File(dir, name)
                    if (target.isFile) {
                        size += target.length()
                        continue
                    }
                    val link = URL(base + name).openConnection() as HttpURLConnection
                    connection = link
                    link.connectTimeout = 15000
                    link.readTimeout = 30000
                    link.useCaches = false
                    val digest = MessageDigest.getInstance("SHA-256")
                    try {
                        check(link.responseCode == 200 && link.url.protocol == "https")
                        link.inputStream.use { input ->
                            tmp.outputStream().buffered().use { out ->
                                val buf = ByteArray(65536)
                                while (!cancelled) {
                                    val n = input.read(buf)
                                    if (n < 0) break
                                    size += n
                                    check(size <= 170000000)
                                    digest.update(buf, 0, n)
                                    out.write(buf, 0, n)
                                    val percent = (size / 1610000L).toInt().coerceAtMost(99)
                                    if (percent > last) {
                                        last = percent
                                        main.post { progress(percent) }
                                    }
                                }
                            }
                        }
                    } finally { link.disconnect(); connection = null }
                    check(!cancelled)
                    if (expected.isNotEmpty()) {
                        check(digest.digest().joinToString("") { "%02x".format(it) } == expected)
                    } else {
                        check(tmp.length() in 800000L..850000L)
                        check(tmp.useLines { it.count() } >= 50000)
                    }
                    check(tmp.renameTo(target))
                }
                success = ready()
            } catch (_: Exception) {
                // An interrupted transfer never overwrites a complete file.
            } finally {
                tmp.delete()
                if (!success && !ready()) dir.deleteRecursively()
                main.post { busy = false; done(success) }
            }
        }
    }
}
