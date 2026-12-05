package xyz.luan.audioplayers.player

import android.content.Context
import android.media.audiofx.AudioEffect
import android.media.audiofx.Equalizer
import org.json.JSONArray

internal class TunliEqualizer(context: Context) {
    private val preferences = context.getSharedPreferences("tunli_equalizer", Context.MODE_PRIVATE)
    private var effect: Equalizer? = null
    private var sessionId = 0
    private var preset: String? = null

    fun attach(audioSessionId: Int) {
        if (audioSessionId == sessionId && effect != null) return
        release()
        if (audioSessionId <= 0) return
        try {
            val equalizer = Equalizer(0, audioSessionId)
            effect = equalizer
            check(equalizer.numberOfBands > 0)
            val savedPreset = preferences.getString("preset", null)
            if (savedPreset != null && savedPreset in presets(equalizer)) {
                applyPreset(equalizer, savedPreset)
            } else {
                val saved = preferences.getString("bands", null)
                    ?.let { runCatching { JSONArray(it) }.getOrNull() }
                if (saved?.length() == equalizer.numberOfBands.toInt()) {
                    for (index in 0 until saved.length()) {
                        applyBand(equalizer, index, saved.optInt(index))
                    }
                    preset = null
                } else {
                    applyPreset(equalizer, "Normal")
                }
            }
            check(equalizer.setEnabled(preferences.getBoolean("enabled", false)) == AudioEffect.SUCCESS)
            sessionId = audioSessionId
        } catch (_: RuntimeException) {
            release()
        }
    }

    fun release() {
        val previous = effect
        effect = null
        sessionId = 0
        runCatching { previous?.release() }
    }

    fun state(): Map<String, Any?>? {
        val equalizer = effect ?: return null
        val levels = equalizer.bandLevelRange
        return mapOf(
            "enabled" to equalizer.enabled,
            "preset" to preset,
            "presets" to presets(equalizer),
            "minLevel" to levels[0].toInt(),
            "maxLevel" to levels[1].toInt(),
            "bands" to (0 until equalizer.numberOfBands.toInt()).map { index ->
                val band = index.toShort()
                mapOf(
                    "frequency" to equalizer.getCenterFreq(band),
                    "level" to equalizer.getBandLevel(band).toInt(),
                )
            },
        )
    }

    fun setEnabled(enabled: Boolean) {
        val equalizer = requireEffect()
        check(equalizer.setEnabled(enabled) == AudioEffect.SUCCESS)
        save(equalizer)
    }

    fun setPreset(name: String) {
        val equalizer = requireEffect()
        applyPreset(equalizer, name)
        save(equalizer)
    }

    fun setBand(index: Int, level: Int) {
        val equalizer = requireEffect()
        require(index in 0 until equalizer.numberOfBands.toInt())
        applyBand(equalizer, index, level)
        preset = null
        save(equalizer)
    }

    private fun requireEffect(): Equalizer = checkNotNull(effect) {
        "The playback session has no equalizer."
    }

    private fun presets(equalizer: Equalizer): List<String> =
        (listOf("Normal") + (0 until equalizer.numberOfPresets.toInt()).map {
            presetName(equalizer, it)
        }).filter { it.isNotBlank() }.distinct()

    private fun presetName(equalizer: Equalizer, index: Int): String =
        equalizer.getPresetName(index.toShort())?.substringBefore('\u0000')?.trim().orEmpty()

    private fun applyPreset(equalizer: Equalizer, name: String) {
        val index = (0 until equalizer.numberOfPresets.toInt()).firstOrNull {
            presetName(equalizer, it) == name
        }
        if (index != null) {
            equalizer.usePreset(index.toShort())
        } else {
            require(name == "Normal")
            for (band in 0 until equalizer.numberOfBands.toInt()) {
                applyBand(equalizer, band, 0)
            }
        }
        preset = name
    }

    private fun applyBand(equalizer: Equalizer, index: Int, level: Int) {
        val range = equalizer.bandLevelRange
        equalizer.setBandLevel(index.toShort(), level.coerceIn(range[0].toInt(), range[1].toInt()).toShort())
    }

    private fun save(equalizer: Equalizer) {
        val bands = JSONArray()
        for (index in 0 until equalizer.numberOfBands.toInt()) {
            bands.put(equalizer.getBandLevel(index.toShort()).toInt())
        }
        preferences.edit()
            .putBoolean("enabled", equalizer.enabled)
            .putString("preset", preset)
            .putString("bands", bands.toString())
            .apply()
    }
}
