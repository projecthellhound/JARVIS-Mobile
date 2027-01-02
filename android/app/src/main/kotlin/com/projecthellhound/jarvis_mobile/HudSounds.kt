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

    // Short, airy mechanical swipes. A deterministic noise source feeds
    // a moving bandpass. The envelope reaches zero at both ends.
    private fun sweep(ms: Int, rising: Boolean): ShortArray {
        var seed = 437
        var low = 0.0
        var band = 0.0
        val count = rate * ms / 1000
        return ShortArray(count) { i ->
            seed = seed * 1664525 + 1013904223
            val u = i.toDouble() / (count - 1)
            val p = if (rising) u else 1 - u
            val f = 2 * sin(PI * (670 + 2460 * p * p) / rate)
            low += f * band
            band += f * (seed / 2147483648.0 - low - .42 * band)
            (band * sin(PI * u) * 4100).toInt().coerceIn(-12000,12000).toShort()
        }
    }

    private fun gap(ms: Int) = ShortArray(rate * ms / 1000)
    private val cues by lazy {
        mapOf(
            "boot" to (chirp(330.0, 1050.0, 220, 2800.0, 1.45) +
                chirp(1460.0, 1510.0, 108, 2100.0)),
            "resolve" to sweep(285, true),
            "dock" to (sweep(86, false) + chirp(1720.0, 1610.0, 66, 2100.0)),
            "expand" to chirp(720.0, 1490.0, 109, 2100.0),
            "collapse" to chirp(1510.0, 660.0, 101, 1750.0),
            "scan" to (sweep(330, true) + gap(18) +
                chirp(2640.0, 2710.0, 119, 3700.0)),
            "ready" to (chirp(2710.0, 2740.0, 81, 3500.0) + gap(76) +
                chirp(2840.0, 2740.0, 122, 2950.0)),
            "close" to (chirp(2720.0, 2690.0, 45, 3100.0) +
                sweep(250, false)),
            "error" to chirp(584.0, 380.0, 180, 3500.0)
        )
    }
    init { worker.execute { cues.size } }

    @Volatile private var volume = .6f
    private var priority = 0
    private var busyUntil = 0L
    private var last = ""
    private var lastAt = 0L
    fun stop() { generation++; busyUntil = 0L }
    fun dispose() { stop(); worker.shutdownNow() }

    // Called on the platform thread. Only one native audio track is live.
    fun update(name: String, gain: Float, speech: Boolean) {
        volume = gain.coerceIn(0f, 1f) * (if (speech) .30f else 1f)
        if (name == "stop" || volume == 0f) { stop(); return }
        if (worker.isShutdown || name == "mix") return
        val now = android.os.SystemClock.elapsedRealtime()
        val rank = when(name) {
            "error" -> 3
            "ready", "scan", "close" -> 2
            else -> 1
        }
        if ((name == last && now - lastAt < 320) || (now < busyUntil && rank < priority)) return
        last = name
        lastAt = now
        priority = rank
        busyUntil = now + 280
        val id = ++generation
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
                var mix = volume
                track.setVolume(mix)
                track.play()
                repeat(samples.size * 100 / rate + 12) {
                    if (id != generation || track.playbackHeadPosition >= samples.size) return@execute
                    if (mix != volume) {
                        mix = volume
                        track.setVolume(mix)
                    }
                    Thread.sleep(10)
                }
            } catch (_: Exception) {
                // A missing output route must not interrupt a conversation.
            } finally { audio?.release() }
        }
    }
}
