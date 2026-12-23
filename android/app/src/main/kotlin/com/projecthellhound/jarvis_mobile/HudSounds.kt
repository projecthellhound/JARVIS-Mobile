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

    private fun tone(from: Double, to: Double, ms: Int, shimmer: Double = .2) =
        ShortArray(ms * rate / 1000) { i ->
            val t = i.toDouble() / rate
            val u = t * 1000 / ms
            val phase = 2 * PI * t * (from + (to - from) * u / 2)
            val env = sin(PI*u) * exp(-1.6*u)
            (env * 5900 * (sin(phase) + shimmer * sin(phase * 2.013))).toInt().toShort()
        }

    private val cues by lazy {
        val tick = tone(1470.0, 1810.0, 68)
        val high = tone(2210.0, 2280.0, 84)
        val gap = ShortArray(850)
        mapOf(
            "start" to tone(155.0, 910.0, 380, .5),
            "lock" to (tick + gap + high),
            "tick" to tick,
            "scan" to (tone(760.0, 2080.0, 195) + gap + high + tick),
            "ready" to (high + gap + tick + high),
            "close" to tone(1580.0, 210.0, 180, .45),
            "dock" to tone(900.0, 510.0, 98),
            "rise" to tone(510.0, 900.0, 98),
            "error" to tone(420.0, 260.0, 145)
        )
    }

    fun stop() { generation++ }
    fun dispose() { stop(); worker.shutdownNow() }

    fun play(name: String) {
        val id = generation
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
