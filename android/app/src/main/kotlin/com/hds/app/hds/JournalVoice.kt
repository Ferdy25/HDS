package com.hds.app.hds

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** A turn ends when the service produces a result. Only Flutter ends a dictation. */
internal class JournalVoice(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "hds/journal/voice")
    private val main = Handler(Looper.getMainLooper())
    private val models = VoicePack(activity.applicationContext)
    private var current: Int? = null
    private var permissionFor: Int? = null
    private var local = false
    private var system: SpeechRecognizer? = null
    private var capture: VoiceCapture? = null
    private var stopping = false
    private var disposed = false
    private var autoFailed = false
    private val permissionCode = 0x4d33

    init {
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<Int>("id") ?: 0
            when (call.method) {
                "status" -> result.success(status())
                "download" -> {
                    if (current != null || models.busy) result.error("busy", null, null)
                    else models.install(
                        { progress -> if (!disposed) channel.invokeMethod("progress", progress) },
                        { success ->
                            if (!disposed) {
                                if (success) result.success(status())
                                else result.error("download", null, null)
                            }
                        }
                    )
                }
                "remove" -> {
                    if (current != null || models.busy) result.error("busy", null, null)
                    else if (models.remove()) result.success(status())
                    else result.error("storage", null, null)
                }
                "start" -> {
                    if (current != null || permissionFor != null || models.busy) {
                        result.error("busy", null, null)
                    } else {
                        current = id
                        local = models.ready()
                        stopping = false
                        result.success(null)
                        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
                            PackageManager.PERMISSION_GRANTED) {
                            listen(id)
                        } else {
                            permissionFor = id
                            try {
                                activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), permissionCode)
                            } catch (_: Exception) {
                                permissionFor = null
                                end(id, "not-allowed")
                            }
                        }
                    }
                }
                "stop" -> { if (current == id) stop(id); result.success(null) }
                "cancel" -> { if (current == id) clear(); result.success(null) }
                "cancelDownload" -> { models.cancel(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun status() = when {
        models.ready() -> "local"
        Build.VERSION.SDK_INT >= 34 && !autoFailed -> "auto"
        else -> "system"
    }

    fun permission(code: Int, grants: IntArray): Boolean {
        if (code != permissionCode) return false
        val id = permissionFor ?: return true
        permissionFor = null
        if (id == current) {
            if (grants.firstOrNull() == PackageManager.PERMISSION_GRANTED &&
                !activity.isFinishing && !activity.isDestroyed) listen(id)
            else end(id, "not-allowed")
        }
        return true
    }

    private fun send(id: Int, kind: String, text: String = "") {
        if (!disposed && current == id) {
            channel.invokeMethod("event", mapOf("id" to id, "kind" to kind, "text" to text))
        }
    }

    private fun end(id: Int, error: String = "") {
        if (current != id) return
        send(id, if (error.isEmpty()) "end" else "error", error)
        clear()
    }

    private fun clear() {
        current = null
        val old = system
        system = null
        runCatching { old?.cancel() }
        runCatching { old?.destroy() }
        capture?.cancel()
        capture = null
    }

    private fun stop(id: Int) {
        if (stopping) return
        stopping = true
        when {
            permissionFor == id -> end(id)
            local -> capture?.finish()
            else -> {
                runCatching { system?.stopListening() }
                main.postDelayed({ if (current == id) end(id) }, 2400)
            }
        }
    }

    fun background() {
        current?.let { id ->
            if (permissionFor != id) {
                send(id, "background")
                stop(id)
            }
        }
    }

    fun dispose() {
        disposed = true
        clear()
        models.cancel()
        channel.setMethodCallHandler(null)
    }

    private fun listen(id: Int) {
        try {
            if (local) {
                val mic = VoiceCapture(models.dir) { kind, text ->
                    main.post {
                        when (kind) {
                            "end" -> end(id)
                            "error" -> end(id, text)
                            else -> send(id, kind, text)
                        }
                    }
                }
                capture = mic
                mic.start()
                return
            }
            if (!SpeechRecognizer.isRecognitionAvailable(activity)) {
                end(id, "unavailable")
                return
            }
            val auto = Build.VERSION.SDK_INT >= 34 && !autoFailed
            val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 3000L)
                if (Build.VERSION.SDK_INT >= 34 && auto) {
                    putExtra(RecognizerIntent.EXTRA_ENABLE_LANGUAGE_DETECTION, true)
                    putStringArrayListExtra(RecognizerIntent.EXTRA_LANGUAGE_DETECTION_ALLOWED_LANGUAGES,
                        arrayListOf("id-ID", "en-US"))
                    putExtra(RecognizerIntent.EXTRA_ENABLE_LANGUAGE_SWITCH,
                        RecognizerIntent.LANGUAGE_SWITCH_BALANCED)
                    putStringArrayListExtra(RecognizerIntent.EXTRA_LANGUAGE_SWITCH_ALLOWED_LANGUAGES,
                        arrayListOf("id-ID", "en-US"))
                }
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "id-ID")
            }
            val rec = SpeechRecognizer.createSpeechRecognizer(activity)
            system = rec
            rec.setRecognitionListener(object : RecognitionListener {
                private fun best(bundle: Bundle?) =
                    bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()
                override fun onReadyForSpeech(params: Bundle?) { send(id, "ready") }
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {
                    // Some providers never send a final result after detecting silence.
                    main.postDelayed({ if (current == id && !stopping) end(id) }, 4500)
                }
                override fun onEvent(eventType: Int, params: Bundle?) {}
                override fun onPartialResults(partialResults: Bundle?) {
                    val text = best(partialResults)
                    if (text.isNotBlank()) send(id, "partial", text)
                }
                override fun onResults(results: Bundle?) {
                    val text = best(results)
                    if (text.isNotBlank()) send(id, "final", text)
                    end(id)
                }
                override fun onError(error: Int) {
                    if (current != id) return
                    if (stopping && error == SpeechRecognizer.ERROR_CLIENT) {
                        end(id)
                        return
                    }
                    when (error) {
                        SpeechRecognizer.ERROR_SPEECH_TIMEOUT, SpeechRecognizer.ERROR_NO_MATCH -> end(id)
                        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> end(id, "network")
                        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> end(id, "busy")
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> end(id, "not-allowed")
                        SpeechRecognizer.ERROR_CLIENT, 12, 13 -> {
                            if (auto && !autoFailed && !stopping) {
                                autoFailed = true
                                send(id, "fallback")
                                end(id)
                            } else end(id, "unavailable")
                        }
                        else -> end(id, "service")
                    }
                }
            })
            rec.startListening(intent)
        } catch (_: SecurityException) {
            end(id, "not-allowed")
        } catch (_: Exception) {
            end(id, "unavailable")
        }
    }
}
