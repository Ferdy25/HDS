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
    @Volatile private var stopped = false
    @Volatile private var cancelled = false
    @Volatile private var tail: FloatArray? = null
    @Volatile private var drained = false
    @Volatile private var failure = ""
    fun finish() { stopped = true }
    fun cancel() { cancelled = true; stopped = true; queue.clear() }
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
            fun flush() {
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
                if (voiced >= 5 && (quiet >= 32 || (length > rate * 10 && quiet >= 9))) flush()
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
                val phrase = queue.poll(100, TimeUnit.MILLISECONDS)
                val samples = phrase ?: if (drained && queue.isEmpty()) {
                    tail?.also { tail = null } ?: continue
                } else continue
                if (cancelled) break
                val model = engine ?: recognizer().also { engine = it }
                val stream = model.createStream()
                try {
                    stream.acceptWaveform(samples, 16000)
                    model.decode(stream)
                    val text = model.getResult(stream).text.trim()
                    if (!cancelled && text.isNotEmpty()) event("final", text)
                } finally { stream.release() }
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

    private fun recognizer(): OfflineRecognizer {
        val whisper = OfflineWhisperModelConfig(
            encoder = File(dir, "base-encoder.int8.onnx").absolutePath,
            decoder = File(dir, "base-decoder.int8.onnx").absolutePath,
            language = "", task = "transcribe"
        )
        return OfflineRecognizer(config = OfflineRecognizerConfig(
            modelConfig = OfflineModelConfig(
                whisper = whisper, modelType = "whisper", numThreads = 2,
                tokens = File(dir, "base-tokens.txt").absolutePath
            )
        ))
    }
}
