package com.hds.app.hds

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.mlkit.common.MlKit
import com.google.mlkit.common.MlKitException
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognition
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognitionModel
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognitionModelIdentifier
import com.google.mlkit.vision.digitalink.recognition.DigitalInkRecognizerOptions
import com.google.mlkit.vision.digitalink.recognition.Ink
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Recognize ordered touch samples locally. Only model installation uses the network. */
internal object JournalHandwriting {
    fun install(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "hds/journal/ink").setMethodCallHandler { call, reply ->
            if (call.method != "read" && call.method != "prepare") {
                reply.notImplemented()
                return@setMethodCallHandler
            }
            var stage = "identifier"
            try {
                // Avoid Locale's legacy Indonesian "in" alias during model lookup.
                val language = if (call.argument<String>("language") == "en") {
                    DigitalInkRecognitionModelIdentifier.EN
                } else {
                    DigitalInkRecognitionModelIdentifier.ID
                }
                stage = "model"
                val model = DigitalInkRecognitionModel.builder(language).build()
                if (call.method == "prepare") {
                    stage = "manager"
                    val manager = try {
                        RemoteModelManager.getInstance()
                    } catch (first: IllegalStateException) {
                        // Some release variants lack the startup provider. Only
                        // initialize explicitly if the singleton was unavailable.
                        stage = "initialize"
                        MlKit.initialize(context.applicationContext)
                        stage = "manager"
                        RemoteModelManager.getInstance()
                    }
                    stage = "check"
                    prepare(manager, model, reply)
                    return@setMethodCallHandler
                }
                stage = "samples"
                val samples = requireNotNull(call.argument<List<List<List<Number>>>>("lines"))
                val ink = Ink.builder()
                for (line in samples) {
                    if (line.isEmpty()) continue
                    val pen = Ink.Stroke.builder()
                    for (point in line) {
                        pen.addPoint(Ink.Point.create(point[0].toFloat(), point[1].toFloat(), point[2].toLong()))
                    }
                    ink.addStroke(pen.build())
                }
                stage = "client"
                val client = DigitalInkRecognition.getClient(DigitalInkRecognizerOptions.builder(model).build())
                stage = "read"
                val reading = try {
                    client.recognize(ink.build())
                } catch (e: Exception) {
                    client.close()
                    throw e
                }
                reading.addOnCompleteListener { task ->
                    client.close()
                    if (task.isSuccessful) {
                        reply.success(task.result.candidates.take(5).map { it.text })
                    } else {
                        failure(reply, "read", task.exception)
                    }
                }
            } catch (problem: Exception) {
                failure(reply, stage, problem)
            } catch (problem: LinkageError) {
                failure(reply, stage, problem)
            }
        }
    }

    private fun failure(reply: MethodChannel.Result, stage: String, cause: Throwable?) {
        val code = (cause as? MlKitException)?.errorCode
        val kind = when {
            code == MlKitException.NOT_ENOUGH_SPACE -> "storage"
            cause is SecurityException -> "permission"
            else -> stage
        }
        // Keep handwriting samples and recognized text out of logs.
        val reason = cause?.javaClass?.simpleName ?: "Unknown"
        val where = cause?.stackTrace?.firstOrNull()
        Log.w("HDSInk", "stage=$stage code=$code type=$reason at=$where cause=${cause?.cause?.javaClass?.simpleName}")
        reply.error(kind, reason, code)
    }

    private fun prepare(
        manager: RemoteModelManager,
        model: DigitalInkRecognitionModel,
        reply: MethodChannel.Result
    ) {
        val conditions = DownloadConditions.Builder().build()
        fun download(retry: Boolean) {
            try {
                manager.download(model, conditions).addOnCompleteListener { task ->
                    val cause = task.exception
                    when {
                        task.isSuccessful -> reply.success(true)
                        (cause as? MlKitException)?.errorCode == MlKitException.NOT_ENOUGH_SPACE ->
                            failure(reply, "download", cause)
                        retry -> Handler(Looper.getMainLooper()).postDelayed({ download(false) }, 1400L)
                        else -> {
                            // A concurrent install may have completed after the failed request.
                            try {
                                manager.isModelDownloaded(model).addOnCompleteListener { check ->
                                    if (check.isSuccessful && check.result == true) reply.success(true)
                                    else failure(reply, "download", cause ?: check.exception)
                                }
                            } catch (e: Exception) {
                                failure(reply, "download", cause ?: e)
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                failure(reply, "download", e)
            }
        }
        try {
            manager.isModelDownloaded(model).addOnCompleteListener { task ->
                if (task.isSuccessful && task.result == true) reply.success(true)
                else download(true)
            }
        } catch (_: Exception) {
            download(true)
        }
    }
}
