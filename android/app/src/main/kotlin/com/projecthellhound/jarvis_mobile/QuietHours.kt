package com.projecthellhound.jarvis_mobile

import java.util.Calendar

/** Minutes on the local wall clock, including schedules that cross midnight. */
internal data class QuietHours(val enabled: Boolean, val start: Int, val end: Int) {
    init {
        require(start in 0..1439 && end in 0..1439 && start != end)
    }

    fun contains(minute: Int): Boolean = enabled && if (start < end)
        minute in start until end else minute >= start || minute < end

    fun shouldHold(watch: Boolean, allowDuringQuiet: Boolean, now: Calendar = Calendar.getInstance()) =
        active(now) && (watch || !allowDuringQuiet)

    fun active(now: Calendar = Calendar.getInstance()) =
        contains(now.get(Calendar.HOUR_OF_DAY) * 60 + now.get(Calendar.MINUTE))
}
