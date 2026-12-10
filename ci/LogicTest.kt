import com.amertcakar.odak_modu.Logic
import kotlin.random.Random

var pass = 0
var fail = 0

fun check(name: String, cond: Boolean) {
    if (cond) pass++ else { fail++; println("FAIL: $name") }
}

const val M = 60_000L

fun main() {
    // --- zaman ilerletme / saat hilesi ---
    check("normal ilerleme", Logic.advance(0, 1000, 5000, 4000, 8000) == 3000L)
    check("duvar saati ileri alınınca etkisiz", Logic.advance(0, 1000, 5000, 2000, 5000 + 10 * 3600_000L) == 1000L)
    check("duvar saati geri alınınca etkisiz", Logic.advance(10 * M, 1000, 5_000_000, 61_000, 1_000) == 11 * M)
    check("yeniden başlatma: duvar farkı eklenir", Logic.advance(10 * M, 9_000_000, 100 * M, 500, 103 * M) == 13 * M)
    check("yeniden başlatma + geri saat: eksiye düşmez", Logic.advance(10 * M, 9_000_000, 100 * M, 500, 50 * M) == 10 * M)
    check("yeniden başlatma + dev ileri saat: üst sınır", Logic.advance(0, 9_000_000, 0, 500, 1000L * 3600_000L) == Logic.MAX_GAP)
    check("negatif vt düzeltilir", Logic.advance(-500, 0, 0, 100, 100) == 100L)

    // --- süre ---
    check("dakika -> ms", Logic.durMs(50, 0) == 50 * M)
    check("alt sınır", Logic.durMs(0, 0) == Logic.MIN_DUR)
    check("negatif süre", Logic.durMs(-10, 0) == Logic.MIN_DUR)
    check("üst sınır", Logic.durMs(100000, 0) == Logic.MAX_DUR)
    check("test ms override", Logic.durMs(50, 20_000) == 20_000L)
    check("override üst sınır", Logic.durMs(50, Long.MAX_VALUE) == Logic.MAX_DUR)

    // --- çalışılan süre ve mola hakları ---
    val dur = 100 * M
    check("molasız çalışma", Logic.worked(30 * M, dur, 0, 0, 0) == 30 * M)
    check("tamamlanmış mola düşülür", Logic.worked(40 * M, dur, 5 * M, 0, 0) == 35 * M)
    check("süren mola düşülür", Logic.worked(28 * M, dur, 0, 25 * M, 30 * M) == 25 * M)
    check("bitmiş ama işlenmemiş mola", Logic.worked(40 * M, dur, 0, 25 * M, 30 * M) == 35 * M)
    check("süre sonrası çalışma sınırlı", Logic.worked(500 * M, dur, 0, 0, 0) == dur)
    check("negatifler sıfır", Logic.worked(-5, dur, 999 * M, 0, 0) == 0L)
    check("hak yok", Logic.credits(24 * M, 25 * M, 0) == 0)
    check("1 hak", Logic.credits(25 * M, 25 * M, 0) == 1)
    check("2 hak birikir", Logic.credits(51 * M, 25 * M, 0) == 2)
    check("kullanılan düşer", Logic.credits(51 * M, 25 * M, 2) == 0)
    check("fazla kullanım eksiye düşmez", Logic.credits(10 * M, 25 * M, 5) == 0)
    check("mola kapalı", Logic.credits(999 * M, 0, 0) == 0)
    check("sonraki hak", Logic.nextCredit(20 * M, 25 * M) == 5 * M)
    check("sonraki hak sınırda", Logic.nextCredit(25 * M, 25 * M) == 25 * M)
    check("mola içinde", Logic.inBreak(26 * M, 30 * M))
    check("mola bitti", !Logic.inBreak(30 * M, 30 * M))
    check("mola yok", !Logic.inBreak(30 * M, 0))

    // --- engelleme kararları ---
    fun b(ex: Boolean = false, br: Boolean = false, lh: Boolean = true, home: Boolean = false,
          sel: Boolean = false, call: Boolean = false, al: Long = 0) = Logic.shouldBlock(ex, br, lh, home, sel, call, al)
    check("seçili kilitli", b(sel = true))
    check("seçili değil açık", !b())
    check("izin süresi varken açık", !b(sel = true, al = 1000))
    check("izin bitince kilitli", b(sel = true, al = 0))
    check("molada açık", !b(sel = true, br = true))
    check("molada ana ekran açık", !b(home = true, br = true))
    check("ana ekran kilidi", b(home = true))
    check("ana ekran kilidi kapalıysa açık", !b(home = true, lh = false))
    check("telefon/istisna her zaman açık", !b(ex = true, sel = true, home = true))
    check("izinli uygulama araması açık", !b(sel = true, call = true))
    check("bildirim kilidi", Logic.notifLocked(false, true) && !Logic.notifLocked(true, true) && !Logic.notifLocked(false, false))

    // --- simülasyon: 200 rastgele oturum, değişmezler bozulmamalı ---
    val r = Random(42)
    repeat(200) { run ->
        val d = Logic.durMs(r.nextLong(1, 241), 0)
        val every = if (r.nextBoolean()) Logic.durMs(r.nextLong(5, 60), 0) else 0L
        val blen = r.nextLong(1, 30) * M
        var vt = 0L; var el = r.nextLong(0, 1_000_000_000); var wall = r.nextLong(0, 2_000_000_000_000)
        var used = 0; var bTot = 0L; var bStart = 0L; var bUntil = 0L
        var steps = 0
        while (vt < d && steps < 5000) {
            steps++
            // gerçek zaman ilerler, bazen saat oynanır, bazen yeniden başlatma olur
            val step = r.nextLong(0, 120_000)
            val nel: Long; val nwall: Long
            when (r.nextInt(20)) {
                0 -> { nel = r.nextLong(0, 1000); nwall = wall + step }           // yeniden başlatma
                1 -> { nel = el + step; nwall = wall + r.nextLong(-1_000_000_000, 1_000_000_000) } // saat hilesi
                else -> { nel = el + step; nwall = wall + step }
            }
            val nvt = Logic.advance(vt, el, wall, nel, nwall)
            check("vt geri gitmez (run $run)", nvt >= vt)
            check("tek adımda en fazla MAX_GAP", nvt - vt <= Logic.MAX_GAP)
            vt = nvt; el = nel; wall = nwall
            if (bUntil > 0 && vt >= bUntil) { bTot += bUntil - bStart; bStart = 0; bUntil = 0 }
            val w = Logic.worked(vt, d, bTot, bStart, bUntil)
            val cr = Logic.credits(w, every, used)
            check("çalışma 0..dur", w in 0..d)
            check("hak >= 0", cr >= 0)
            check("çalışma + mola <= vt", w + bTot <= minOf(vt, d) + 1)
            if (cr > 0 && !Logic.inBreak(vt, bUntil) && r.nextInt(3) == 0) {
                used++; bStart = vt; bUntil = minOf(vt + blen, d)
                check("mola süreyi aşmaz", bUntil <= d)
            }
            check("kullanılan <= kazanılan", every == 0L || used <= w / every + 0)
        }
    }

    println("Logic testleri: $pass geçti, $fail kaldı")
    if (fail > 0) kotlin.system.exitProcess(1)
}
