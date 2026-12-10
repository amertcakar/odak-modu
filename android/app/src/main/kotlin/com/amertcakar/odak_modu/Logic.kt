package com.amertcakar.odak_modu

/**
 * Saf oturum mantığı: Android'e bağımlı değil, böylece bilgisayarda test edilebilir.
 * Tüm süreler oturumun "sanal zamanı" (vt) üzerinden, milisaniye cinsinden.
 * vt, telefonun açılıştan beri geçen monoton sayacıyla ilerler; kullanıcı saati
 * ileri/geri alırsa oturum etkilenmez. Yeniden başlatmada monoton sayaç sıfırlanır,
 * o zaman aradaki süre duvar saatinden (en fazla MAX_GAP) eklenir.
 */
object Logic {
    const val MAX_GAP = 24L * 3600_000L
    const val MIN_DUR = 60_000L
    const val MAX_DUR = 240L * 60_000L

    fun advance(vt: Long, lastEl: Long, lastWall: Long, el: Long, wall: Long): Long {
        val d = if (el >= lastEl) el - lastEl else (wall - lastWall)
        return maxOf(0L, vt) + d.coerceIn(0L, MAX_GAP)
    }

    fun inBreak(vt: Long, breakUntil: Long) = breakUntil > 0 && vt < breakUntil

    fun worked(vt: Long, dur: Long, breakTotal: Long, breakStart: Long, breakUntil: Long): Long {
        val t = minOf(maxOf(0L, vt), dur)
        var w = t - maxOf(0L, breakTotal)
        if (breakUntil > 0) w -= (minOf(t, breakUntil) - breakStart).coerceAtLeast(0L)
        return w.coerceIn(0L, dur)
    }

    fun credits(worked: Long, every: Long, used: Int): Int {
        if (every <= 0) return 0
        val earned = worked / every
        return (earned - used).coerceIn(0L, 1000L).toInt()
    }

    fun nextCredit(worked: Long, every: Long): Long = if (every <= 0) 0L else every - (maxOf(0L, worked) % every)

    fun durMs(minutes: Long, overrideMs: Long): Long =
        if (overrideMs > 0) overrideMs.coerceIn(1_000L, MAX_DUR) else (minutes * 60_000L).coerceIn(MIN_DUR, MAX_DUR)

    fun shouldBlock(
        exempt: Boolean, inBreak: Boolean, lockHome: Boolean, isHome: Boolean,
        selected: Boolean, inAllowedCall: Boolean, allowLeft: Long
    ): Boolean {
        if (exempt || inBreak) return false
        if (lockHome && isHome) return true
        if (!selected) return false
        if (inAllowedCall) return false
        return allowLeft <= 0
    }

    fun notifLocked(inBreak: Boolean, selected: Boolean) = !inBreak && selected
}
