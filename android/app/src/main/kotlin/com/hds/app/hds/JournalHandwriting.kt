package com.hds.app.hds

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
    fun install(messenger: BinaryMessenger) {
        MethodChannel(messenger, "hds/journal/ink").setMethodCallHandler { call, reply ->
            if (call.method != "read" && call.method != "prepare") {
                reply.notImplemented()
                return@setMethodCallHandler
            }
            try {
                val tag = if (call.argument<String>("language") == "en") "en" else "id"
                val language = requireNotNull(DigitalInkRecognitionModelIdentifier.fromLanguageTag(tag))
                val model = DigitalInkRecognitionModel.builder(language).build()
                val manager = RemoteModelManager.getInstance()
                if (call.method == "prepare") {
                    manager.isModelDownloaded(model).addOnSuccessListener { ready ->
                        if (ready) {
                            reply.success(true)
                        } else {
                            manager.download(model, DownloadConditions.Builder().build())
                                .addOnSuccessListener { reply.success(true) }
                                .addOnFailureListener { reply.error("download", it.message, null) }
                        }
                    }.addOnFailureListener { reply.error("model", it.message, null) }
                    return@setMethodCallHandler
                }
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
                val client = DigitalInkRecognition.getClient(DigitalInkRecognizerOptions.builder(model).build())
                client.recognize(ink.build()).addOnCompleteListener { task ->
                    client.close()
                    if (task.isSuccessful) {
                        reply.success(task.result.candidates.take(5).map { it.text })
                    } else {
                        reply.error("read", task.exception?.message, null)
                    }
                }
            } catch (problem: Exception) {
                reply.error("ink", problem.message, null)
            }
        }
    }
}
