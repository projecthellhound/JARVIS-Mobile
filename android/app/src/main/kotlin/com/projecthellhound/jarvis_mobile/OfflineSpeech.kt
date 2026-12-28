package com.projecthellhound.jarvis_mobile

import android.app.Activity
import android.content.Intent
import android.media.AudioFormat
import android.os.*
import android.speech.tts.*
import com.k2fsa.sherpa.onnx.*
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.apache.commons.compress.archivers.tar.TarArchiveInputStream
import org.apache.commons.compress.compressors.bzip2.BZip2CompressorInputStream
import java.io.*
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.MessageDigest
import java.util.concurrent.Executors

class OfflineSpeech(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "jarvis/offline")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val downloads = Executors.newSingleThreadExecutor()
    private val pack = File(activity.noBackupFilesDir, "alan-v1")
    private var piper: OfflineTts? = null
    private var engine: TextToSpeech? = null
    private var ready = false
    private var closed = false
    private var waiting: (() -> Unit)? = null
    private var active: MethodChannel.Result? = null
    private var sequence = 0
    private var temp: File? = null
    private var downloading = false

    private fun alan(): OfflineTts {
        piper?.let { return it }
        val vits = OfflineTtsVitsModelConfig(
            model = File(pack, "en_GB-alan-medium.onnx").path,
            tokens = File(pack, "tokens.txt").path,
            dataDir = File(pack, "espeak-ng-data").path
        )
        return OfflineTts(null, OfflineTtsConfig(model = OfflineTtsModelConfig(
            vits = vits, numThreads = 2, provider = "cpu"
        ))).also { piper = it }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "installed" -> result.success(pack.isDirectory)
                "download" -> {
                    if (downloading || pack.isDirectory) {
                        result.success(pack.isDirectory)
                    } else {
                        downloading = true
                        downloads.execute {
                            val ok = runCatching { install() }.isSuccess
                            main.post {
                                downloading = false
                                if (!closed) result.success(ok)
                            }
                        }
                    }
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
                    val lang = call.argument<String>("language")!!
                    val text = call.argument<String>("text")!!
                    val speed = call.argument<Double>("speed")!!.toFloat()
                    val read = { readAloud(id, lang, text, speed) }
                    if (lang == "en" && pack.isDirectory) {
                        worker.execute {
                            val data = runCatching {
                                val audio = alan().generate(text, 0, speed)
                                check(audio.samples.isNotEmpty())
                                val bytes = ByteBuffer.allocate(audio.samples.size * 2).order(ByteOrder.LITTLE_ENDIAN)
                                for (s in audio.samples) bytes.putShort((s.coerceIn(-1f,1f)*32767).toInt().toShort())
                                audio.sampleRate to bytes.array()
                            }.getOrNull()
                            main.post {
                                if (id == sequence) {
                                    if (data == null) read() else complete(id, data.first, data.second)
                                }
                            }
                        }
                    } else read()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun complete(id: Int, rate: Int = 0, pcm: ByteArray? = null) {
        if (id != sequence) return
        val result = active ?: return
        active = null
        temp?.delete()
        temp = null
        if (rate <= 0 || pcm == null || pcm.isEmpty()) result.error("missing_voice", null, null)
        else result.success(mapOf("rate" to rate, "pcm" to pcm))
    }

    private fun readAloud(id: Int, lang: String, text: String, speed: Float) {
        if (!ready) {
            waiting = { if (ready) readAloud(id, lang, text, speed) else complete(id) }
            if (engine == null) {
                engine = TextToSpeech(activity.applicationContext) { status ->
                    main.post {
                        ready = status == TextToSpeech.SUCCESS
                        if (!ready) { engine?.shutdown(); engine = null }
                        val next = waiting
                        waiting = null
                        next?.invoke()
                    }
                }
            }
            return
        }
        val tts = engine ?: return complete(id)
        try {
            val country = if (lang == "en") "GB" else "IN"
            val voice = tts.voices.orEmpty().filter {
                it.locale.language == lang && !it.isNetworkConnectionRequired &&
                    TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty()
            }.sortedWith(compareByDescending<Voice> { it.locale.country == country }
                .thenByDescending { it.quality }.thenBy { it.latency }.thenBy { it.name }).firstOrNull()
                ?: return complete(id)
            if (tts.setVoice(voice) != TextToSpeech.SUCCESS) return complete(id)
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
                    main.post { complete(id, rate, bytes) }
                }
            })
            if (tts.synthesizeToFile(text, Bundle(), file, id.toString()) != TextToSpeech.SUCCESS) complete(id)
        } catch (_: Exception) { complete(id) }
    }

    private fun stop() {
        sequence++
        waiting = null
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
        engine?.shutdown()
        worker.execute { piper?.release() }
        worker.shutdown()
        downloads.shutdown()
    }

    private fun install() {
        val name = "vits-piper-en_GB-alan-medium-int8"
        val archive = File.createTempFile("alan-", ".bz2", activity.cacheDir)
        val staging = File(pack.parentFile, "alan-${System.nanoTime()}")
        try {
            val request = URL("https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/$name.tar.bz2").openConnection()
            request.connectTimeout = 15000
            request.readTimeout = 60000
            val digest = MessageDigest.getInstance("SHA-256")
            java.security.DigestInputStream(request.getInputStream(), digest).use { input ->
                archive.outputStream().use { out ->
                    val block = ByteArray(65536)
                    var total = 0
                    while (true) {
                        val n = input.read(block)
                        if (n < 0) break
                        total += n
                        check(total <= 21103831)
                        out.write(block, 0, n)
                    }
                }
            }
            check(digest.digest().joinToString("") { "%02x".format(it) } ==
                "f0b2526c9600657141ccbbe412f6159dceedab5bab4ba4e8857d9443acb50de4")
            TarArchiveInputStream(BZip2CompressorInputStream(archive.inputStream().buffered())).use { tar ->
                while (true) {
                    val entry = tar.nextEntry ?: break
                    if (!entry.isFile || !entry.name.startsWith("$name/")) continue
                    val file = File(staging, entry.name.removePrefix("$name/"))
                    check(file.canonicalPath.startsWith(staging.canonicalPath + "/"))
                    file.parentFile?.mkdirs()
                    file.outputStream().use { tar.copyTo(it) }
                }
            }
            check(File(staging, "tokens.txt").isFile && staging.renameTo(pack))
            if (!worker.isShutdown) worker.execute { runCatching { alan() } }
        } finally {
            archive.delete()
            staging.deleteRecursively()
        }
    }
}
