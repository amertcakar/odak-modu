package com.amertcakar.odak_modu

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class OdakNotificationService : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        sbn ?: return
        val c = applicationContext
        val p = sbn.packageName ?: return
        if (p == packageName) return
        val n = sbn.notification ?: return
        val isCall = n.category == Notification.CATEGORY_CALL
        if (isCall) Engine.callPkgs.add(p)

        val s = Engine.tick(c) ?: return
        if (!Engine.notifLocked(s, p)) return
        if (isCall && s.optBoolean("calls", true)) return
        if (sbn.isOngoing) return

        if ((n.flags and Notification.FLAG_GROUP_SUMMARY) != 0) {
            cancelNotification(sbn.key)
            return
        }
        val ex = n.extras
        val title = ex?.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val text = (ex?.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: ex?.getCharSequence(Notification.EXTRA_TEXT))?.toString() ?: ""
        cancelNotification(sbn.key)

        if (s.optString("mode") == "notif") {
            Notifs.mirror(c, p, title, text)
            Engine.bump(c, s, "mirrored")
        } else {
            Engine.enqueue(c, p, title, if (isCall) "Cevapsız arama" else text)
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        sbn ?: return
        if (sbn.notification?.category == Notification.CATEGORY_CALL) Engine.callPkgs.remove(sbn.packageName)
    }
}
