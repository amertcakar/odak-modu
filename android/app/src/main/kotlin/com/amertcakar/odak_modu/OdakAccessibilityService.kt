package com.amertcakar.odak_modu

import android.accessibilityservice.AccessibilityService
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo

class OdakAccessibilityService : AccessibilityService() {

    private val h = Handler(Looper.getMainLooper())
    private var fg: String? = null
    private var lastGuard = 0L
    private var lastOpen = 0L

    private val tickR = object : Runnable {
        override fun run() {
            try { tick() } catch (e: Exception) { }
            h.postDelayed(this, 1000)
        }
    }

    // Telefonun kilidi açılınca oturum varsa sayaç karşılasın
    private val unlockRx = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context, i: Intent) {
            if (Engine.tick(applicationContext) != null) openSelf(force = true)
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        val f = IntentFilter(Intent.ACTION_USER_PRESENT).apply { addAction(Intent.ACTION_SCREEN_ON) }
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(unlockRx, f, Context.RECEIVER_EXPORTED)
        else registerReceiver(unlockRx, f)
        h.post(tickR)
    }

    override fun onDestroy() {
        h.removeCallbacks(tickR)
        try { unregisterReceiver(unlockRx) } catch (e: Exception) { }
        super.onDestroy()
    }

    override fun onInterrupt() {}

    override fun onAccessibilityEvent(e: AccessibilityEvent?) {
        e ?: return
        val p = e.packageName?.toString() ?: return
        val c = applicationContext
        when (e.eventType) {
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> {
                if (!Engine.isSystemUi(c, p)) fg = p
                check(p, true)
            }
            AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED -> if (p in GUARD) check(p, false)
        }
    }

    private fun check(p: String, full: Boolean) {
        val c = applicationContext
        val s = Engine.tick(c) ?: return
        if (full && Engine.shouldBlock(c, s, p)) {
            if (p !in Engine.homes(c)) Engine.noteBlocked(c, s, p)
            openSelf()
            return
        }
        // Oturum sırasında Odak modu'nun ayar sayfalarına (kapatma, kaldırma, izin geri alma) girilmesin
        if (p in GUARD && !Engine.inBreak(s)) {
            val t = android.os.SystemClock.elapsedRealtime()
            if (t - lastGuard < 400) {
                // Sayfa yüklenmeye devam ediyor olabilir: kısa süre sonra bir kez daha bak
                h.removeCallbacks(guardR)
                h.postDelayed(guardR, 450)
                return
            }
            lastGuard = t
            guardCheck()
        }
    }

    private val guardR = Runnable {
        val p = fg ?: return@Runnable
        val s = Engine.session(applicationContext) ?: return@Runnable
        if (p in GUARD && !Engine.inBreak(s)) {
            lastGuard = android.os.SystemClock.elapsedRealtime()
            guardCheck()
        }
    }

    private fun guardCheck() {
        // Sadece korunan (ayar) uygulamasının penceresine bak; bildirim çubuğundaki
        // "Odak modu" yazıları ya da başka pencereler yanlış alarm vermesin.
        val roots = mutableListOf<AccessibilityNodeInfo>()
        rootInActiveWindow?.let { if (it.packageName?.toString() in GUARD) roots.add(it) }
        try {
            windows?.forEach { w ->
                w.root?.let { r -> if (r.packageName?.toString() in GUARD) roots.add(r) }
            }
        } catch (e: Exception) { }
        var budget = 4000
        fun has(n: AccessibilityNodeInfo?, depth: Int): Boolean {
            if (n == null || depth > 40 || budget-- <= 0) return false
            val t = (n.text?.toString() ?: "") + " " + (n.contentDescription?.toString() ?: "")
            if (t.contains(GUARD_TEXT, ignoreCase = true)) return true
            for (i in 0 until n.childCount) if (has(n.getChild(i), depth + 1)) return true
            return false
        }
        val hit = roots.any { r ->
            (try { r.findAccessibilityNodeInfosByText(GUARD_TEXT).isNotEmpty() } catch (e: Exception) { false }) || has(r, 0)
        }
        if (hit) {
            performGlobalAction(GLOBAL_ACTION_BACK)
            openSelf(force = true)
        }
    }

    private fun tick() {
        val c = applicationContext
        val s = Engine.tick(c) ?: return
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        if (!pm.isInteractive) return
        val p = fg ?: return
        if (Engine.exempt(c, p)) return
        if (p in GUARD && !Engine.inBreak(s) && p !in Engine.sel(s)) guardCheck()
        if (!Engine.inBreak(s) && p in Engine.sel(s) && !(s.optBoolean("calls", true) && p in Engine.callPkgs)) {
            val left = Engine.allowLeft(s, p)
            if (left > 0) {
                Engine.setAllow(c, s, p, left - 1000)
                if (left - 1000 <= 0) {
                    Notifs.info(c, "${Engine.label(c, p)} için izin süren doldu", "Sayaca döndün.")
                    openSelf(force = true)
                }
                return
            }
        }
        if (Engine.shouldBlock(c, s, p)) openSelf()
    }

    private fun openSelf(force: Boolean = false) {
        val t = android.os.SystemClock.elapsedRealtime()
        if (!force && t - lastOpen < 700) return
        lastOpen = t
        try {
            startActivity(
                Intent(this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
            )
        } catch (e: Exception) {
            performGlobalAction(GLOBAL_ACTION_HOME)
        }
    }

    companion object {
        const val GUARD_TEXT = "Odak modu"
        val GUARD = setOf(
            "com.android.settings", "com.google.android.packageinstaller", "com.android.packageinstaller",
            "com.google.android.permissioncontroller", "com.android.permissioncontroller",
            "com.miui.securitycenter", "com.samsung.android.lool", "com.coloros.safecenter",
            "com.samsung.android.sm_cn", "com.huawei.systemmanager"
        )
    }
}
