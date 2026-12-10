package com.amertcakar.odak_modu

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import org.json.JSONObject

/**
 * Yalnızca otomatik testler için. Sadece debug manifestinde kayıtlı olduğundan
 * yayınlanan (release) APK'da bu alıcıya hiçbir şey ulaşamaz.
 */
class TestReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        val ctx = c.applicationContext
        try {
            when (i.action) {
                "odak.T_START" -> {
                    Engine.finish(ctx, false)
                    Engine.start(ctx, JSONObject(i.getStringExtra("cfg") ?: "{}"))
                }
                "odak.T_END" -> Engine.finish(ctx, false)
                "odak.T_BREAK" -> {
                    Engine.session(ctx)?.let { s ->
                        s.put("usedBreaks", s.optInt("usedBreaks") - 1)
                        Engine.save(ctx, s)
                    }
                    Engine.useBreak(ctx)
                }
                "odak.T_ENDBREAK" -> Engine.endBreak(ctx)
                "odak.T_ADV" -> Engine.session(ctx)?.let { s ->
                    s.put("vt", s.optLong("vt") + i.getLongExtra("ms", 0L))
                    Engine.save(ctx, s)
                }
                "odak.T_NOTIF" -> {
                    val n = i.getIntExtra("n", 1)
                    val r = mutableMapOf<String, Int>()
                    for (k in 0 until n) {
                        val res = OdakNotificationService.process(
                            ctx, i.getStringExtra("pkg") ?: "com.android.shell", "Baslik $k", "metin $k",
                            isCall = i.getBooleanExtra("call", false), ongoing = i.getBooleanExtra("ongoing", false),
                            groupSummary = false
                        )
                        r[res.name] = (r[res.name] ?: 0) + 1
                    }
                    Log.i("ODAKTEST", "NOTIF " + r)
                }
                "odak.T_RESET" -> {
                    Engine.save(ctx, null)
                    Engine.prefs(ctx).edit().clear().apply()
                }
            }
            val st = JSONObject(Engine.state(ctx))
            st.put("callPkgs", Engine.callPkgs.joinToString(","))
            Log.i("ODAKTEST", st.toString())
        } catch (e: Exception) {
            Log.e("ODAKTEST", "ERR " + e)
        }
    }
}
