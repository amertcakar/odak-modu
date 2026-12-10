package com.amertcakar.odak_modu

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import org.json.JSONArray
import org.json.JSONObject

object Notifs {
    private const val CH_INFO = "odak_info"
    private const val CH_MSG = "odak_msgs"
    private var nextId = 2000

    private fun nm(c: Context): NotificationManager {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CH_INFO) == null)
            nm.createNotificationChannel(NotificationChannel(CH_INFO, "Odak modu durumu", NotificationManager.IMPORTANCE_DEFAULT))
        if (nm.getNotificationChannel(CH_MSG) == null)
            nm.createNotificationChannel(NotificationChannel(CH_MSG, "Saklanan bildirimler", NotificationManager.IMPORTANCE_HIGH))
        return nm
    }

    private fun selfIntent(c: Context): PendingIntent {
        val i = Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return PendingIntent.getActivity(c, 0, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun appIntent(c: Context, pkg: String): PendingIntent {
        val i = c.packageManager.getLaunchIntentForPackage(pkg) ?: Intent(c, MainActivity::class.java)
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        return PendingIntent.getActivity(c, pkg.hashCode(), i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun safeNotify(c: Context, id: Int, n: Notification) {
        try { nm(c).notify(id, n) } catch (e: SecurityException) { }
    }

    fun info(c: Context, title: String, text: String) {
        val n = Notification.Builder(c, CH_INFO)
            .setSmallIcon(R.drawable.ic_stat_odak)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(selfIntent(c))
            .setAutoCancel(true)
            .build()
        safeNotify(c, 1, n)
    }

    /** Sadece bildirim modu: içerik görünür, yanıt düğmesi yok. */
    fun mirror(c: Context, pkg: String, title: String, text: String) {
        val l = Engine.label(c, pkg)
        val n = Notification.Builder(c, CH_MSG)
            .setSmallIcon(R.drawable.ic_stat_odak)
            .setContentTitle(if (title.isBlank()) l else "$l · $title")
            .setContentText(if (text.isBlank()) "Yeni bildirim" else text)
            .setSubText("Molada yanıtla")
            .setContentIntent(appIntent(c, pkg))
            .setAutoCancel(true)
            .build()
        safeNotify(c, nextId++, n)
    }

    /** Molada ya da oturum sonunda saklananları uygulama başına özetleyip verir. */
    fun deliver(c: Context, q: JSONArray) {
        val byPkg = linkedMapOf<String, MutableList<JSONObject>>()
        for (i in 0 until q.length()) {
            val o = q.optJSONObject(i) ?: continue
            byPkg.getOrPut(o.optString("pkg")) { mutableListOf() }.add(o)
        }
        for ((pkg, list) in byPkg) {
            val l = Engine.label(c, pkg)
            val style = Notification.InboxStyle()
            list.takeLast(7).forEach { o ->
                style.addLine(listOf(o.optString("title"), o.optString("text")).filter { it.isNotBlank() }.joinToString(": "))
            }
            val n = Notification.Builder(c, CH_MSG)
                .setSmallIcon(R.drawable.ic_stat_odak)
                .setContentTitle("$l · ${list.size} bildirim")
                .setContentText(list.last().optString("text"))
                .setStyle(style)
                .setContentIntent(appIntent(c, pkg))
                .setAutoCancel(true)
                .build()
            safeNotify(c, 3000 + (pkg.hashCode() and 0xffff), n)
        }
    }
}
