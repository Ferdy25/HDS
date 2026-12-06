package com.hds.app.hds

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.provider.Settings
import android.telecom.TelecomManager
import android.view.accessibility.AccessibilityManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

internal object FocusLockPrefs {
    const val NAME = "hds_focus_lock_v2"
    const val CONSENT = "consent"
    const val SELECTED = "selected_packages"
    const val SESSION = "session_id"
    const val DEADLINE = "deadline"
    const val BREAK = "break_until"
    const val ALLOW_BREAK = "allow_break"
    const val BREAK_REQUEST_ID = "break_request_id"
    const val BREAK_REQUEST_AT = "break_request_at"
    fun get(context: Context) = context.getSharedPreferences(NAME, Context.MODE_PRIVATE)
}

@Suppress("DEPRECATION")
internal fun protectedPackages(context: Context): Set<String> {
    val homes = context.packageManager.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME), 0)
        .map { it.activityInfo.packageName }.toMutableSet()
    homes.add(context.packageName)
    homes.add("com.android.settings")
    homes.add("com.android.systemui")
    homes.add("com.android.phone")
    homes.add("com.android.emergency")
    homes.add("com.android.permissioncontroller")
    homes.add("com.google.android.permissioncontroller")
    homes.add("com.android.packageinstaller")
    homes.add("com.google.android.packageinstaller")
    homes.add("com.google.android.apps.safetyhub")
    val dialer = (context.getSystemService(Context.TELECOM_SERVICE) as? TelecomManager)?.defaultDialerPackage
    if (dialer != null) homes.add(dialer)
    return homes
}

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.hds.app.hds/focus_lock").setMethodCallHandler { call, result ->
            try {
                val prefs = FocusLockPrefs.get(this)
                when (call.method) {
                    "hasConsent" -> result.success(prefs.getBoolean(FocusLockPrefs.CONSENT,false))
                    "acceptConsent" -> {
                        check(prefs.edit().putBoolean(FocusLockPrefs.CONSENT,true).commit())
                        result.success(null)
                    }
                    "getApps" -> {
                        check(prefs.getBoolean(FocusLockPrefs.CONSENT,false))
                        result.success(getApps())
                    }
                    "getSelected" -> {
                        val eligible = eligibleApps().map { it.activityInfo.packageName }.toSet()
                        result.success((prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet()) ?: emptySet()).intersect(eligible).toList())
                    }
                    "setSelected" -> {
                        check(prefs.getBoolean(FocusLockPrefs.CONSENT,false))
                        val requested = call.argument<List<String>>("packages") ?: emptyList()
                        val eligible = eligibleApps().map { it.activityInfo.packageName }.toSet()
                        result.success(prefs.edit().putStringSet(FocusLockPrefs.SELECTED,requested.toSet().intersect(eligible)).commit())
                    }
                    "isServiceEnabled" -> result.success(serviceEnabled())
                    "openAccessibilitySettings" -> {
                        check(prefs.getBoolean(FocusLockPrefs.CONSENT,false))
                        startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                        result.success(null)
                    }
                    "takeBreakRequest" -> {
                        val id = prefs.getString(FocusLockPrefs.BREAK_REQUEST_ID, "") ?: ""
                        val at = prefs.getLong(FocusLockPrefs.BREAK_REQUEST_AT, 0L)
                        prefs.edit().remove(FocusLockPrefs.BREAK_REQUEST_ID).remove(FocusLockPrefs.BREAK_REQUEST_AT).commit()
                        result.success(if (id.isEmpty()) null else mapOf("sessionId" to id, "at" to at))
                    }
                    "setSession" -> {
                        val deadline = call.argument<Number>("deadline")?.toLong() ?: 0L
                        val breakUntil = call.argument<Number>("breakUntil")?.toLong() ?: 0L
                        val id = call.argument<String>("sessionId") ?: ""
                        val optedIn = prefs.getBoolean(FocusLockPrefs.CONSENT,false) && id.isNotEmpty() && deadline > System.currentTimeMillis()
                        result.success(prefs.edit().putString(FocusLockPrefs.SESSION,if(optedIn) id else "")
                            .putLong(FocusLockPrefs.DEADLINE,if(optedIn) deadline else 0L)
                            .putLong(FocusLockPrefs.BREAK,if(optedIn) breakUntil.coerceIn(0L,deadline) else 0L)
                            .putBoolean(FocusLockPrefs.ALLOW_BREAK,optedIn && call.argument<Boolean>("allowBreak") == true).commit())
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) { result.error("FOCUS_LOCK_ERROR",error.message,null) }
        }
    }
    private fun serviceEnabled(): Boolean {
        val manager = getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager
        val component = ComponentName(this,FocusLockService::class.java)
        return manager.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK).any {
            val info = it.resolveInfo.serviceInfo
            ComponentName(info.packageName,info.name) == component
        }
    }
    @Suppress("DEPRECATION")
    private fun eligibleApps(): List<android.content.pm.ResolveInfo> {
        val protectedSet = protectedPackages(this)
        return packageManager.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER),0)
            .filter { val app = it.activityInfo.applicationInfo; app.packageName !in protectedSet }
            .distinctBy { it.activityInfo.packageName }
    }
    private fun getApps(): List<Map<String,Any>> = eligibleApps().map { info ->
        val drawable = info.loadIcon(packageManager)
        val bitmap = Bitmap.createBitmap(72,72,Bitmap.Config.ARGB_8888)
        drawable.setBounds(0,0,72,72)
        drawable.draw(Canvas(bitmap))
        val output = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG,100,output)
        bitmap.recycle()
        mapOf("packageName" to info.activityInfo.packageName,"label" to info.loadLabel(packageManager).toString(),"icon" to output.toByteArray())
    }.sortedBy { it["label"].toString().lowercase() }
}