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

    // Short metallic pulses with a bright upper partial and a softer body
    // for phone speakers. Synthesize once, in memory, without soundtrack audio.
    private fun chirp(low: Double, high: Double, ms: Int, level: Double, decay: Double = 2.2) =
        ShortArray(ms * rate / 1000) { i ->
            val t = i.toDouble() / rate
            val u = t * 1000 / ms
            val phase = 2 * PI * t * (low + (high - low) * u / 2)
            val env = (1 - exp(-t * 950)) * exp(-decay * u) * minOf(1.0, (1-u)*12)
            val wave = sin(phase) + .58 * sin(phase * 2.008) + .23 * sin(phase * .503)
            (env * level * wave).toInt().toShort()
        }

    private fun gap(ms: Int) = ShortArray(rate * ms / 1000)
    private val cues by lazy {
        mapOf(
            "scan" to (chirp(1850.0, 2400.0, 60, 3500.0) + gap(27) +
                chirp(2740.0, 2750.0, 125, 5800.0) + gap(16) +
                chirp(2850.0, 2780.0, 125, 3200.0)),
            // The ring settles first, followed by two distinct confirmation ticks.
            "ready" to (chirp(2080.0, 2220.0, 220, 2800.0) + gap(360) +
                chirp(2790.0, 2780.0, 118, 3500.0) + gap(125) +
                chirp(2750.0, 2720.0, 115, 5100.0) + gap(27) +
                chirp(3500.0, 3450.0, 145, 3900.0)),
            "close" to (chirp(2750.0, 2740.0, 48, 5900.0) +
                chirp(2980.0, 360.0, 146, 6100.0, 1.45))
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
