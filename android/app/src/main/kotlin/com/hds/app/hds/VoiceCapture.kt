package com.hds.app.hds

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import com.k2fsa.sherpa.onnx.OfflineModelConfig
import com.k2fsa.sherpa.onnx.OfflineRecognizer
import com.k2fsa.sherpa.onnx.OfflineRecognizerConfig
import com.k2fsa.sherpa.onnx.OfflineWhisperModelConfig
import java.io.File
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlin.math.sqrt

/** One producer and one decoder. No recording files, bounded audio buffers. */
internal class VoiceCapture(private val dir: File, private val event: (String, String) -> Unit) {
    private val queue = ArrayBlockingQueue<FloatArray>(10)
    // One disposable preview at most. Committed phrases take priority.
    private val preview = java.util.concurrent.atomic.AtomicReference<FloatArray?>(null)
    @Volatile private var decoding = false
    @Volatile private var stopped = false
    @Volatile private var cancelled = false
    @Volatile private var tail: FloatArray? = null
    @Volatile private var drained = false
    @Volatile private var failure = ""
    fun finish() { stopped = true }
    fun cancel() { cancelled = true; stopped = true; queue.clear(); preview.set(null) }
    fun start() {
        thread(name = "hds-mic") { collect() }
        thread(name = "hds-transcriber") { decode() }
    }

    @SuppressLint("MissingPermission") // JournalVoice checks before creating a capture.
    private fun collect() {
        var mic: AudioRecord? = null
        try {
            if (stopped) return
            val rate = 16000
            val mono = AudioFormat.CHANNEL_IN_MONO
            val pcm = AudioFormat.ENCODING_PCM_16BIT
            val min = AudioRecord.getMinBufferSize(rate, mono, pcm)
            check(min > 0)
            val recorder = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, mono, pcm, maxOf(min * 2, 16000))
            mic = recorder
            check(recorder.state == AudioRecord.STATE_INITIALIZED)
            if (stopped) return
            recorder.startRecording()
            check(recorder.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            event("ready", "")
            val chunk = FloatArray(rate * 15)
            val frame = ShortArray(320)
            var length = 0
            var quiet = 0
            var voiced = 0
            var noise = 45.0
            var nextPreview = rate
            fun flush() {
                preview.set(null)
                nextPreview = rate
                if (voiced >= 5 && !cancelled) {
                    val phrase = chunk.copyOf(length)
                    if (!queue.offer(phrase)) {
                        // Do not block the microphone waiting for model inference.
                        tail = phrase
                        stopped = true
                        failure = "backlog"
                        event("draining", "")
                    }
                }
                length = 0
                quiet = 0
                voiced = 0
            }
            while (!stopped) {
                val n = recorder.read(frame, 0, frame.size)
                check(n >= 0)
                if (n == 0) continue
                if (length + n > chunk.size) {
                    flush()
                    if (stopped) break
                }
                var power = 0.0
                for (i in 0 until n) {
                    val value = frame[i].toDouble()
                    power += value * value
                    chunk[length++] = (value / 32768.0).toFloat()
                }
                val rms = sqrt(power / n)
                if (rms > maxOf(105.0, noise * 2.6)) {
                    quiet = 0
                    voiced++
                } else {
                    noise += (rms - noise) * 0.025
                    quiet++
                }
                if (voiced < 5 && quiet >= 15 && length >= 4800) {
                    chunk.copyInto(chunk, 0, length - 3200, length)
                    length = 3200
                    voiced = 0
                    quiet = 10
                }
                // A pause ends a phrase, never the microphone session.
                if (voiced >= 5 && (quiet >= 24 || (length > rate * 6 && quiet >= 9))) {
                    flush()
                } else if (length >= nextPreview && voiced >= 8 && quiet < 6 &&
                    !decoding && queue.isEmpty() && preview.get() == null && !stopped) {
                    preview.set(chunk.copyOf(length))
                    nextPreview = length + rate * 3 / 2
                }
            }
            if (!cancelled) flush()
        } catch (_: Exception) {
            failure = "microphone"
        } finally {
            runCatching { mic?.stop() }
            runCatching { mic?.release() }
            drained = true
        }
    }

    private fun decode() {
        var engine: OfflineRecognizer? = null
        try {
            while (!cancelled && (!drained || queue.isNotEmpty() || tail != null)) {
                val phrase = queue.poll(75, TimeUnit.MILLISECONDS)
                val interim = if (phrase == null && !stopped && !drained && queue.isEmpty())
                    preview.getAndSet(null) else null
                val samples = phrase ?: interim ?: if (drained && queue.isEmpty()) {
                    tail?.also { tail = null } ?: continue
                } else continue
                if (cancelled) break
                decoding = true
                try {
                    val model = engine ?: OfflineRecognizer(config = config("")).also { engine = it }
                    val (text, language) = transcribe(model, samples)
                    if (cancelled) break
                    val other = language !in setOf("", "id", "in", "en")
                    if (interim != null) {
                        if (!other && !stopped && queue.isEmpty() && text.isNotBlank()) {
                            event("partial", text)
                        }
                    } else {
                        // Retry an unexpected language once. Reuse the loaded weights.
                        val result = if (other) {
                            try {
                                model.setConfig(config("id"))
                                transcribe(model, samples, forceIndonesian = true).first.ifBlank { text }
                            } finally {
                                model.setConfig(config(""))
                            }
                        } else text
                        if (!cancelled) event("final", result)
                    }
                } finally { decoding = false }
            }
        } catch (_: Exception) {
            failure = "model"
        } catch (_: LinkageError) {
            failure = "model"
        } catch (_: OutOfMemoryError) {
            failure = "memory"
        } finally {
            stopped = true
            runCatching { engine?.release() }
            if (!cancelled) {
                if (failure.isNotEmpty()) event("error", failure) else event("end", "")
            }
        }
    }

    private fun transcribe(model: OfflineRecognizer, samples: FloatArray,
                           forceIndonesian: Boolean = false): Pair<String, String> {
        val stream = model.createStream()
        try {
            // Older JNI packages may not expose per-stream options.
            runCatching {
                val option = stream.javaClass.getMethod("setOption", String::class.java, String::class.java)
                if (forceIndonesian) option.invoke(stream, "language", "id")
                else option.invoke(stream, "language_candidates", "id,en")
            }
            stream.acceptWaveform(samples, 16000)
            model.decode(stream)
            val result = model.getResult(stream)
            return result.text.trim() to result.lang.trim().lowercase().removePrefix("<|").removeSuffix("|>")
        } finally { stream.release() }
    }

    private fun config(language: String): OfflineRecognizerConfig {
        val whisper = OfflineWhisperModelConfig(
            encoder = File(dir, "base-encoder.int8.onnx").absolutePath,
            decoder = File(dir, "base-decoder.int8.onnx").absolutePath,
            language = language, task = "transcribe"
        )
        return OfflineRecognizerConfig(
            modelConfig = OfflineModelConfig(
                whisper = whisper, modelType = "whisper", numThreads = 2,
                tokens = File(dir, "base-tokens.txt").absolutePath
            )
        )
    }
}
