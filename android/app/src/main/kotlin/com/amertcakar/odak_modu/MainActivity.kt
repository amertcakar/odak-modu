package com.amertcakar.odak_modu

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "odak/native").setMethodCallHandler { call, result ->
            try { handle(call, result) } catch (e: Exception) { result.error("ERR", e.message, null) }
        }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val c = applicationContext
        when (call.method) {
            "loadCfg" -> result.success(Engine.prefs(c).getString("cfg", null))
            "saveCfg" -> {
                Engine.prefs(c).edit().putString("cfg", (call.arguments as? String) ?: "{}").apply()
                result.success(null)
            }
            "apps" -> loadApps(result)
            "start" -> {
                if (Engine.session(c) != null) { result.success(false); return }
                Engine.start(c, JSONObject((call.arguments as? String) ?: "{}"))
                result.success(true)
            }
            "end" -> { Engine.finish(c, false); result.success(true) }
            "useBreak" -> result.success(Engine.useBreak(c))
            "endBreak" -> { Engine.endBreak(c); result.success(true) }
            "state" -> result.success(Engine.state(c))
            "open" -> result.success(openPkg((call.arguments as? String) ?: ""))
            "perms" -> result.success(perms())
            "openPerm" -> { openPerm((call.arguments as? String) ?: ""); result.success(true) }
            else -> result.notImplemented()
        }
    }

    private fun loadApps(result: MethodChannel.Result) {
        Thread {
            val pm = packageManager
            val i = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            val pkgs = pm.queryIntentActivities(i, 0).map { it.activityInfo.packageName }.distinct()
                .filter { it != packageName }
            val out = pkgs.mapNotNull { pkg ->
                try {
                    val ai = pm.getApplicationInfo(pkg, 0)
                    mapOf<String, Any?>(
                        "pkg" to pkg,
                        "label" to pm.getApplicationLabel(ai).toString(),
                        "icon" to iconBytes(pm.getApplicationIcon(ai)),
                        "phone" to Engine.isPhone(applicationContext, pkg)
                    )
                } catch (e: Exception) { null }
            }.sortedBy { (it["label"] as String).lowercase() }
            runOnUiThread { result.success(out) }
        }.start()
    }

    private fun iconBytes(d: Drawable): ByteArray? = try {
        val b = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
        val cv = Canvas(b)
        d.setBounds(0, 0, 96, 96)
        d.draw(cv)
        val os = ByteArrayOutputStream()
        b.compress(Bitmap.CompressFormat.PNG, 100, os)
        os.toByteArray()
    } catch (e: Exception) { null }

    private fun openPkg(pkg: String): Boolean {
        val c = applicationContext
        val s = Engine.tick(c)
        if (s != null && Engine.shouldBlock(c, s, pkg)) return false
        if (pkg.isBlank()) return false
        val i = packageManager.getLaunchIntentForPackage(pkg) ?: return false
        return try { startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true } catch (e: Exception) { false }
    }

    private fun perms(): Map<String, Boolean> {
        val acc = (Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: "")
            .contains("$packageName/")
        val nl = (Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: "")
            .contains("$packageName/")
        val post = Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        val bat = (getSystemService(POWER_SERVICE) as PowerManager).isIgnoringBatteryOptimizations(packageName)
        val home = packageManager.resolveActivity(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), PackageManager.MATCH_DEFAULT_ONLY
        )?.activityInfo?.packageName == packageName
        return mapOf("acc" to acc, "notif" to nl, "post" to post, "battery" to bat, "home" to home)
    }

    private fun openPerm(n: String) {
        if (n == "post") {
            if (Build.VERSION.SDK_INT >= 33) requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
            return
        }
        val i = when (n) {
            "acc" -> Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
            "notif" -> Intent("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS")
            "battery" -> Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))
            "home" -> Intent(Settings.ACTION_HOME_SETTINGS)
            else -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
        }
        try {
            startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }
}
