package com.amertcakar.odak_modu

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class OdakNotificationService : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        sbn ?: return
        val n = sbn.notification ?: return
        val ex = n.extras
        val title = ex?.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val text = (ex?.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: ex?.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: ""
        val r = process(
            applicationContext, sbn.packageName ?: return, title, text,
            isCall = n.category == Notification.CATEGORY_CALL,
            ongoing = sbn.isOngoing,
            groupSummary = (n.flags and Notification.FLAG_GROUP_SUMMARY) != 0
        )
        if (r != Result.PASS) {
            try { cancelNotification(sbn.key) } catch (e: Exception) { }
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        sbn ?: return
        if (sbn.notification?.category == Notification.CATEGORY_CALL) Engine.callPkgs.remove(sbn.packageName)
    }

    enum class Result { PASS, DROP, QUEUED, MIRRORED }

    companion object {
        /** Bir bildirimin ne olacağına karar verir (testlerden de çağrılır). PASS dışındakiler kaldırılır. */
        fun process(
            c: Context, p: String, title: String, text: String,
            isCall: Boolean, ongoing: Boolean, groupSummary: Boolean
        ): Result {
            if (p == c.packageName) return Result.PASS
            if (isCall) Engine.callPkgs.add(p)
            val s = Engine.tick(c) ?: return Result.PASS
            if (!Engine.notifLocked(s, p)) return Result.PASS
            if (isCall && s.optBoolean("calls", true)) return Result.PASS
            if (ongoing) return Result.PASS
            if (groupSummary) return Result.DROP
            return if (s.optString("mode") == "notif") {
                Notifs.mirror(c, p, title, text)
                Engine.bump(c, s, "mirrored")
                Result.MIRRORED
            } else {
                Engine.enqueue(c, p, title, if (isCall) "Cevapsız arama" else text)
                Result.QUEUED
            }
        }
    }
}
