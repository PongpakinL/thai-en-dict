package com.thaiendict.thai_en_dict

import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private val channelName = "com.thaiendict/tts"
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private var pendingText: String? = null
    private var pendingLocale: Locale = Locale.US

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        tts = TextToSpeech(this, this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "speak" -> {
                        val text = call.argument<String>("text")?.trim().orEmpty()
                        val localeTag = call.argument<String>("locale") ?: "en-US"
                        if (text.isEmpty()) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        val locale = if (localeTag.equals("en-GB", ignoreCase = true)) {
                            Locale.UK
                        } else {
                            Locale.US
                        }
                        if (ttsReady) {
                            speakInternal(text, locale)
                        } else {
                            pendingText = text
                            pendingLocale = locale
                        }
                        result.success(null)
                    }

                    "stop" -> {
                        pendingText = null
                        tts?.stop()
                        result.success(null)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            ttsReady = true
            tts?.setSpeechRate(0.95f)
            pendingText?.let { text ->
                speakInternal(text, pendingLocale)
                pendingText = null
            }
        }
    }

    private fun speakInternal(text: String, locale: Locale) {
        val engine = tts ?: return
        val langResult = engine.setLanguage(locale)
        if (langResult == TextToSpeech.LANG_MISSING_DATA ||
            langResult == TextToSpeech.LANG_NOT_SUPPORTED
        ) {
            engine.setLanguage(Locale.US)
        }
        engine.speak(text, TextToSpeech.QUEUE_FLUSH, null, "dict_utterance")
    }

    override fun onDestroy() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        ttsReady = false
        super.onDestroy()
    }
}
