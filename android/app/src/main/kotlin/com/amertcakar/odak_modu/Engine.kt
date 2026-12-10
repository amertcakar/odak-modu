package com.amertcakar.odak_modu

import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.provider.Settings
import android.telecom.TelecomManager
import org.json.JSONArray
import org.json.JSONObject

/**
 * Oturum durumu ve kurallar. Uygulama, erişilebilirlik ve bildirim servisi aynı süreçte,
 * ana iş parçacığında çalışır. Süre hesapları Logic'te (saf, test edilebilir).
 */
object Engine {
    private const val PREF = "odak"
    const val QUEUE_MAX = 200
    val callPkgs = mutableSetOf<String>()
    private var homeCache: Set<String>? = null

    private val PHONE = setOf(
        "com.android.dialer", "com.google.android.dialer", "com.samsung.android.dialer",
        "com.samsung.android.incallui", "com.android.incallui", "com.android.server.telecom",
        "com.android.phone", "com.android.contacts", "com.google.android.contacts",
        "com.samsung.android.app.contacts", "com.android.emergency", "com.google.android.apps.safetyhub",
        "com.android.mms", "com.google.android.apps.messaging", "com.samsung.android.messaging"
    )

    fun prefs(c: Context) = c.getSharedPreferences(PREF, Context.MODE_PRIVATE)
    private fun el() = SystemClock.elapsedRealtime()
    private fun wall() = System.currentTimeMillis()

    fun session(c: Context): JSONObject? {
        val raw = prefs(c).getString("session", null) ?: return null
        return try { JSONObject(raw) } catch (e: Exception) { null }
    }

    fun save(c: Context, s: JSONObject?) {
        val e = prefs(c).edit()
        if (s == null) e.remove("session") else e.putString("session", s.toString())
        e.apply()
    }

    fun start(c: Context, cfg: JSONObject) {
        val s = JSONObject()
        s.put("mode", if (cfg.optString("mode") == "notif") "notif" else "full")
        s.put("dur", Logic.durMs(cfg.optLong("dur", 50), cfg.optLong("durMs", 0)))
        s.put("vt", 0L)
        s.put("lastEl", el())
        s.put("lastWall", wall())
        val selIn = cfg.optJSONArray("sel") ?: JSONArray()
        val sel = JSONArray()
        val seen = HashSet<String>()
        for (i in 0 until selIn.length()) {
            val p = selIn.optString(i, "")
            if (p.isNotBlank() && p != c.packageName && !isPhone(c, p) && seen.add(p)) sel.put(p)
        }
        s.put("sel", sel)
        val allow = JSONObject()
        val aMin = cfg.optJSONObject("allow") ?: JSONObject()
        val aMs = cfg.optJSONObject("allowMs") ?: JSONObject()
        for (i in 0 until sel.length()) {
            val p = sel.optString(i)
            val v = if (aMs.has(p)) aMs.optLong(p, 0L) else aMin.optLong(p, 0L).coerceIn(0L, 60L) * 60_000L
            allow.put(p, maxOf(0L, v))
        }
        s.put("allow", allow)
        val every = when {
            !cfg.optBoolean("breaks", true) -> 0L
            cfg.optLong("everyMs", 0) > 0 -> cfg.optLong("everyMs")
            else -> cfg.optLong("every", 25).coerceIn(5L, 240L) * 60_000L
        }
        s.put("every", every)
        s.put("blen", if (cfg.optLong("blenMs", 0) > 0) cfg.optLong("blenMs") else cfg.optLong("blen", 5).coerceIn(1L, 60L) * 60_000L)
        s.put("calls", cfg.optBoolean("calls", true))
        s.put("lockHome", cfg.optBoolean("lockHome", true))
        s.put("usedBreaks", 0)
        s.put("breakTotal", 0L)
        s.put("breakStart", 0L)
        s.put("breakUntil", 0L)
        s.put("blocked", 0)
        s.put("mirrored", 0)
        s.put("lastBlocked", "")
        s.put("lastBlockedAt", 0L)
        prefs(c).edit().putString("queue", "[]").apply()
        save(c, s)
    }

    /** Sanal zamanı ilerletir, mola ve oturum bitişini işler. Oturum bittiyse null. */
    fun tick(c: Context): JSONObject? {
        val s = session(c) ?: return null
        val e = el()
        val w = wall()
        val vt = Logic.advance(s.optLong("vt"), s.optLong("lastEl"), s.optLong("lastWall"), e, w)
        s.put("vt", vt)
        s.put("lastEl", e)
        s.put("lastWall", w)
        if (vt >= s.optLong("dur")) {
            save(c, s)
            finish(c, true)
            return null
        }
        val bu = s.optLong("breakUntil")
        if (bu > 0 && vt >= bu) {
            s.put("breakTotal", s.optLong("breakTotal") + (bu - s.optLong("breakStart")))
            s.put("breakStart", 0L)
            s.put("breakUntil", 0L)
            save(c, s)
            Notifs.info(c, "Mola bitti", "Odak zamanı, kilitler yeniden devrede.")
        } else {
            save(c, s)
        }
        return s
    }

    fun vt(s: JSONObject) = s.optLong("vt")
    fun inBreak(s: JSONObject) = Logic.inBreak(vt(s), s.optLong("breakUntil"))
    fun worked(s: JSONObject) = Logic.worked(vt(s), s.optLong("dur"), s.optLong("breakTotal"), s.optLong("breakStart"), s.optLong("breakUntil"))
    fun credits(s: JSONObject) = Logic.credits(worked(s), s.optLong("every"), s.optInt("usedBreaks"))

    fun sel(s: JSONObject): Set<String> {
        val a = s.optJSONArray("sel") ?: return emptySet()
        return (0 until a.length()).map { a.optString(it) }.toSet()
    }

    fun allowLeft(s: JSONObject, p: String): Long = s.optJSONObject("allow")?.optLong(p, 0L) ?: 0L

    fun setAllow(c: Context, s: JSONObject, p: String, v: Long) {
        val a = s.optJSONObject("allow") ?: JSONObject()
        a.put(p, maxOf(0L, v))
        s.put("allow", a)
        save(c, s)
    }

    fun useBreak(c: Context): Boolean {
        val s = tick(c) ?: return false
        if (inBreak(s) || credits(s) < 1) return false
        val v = vt(s)
        s.put("usedBreaks", s.optInt("usedBreaks") + 1)
        s.put("breakStart", v)
        s.put("breakUntil", minOf(v + s.optLong("blen"), s.optLong("dur")))
        save(c, s)
        deliverQueue(c)
        return true
    }

    fun endBreak(c: Context) {
        val s = tick(c) ?: return
        if (!inBreak(s)) return
        s.put("breakTotal", s.optLong("breakTotal") + (vt(s) - s.optLong("breakStart")))
        s.put("breakStart", 0L)
        s.put("breakUntil", 0L)
        save(c, s)
    }

    fun finish(c: Context, done: Boolean) {
        val s = session(c) ?: return
        val p = prefs(c)
        p.edit()
            .putLong("statMin", p.getLong("statMin", 0L) + worked(s) / 60_000L)
            .putInt("statN", p.getInt("statN", 0) + 1)
            .apply()
        save(c, null)
        deliverQueue(c)
        Notifs.info(c, if (done) "Oturum tamamlandı" else "Oturum bitirildi", "Tüm uygulamalar yeniden açık.")
    }

    fun noteBlocked(c: Context, s: JSONObject, p: String) {
        s.put("blocked", s.optInt("blocked") + 1)
        s.put("lastBlocked", label(c, p))
        s.put("lastBlockedAt", vt(s))
        save(c, s)
        val pr = prefs(c)
        pr.edit().putInt("statBlk", pr.getInt("statBlk", 0) + 1).apply()
    }

    fun bump(c: Context, s: JSONObject, key: String) {
        s.put(key, s.optInt(key) + 1)
        save(c, s)
    }

    /** Arayüzün ve testlerin okuduğu durum. */
    fun state(c: Context): Map<String, Any?> {
        val p = prefs(c)
        val m = hashMapOf<String, Any?>(
            "statMin" to p.getLong("statMin", 0L),
            "statN" to p.getInt("statN", 0),
            "statBlk" to p.getInt("statBlk", 0)
        )
        val s = tick(c)
        if (s == null) {
            m["active"] = false
            m["queued"] = queued(c)
            return m
        }
        val v = vt(s)
        val every = s.optLong("every")
        val ib = inBreak(s)
        val w = worked(s)
        m["active"] = true
        m["mode"] = s.optString("mode")
        m["totalMs"] = s.optLong("dur")
        m["remainingMs"] = maxOf(0L, s.optLong("dur") - v)
        m["inBreak"] = ib
        m["breakLeftMs"] = if (ib) s.optLong("breakUntil") - v else 0L
        m["breaksEnabled"] = every > 0
        m["breakLenMin"] = s.optLong("blen") / 60_000L
        m["credits"] = credits(s)
        m["nextCreditMs"] = Logic.nextCredit(w, every)
        m["queued"] = queued(c)
        m["mirrored"] = s.optInt("mirrored")
        m["blocked"] = s.optInt("blocked")
        m["lastBlocked"] = s.optString("lastBlocked")
        m["lastBlockedAgo"] = if (s.optString("lastBlocked").isEmpty()) 999_999L else v - s.optLong("lastBlockedAt")
        val al = hashMapOf<String, Any>()
        s.optJSONObject("allow")?.let { o -> o.keys().forEach { k -> al[k] = o.optLong(k) } }
        m["allow"] = al
        m["sel"] = sel(s).toList()
        return m
    }

    // --- bildirim kuyruğu ---
    private fun queue(c: Context): JSONArray =
        try { JSONArray(prefs(c).getString("queue", "[]")) } catch (e: Exception) { JSONArray() }

    fun queued(c: Context) = queue(c).length()

    fun enqueue(c: Context, pkg: String, title: String, text: String) {
        val q = queue(c)
        if (q.length() >= QUEUE_MAX) return
        q.put(JSONObject().put("pkg", pkg).put("title", title.take(200)).put("text", text.take(500)))
        prefs(c).edit().putString("queue", q.toString()).apply()
    }

    fun deliverQueue(c: Context) {
        val q = queue(c)
        prefs(c).edit().putString("queue", "[]").apply()
        if (q.length() > 0) Notifs.deliver(c, q)
    }

    // --- paket yardımcıları ---
    fun label(c: Context, p: String): String = try {
        val pm = c.packageManager
        pm.getApplicationLabel(pm.getApplicationInfo(p, 0)).toString()
    } catch (e: Exception) { p }

    fun homes(c: Context): Set<String> {
        homeCache?.let { return it }
        val i = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
        val r = c.packageManager.queryIntentActivities(i, 0)
            .map { it.activityInfo.packageName }
            .toSet() - setOf(c.packageName, "com.android.settings")
        homeCache = r
        return r
    }

    fun isPhone(c: Context, p: String): Boolean {
        if (p in PHONE) return true
        return try {
            val tm = c.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
            tm?.defaultDialerPackage == p
        } catch (e: Exception) { false }
    }

    fun isKeyboard(c: Context, p: String): Boolean {
        val ime = Settings.Secure.getString(c.contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD) ?: return false
        return ime.startsWith("$p/")
    }

    fun isSystemUi(c: Context, p: String) = p == "com.android.systemui" || p == "android" || isKeyboard(c, p)

    fun exempt(c: Context, p: String) = p == c.packageName || isSystemUi(c, p) || isPhone(c, p)

    fun shouldBlock(c: Context, s: JSONObject, p: String): Boolean = Logic.shouldBlock(
        exempt = exempt(c, p),
        inBreak = inBreak(s),
        lockHome = s.optBoolean("lockHome", true),
        isHome = p in homes(c),
        selected = p in sel(s),
        inAllowedCall = s.optBoolean("calls", true) && p in callPkgs,
        allowLeft = allowLeft(s, p)
    )

    fun notifLocked(s: JSONObject, p: String) = Logic.notifLocked(inBreak(s), p in sel(s))
}
