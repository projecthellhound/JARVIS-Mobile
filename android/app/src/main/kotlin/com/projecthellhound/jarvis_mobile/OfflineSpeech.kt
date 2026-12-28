package com.projecthellhound.jarvis_mobile

import android.app.Activity
import android.content.Intent
import android.content.ContentValues
import android.os.Build
import android.provider.MediaStore
import android.media.AudioFormat
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.Locale
import kotlin.concurrent.thread

class OfflineSpeech(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "jarvis/offline")
    private val main = Handler(Looper.getMainLooper())
    private var engine: TextToSpeech? = null
    private var ready = false
    private var closed = false
    private val pending = mutableListOf<(TextToSpeech?) -> Unit>()
    private var active: MethodChannel.Result? = null
    private var sequence = 0
    private var temp: File? = null
    private var currentVoice: String? = null

    init {
        // Bind while Flutter draws the first frame. No sound is played here.
        withEngine {}
        val retired = File(activity.noBackupFilesDir, "alan-v1")
        if (retired.exists()) thread(name = "remove-old-voice") { retired.deleteRecursively() }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "list" -> withEngine { tts ->
                    val choices = tts?.let { available(it) }.orEmpty().map {
                        mapOf("language" to it.locale.language, "name" to it.name,
                              "region" to it.locale.getDisplayCountry(Locale.ENGLISH))
                    }
                    result.success(choices)
                }
                "voices" -> {
                    try {
                        activity.startActivity(Intent(TextToSpeech.Engine.ACTION_INSTALL_TTS_DATA))
                        result.success(null)
                    } catch (_: Exception) {
                        try {
                            activity.startActivity(Intent("com.android.settings.TTS_SETTINGS"))
                            result.success(null)
                        } catch (_: Exception) { result.error("settings", null, null) }
                    }
                }
                "stop" -> { stop(); result.success(null) }
                "synthesize" -> {
                    stop()
                    val id = sequence
                    active = result
                    val lang = call.argument<String>("language").orEmpty()
                    val text = call.argument<String>("text").orEmpty()
                    val speed = call.argument<Double>("speed")?.toFloat() ?: 1f
                    val name = call.argument<String>("voice").orEmpty()
                    val sample = call.argument<Int>("sampleNumber")?.takeIf { lang=="en" && it in 1..10 }
                    withEngine { tts ->
                        if (id == sequence) {
                            if (tts == null) complete(id)
                            else readAloud(tts, id, lang, text, speed, name, sample)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun withEngine(action: (TextToSpeech?) -> Unit) {
        if (ready) return action(engine)
        pending.add(action)
        if (engine != null) return
        try {
            engine = TextToSpeech(activity.applicationContext) { status ->
                main.post {
                    if (!closed) initialized(status == TextToSpeech.SUCCESS)
                }
            }
        } catch (_: Exception) { initialized(false) }
    }

    private fun initialized(success: Boolean) {
        ready = success
        if (!ready) { engine?.shutdown(); engine = null }
        val actions = pending.toList()
        pending.clear()
        actions.forEach { it(engine) }
    }

    private fun available(tts: TextToSpeech): List<Voice> = runCatching {
        tts.voices.orEmpty().filter {
            it.locale.language in setOf("en", "ta", "ml") && !it.isNetworkConnectionRequired &&
                TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty()
        }.distinctBy { it.name }.sortedBy { it.name }
    }.getOrDefault(emptyList())

    private fun select(tts: TextToSpeech, lang: String, name: String): Voice? {
        val options = available(tts).filter { it.locale.language == lang }
        if (name == "recommended") {
            val preferred = when (lang) {
                "ta" -> "ta-in-x-tac-local"
                "ml" -> "ml-in-x-mle-local"
                else -> "en-gb-x-gbd-local"
            }
            options.firstOrNull { it.name == preferred }?.let { return it }
        } else if (name.isNotEmpty()) return options.firstOrNull { it.name == name }
        val default = tts.defaultVoice
        options.firstOrNull { it.name == default?.name }?.let { return it }
        val locale = when {
            lang != "en" -> Locale(lang,"IN")
            Locale.getDefault().language == "en" -> Locale.getDefault()
            else -> Locale.UK
        }
        // Use Android's own language preference when no explicit Jarvis choice exists.
        tts.setLanguage(locale)
        val preferred = tts.voice?.name
        return options.firstOrNull { it.name == preferred }
            ?: options.firstOrNull { it.locale.country == locale.country }
            ?: options.firstOrNull()
    }

    private fun saveVoiceSample(file: File, name: String, number: Int): Boolean {
        if (Build.VERSION.SDK_INT < 29 || file.length() <= 44) return false
        val resolver = activity.contentResolver
        val safe = name.replace(Regex("[^a-zA-Z0-9_-]"), "_").take(64)
        val metadata = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, number.toString().padStart(2, '0') + "-" + safe + ".wav")
            put(MediaStore.MediaColumns.MIME_TYPE, "audio/wav")
            put(MediaStore.MediaColumns.RELATIVE_PATH, "Download/Jarvis Voices")
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, metadata) ?: return false
        try {
            resolver.openOutputStream(uri)!!.use { out -> file.inputStream().use { it.copyTo(out) } }
            val ready = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            check(resolver.update(uri, ready, null, null) > 0)
            return true
        } catch (_: Exception) {
            resolver.delete(uri, null, null)
            return false
        }
    }

    private fun complete(id: Int, rate: Int = 0, pcm: ByteArray? = null, saved: Boolean? = null) {
        if (id != sequence) return
        val result = active ?: return
        active = null
        temp?.delete()
        temp = null
        if (rate <= 0 || pcm == null || pcm.isEmpty()) result.error("missing_voice", null, null)
        else if (saved != null) result.success(mapOf("saved" to saved))
        else {
            Log.i("JarvisVoice", "ready voice=$currentVoice rate=$rate")
            result.success(mapOf("rate" to rate, "pcm" to pcm))
        }
    }

    private fun readAloud(tts: TextToSpeech, id: Int, lang: String, text: String, speed: Float, name: String, sample: Int?) {
        try {
            val voice = select(tts, lang, name) ?: return complete(id)
            if (tts.setVoice(voice) != TextToSpeech.SUCCESS || tts.voice?.name != voice.name) {
                return complete(id)
            }
            currentVoice = voice.name
            tts.setSpeechRate(speed)
            val file = File.createTempFile("read-", ".wav", activity.cacheDir)
            temp = file
            tts.setOnUtteranceProgressListener(object: UtteranceProgressListener() {
                val buffer = ByteArrayOutputStream()
                var rate = 0
                override fun onStart(key: String) {}
                override fun onBeginSynthesis(key: String, hz: Int, format: Int, channels: Int) {
                    if (key == id.toString() && format == AudioFormat.ENCODING_PCM_16BIT && channels == 1) rate = hz
                }
                override fun onAudioAvailable(key: String, bytes: ByteArray) {
                    if (key == id.toString()) buffer.write(bytes)
                }
                override fun onError(key: String) {
                    if (key == id.toString()) main.post { complete(id) }
                }
                override fun onDone(key: String) {
                    if (key != id.toString()) return
                    val bytes = buffer.toByteArray()
                    val saved = sample?.let { runCatching { saveVoiceSample(file, name, it) }.getOrDefault(false) }
                    main.post { complete(id, rate, bytes, saved) }
                }
            })
            if (tts.synthesizeToFile(text, Bundle(), file, id.toString()) != TextToSpeech.SUCCESS) complete(id)
        } catch (_: Exception) { complete(id) }
    }

    private fun stop() {
        sequence++
        if (active != null) engine?.stop()
        active?.error("cancelled", null, null)
        active = null
        temp?.delete()
        temp = null
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        stop()
        pending.clear()
        engine?.shutdown()
    }
}
