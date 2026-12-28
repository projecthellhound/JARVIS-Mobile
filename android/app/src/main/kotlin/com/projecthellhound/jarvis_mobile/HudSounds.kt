package com.projecthellhound.jarvis_mobile

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import java.util.concurrent.Executors
import kotlin.math.PI
import kotlin.math.sin
import kotlin.math.exp

/** Short synthesized interface sounds on the media mixer. No audio focus
 * request: a display transition must never duck or restart Jarvis's speech. */
class HudSounds {
    private val worker = Executors.newSingleThreadExecutor()
    private val rate = 24000
    @Volatile private var generation = 0

    // A fast attack, short resonant tail and faint inharmonic overtone.
    private fun pulse(from: Double, to: Double, ms: Int, gain: Double) =
        ShortArray(ms * rate / 1000) { i ->
            val t = i.toDouble() / rate
            val u = t * 1000 / ms
            val phase = 2 * PI * t * (from + (to - from) * u / 2)
            val env = (1 - exp(-t * 660)) * exp(-3.8 * u) * minOf(1.0, (1-u)*15)
            (env * gain * (sin(phase) + .23 * sin(phase * 1.506) +
                .12 * sin(phase * 2.018))).toInt().toShort()
        }

    private val cues by lazy {
        val gap = ShortArray(rate * 18 / 1000)
        mapOf(
            "scan" to (pulse(1680.0, 2540.0, 75, 4300.0) + gap +
                pulse(2740.0, 2610.0, 150, 3450.0)),
            "ready" to (pulse(2050.0, 2090.0, 88, 3500.0) + gap +
                pulse(3050.0, 3020.0, 100, 3000.0) + gap +
                pulse(2680.0, 2690.0, 185, 3200.0)),
            "close" to pulse(2480.0, 230.0, 235, 4800.0)
        )
    }

    fun stop() { generation++ }
    fun dispose() { stop(); worker.shutdownNow() }

    fun play(name: String) {
        val id = ++generation
        if (worker.isShutdown) return
        worker.execute {
            val samples = cues[name] ?: return@execute
            if (generation != id) return@execute
            var audio: AudioTrack? = null
            try {
                val track = AudioTrack.Builder()
                    .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                    .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
                    .setTransferMode(AudioTrack.MODE_STATIC)
                    .setBufferSizeInBytes(samples.size * 2).build()
                audio = track
                track.write(samples, 0, samples.size)
                if (generation != id) return@execute
                track.play()
                repeat(samples.size * 100 / rate + 12) {
                    if (id != generation || track.playbackHeadPosition >= samples.size) return@execute
                    Thread.sleep(10)
                }
            } catch (_: Exception) {
                // A missing output route must not interrupt a conversation.
            } finally { audio?.release() }
        }
    }
}
