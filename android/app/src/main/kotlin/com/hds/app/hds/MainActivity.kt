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
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import org.json.JSONArray
import org.json.JSONObject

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
    const val BANNER_TITLE = "banner_title"
    const val BANNER_DEADLINE = "banner_deadline"
    const val BANNER_BREAK = "banner_break"
    const val BANNER_OPEN = "banner_open"
    const val AUTO_HIGH = "auto_high_windows"
    const val AUTO_SUPPRESSED = "auto_high_suppressed"
    const val AUTO_COMPLETED = "auto_high_completed"
    const val STANDALONE_START = "standalone_lock_start"
    const val STANDALONE_END = "standalone_lock_end"
    const val OWNER = "workspace_owner"
    const val LEASE = "workspace_lease"
    private const val IMPORTED = "workspace_guest_imported"
    private const val NONE = "none"
    fun get(context: Context) = context.getSharedPreferences(NAME, Context.MODE_PRIVATE)
    private fun valid(owner: String) = owner == "guest" || owner == NONE ||
        owner.matches(Regex("account_[0-9a-f]{2,192}"))
    private fun archive(context: Context, owner: String) =
        context.getSharedPreferences("hds_focus_workspace_$owner", Context.MODE_PRIVATE)
    private fun write(editor: android.content.SharedPreferences.Editor, values: Map<String, *>) {
        for ((key, value) in values) when (value) {
            is String -> editor.putString(key, value)
            is Boolean -> editor.putBoolean(key, value)
            is Int -> editor.putInt(key, value)
            is Long -> editor.putLong(key, value)
            is Float -> editor.putFloat(key, value)
            is Set<*> -> editor.putStringSet(key, value.filterIsInstance<String>().toSet())
        }
    }
    private val transient = setOf(OWNER, LEASE, SESSION, DEADLINE, BREAK, ALLOW_BREAK,
        BREAK_REQUEST_ID, BREAK_REQUEST_AT, BANNER_TITLE, BANNER_DEADLINE,
        BANNER_BREAK, BANNER_OPEN, AUTO_HIGH, AUTO_SUPPRESSED, InterventionPrefs.WINDOWS, InterventionPrefs.ACTIVE)
    fun select(context: Context, requested: String?, lease: String) {
        val next = requested ?: NONE
        check(valid(next) && lease.isNotEmpty())
        val active = get(context)
        // Pre-V9.2B local data was the Guest workspace.
        val previous = active.getString(OWNER, "guest") ?: "guest"
        check(valid(previous))
        if (previous != NONE) {
            val saved = archive(context, previous).edit().clear()
            write(saved, active.all.filterKeys { it !in transient })
            check(saved.commit())
        }
        val values = if (next == NONE) emptyMap<String, Any?>() else
            archive(context, next).all.filterKeys { it !in transient }
        val editor = active.edit().clear()
        write(editor, values)
        editor.putString(OWNER, next).putString(LEASE, lease)
        check(editor.commit())
    }
    fun importGuest(context: Context) {
        val active = get(context)
        check(active.getString(OWNER, NONE)?.startsWith("account_") == true)
        if (active.getBoolean(IMPORTED, false)) return
        val allowed = setOf(CONSENT, SELECTED, InterventionPrefs.QUIET,
            InterventionPrefs.QUIET_START, InterventionPrefs.QUIET_END,
            InterventionPrefs.EVENTS, InterventionPrefs.STATE, InterventionPrefs.DAY,
            InterventionPrefs.COUNT, InterventionPrefs.GLOBAL)
        check(active.all.keys.none { it in allowed })
        val editor = active.edit()
        write(editor, archive(context, "guest").all.filterKeys { it in allowed })
        editor.putBoolean(IMPORTED, true)
        check(editor.commit())
    }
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

// In-process UI visibility: suppress the external focus banner over HDS.
internal object HdsFocusBannerVisibility {
    var visible: Boolean = false
        private set
    var onChanged: (() -> Unit)? = null
    fun updateVisibility(value: Boolean) {
        if (visible == value) return
        visible = value
        onChanged?.invoke()
    }
}

class MainActivity : FlutterActivity() {
    override fun onStart() {
        super.onStart()
        FocusPopup.enter(this)
    }

    override fun onStop() {
        voiceInput?.background()
        super.onStop()
        if (!isChangingConfigurations) FocusPopup.leave(this)
    }

    override fun onResume() {
        super.onResume()
        HdsFocusBannerVisibility.updateVisibility(true)
    }

    override fun onPause() {
        HdsFocusBannerVisibility.updateVisibility(false)
        super.onPause()
    }

    private var audio: MediaPlayer? = null
    private val audioHandler = Handler(Looper.getMainLooper())
    private fun stopAudio() {
        audioHandler.removeCallbacksAndMessages(null)
        audio?.release(); audio=null
    }
    private fun startAudio(mode:String,deadline:Long) {
        stopAudio()
        if(deadline<=System.currentTimeMillis())return
        val resource=when(mode){"Rain"->R.raw.hds_rain;"Brown Noise"->R.raw.hds_brown;"Focus Ambient"->R.raw.hds_ambient;else->return}
        audio=MediaPlayer.create(this,resource)?.apply{isLooping=true;setVolume(.35f,.35f);start()}
        audioHandler.postDelayed({stopAudio()},(deadline-System.currentTimeMillis()).coerceAtLeast(1L))
    }
    private var voiceInput: JournalVoice? = null

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (voiceInput?.permission(requestCode, grantResults) != true) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    private var journalInput: JournalInput? = null

    @Deprecated("Delegates other activity results to Flutter")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (journalInput?.receive(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun onDestroy() {
        voiceInput?.dispose()
        voiceInput = null
        journalInput?.dispose()
        journalInput = null
        stopAudio()
        super.onDestroy()
    }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        voiceInput = JournalVoice(this, engine.dartExecutor.binaryMessenger)
        journalInput = JournalInput(this, engine.dartExecutor.binaryMessenger)
        JournalPoster.install(this, engine.dartExecutor.binaryMessenger)
        ScreenTime.install(this, engine.dartExecutor.binaryMessenger)
        JournalHandwriting.install(applicationContext, engine.dartExecutor.binaryMessenger)
        android.util.Log.i("HDSFocus", "HDS native channel version 7 registered")
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.hds.app.hds/focus_lock").setMethodCallHandler { call, result ->
            try {
                val prefs = FocusLockPrefs.get(this)
                if (call.method == "selectWorkspace") {
                    stopAudio()
                    // Remove only visible habit reminders from the previous workspace.
                    // Dart drains its reminder queue and cancels pending habit reminders.
                    val notifications = getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                    notifications.activeNotifications
                        .filter { it.notification.channelId == "hds_habit_reminders" }
                        .forEach { notifications.cancel(it.tag, it.id) }
                    FocusPopup.hide(this)
                    FocusLockPrefs.select(this, call.argument<String>("owner"),
                        call.argument<String>("lease") ?: error("Missing workspace lease"))
                    result.success(null)
                    return@setMethodCallHandler
                }
                if (call.method != "nativeVersion") {
                    val lease = call.argument<String>("workspaceLease")
                    check(lease != null && lease == prefs.getString(FocusLockPrefs.LEASE, null)
                        && prefs.getString(FocusLockPrefs.OWNER, "none") != "none") {
                        "Inactive workspace"
                    }
                }
                when (call.method) {
                    "nativeVersion" -> result.success(7)
                    "importGuestSettings" -> {
                        FocusLockPrefs.importGuest(this)
                        result.success(null)
                    }
                    "usageAllowed" -> result.success(hdsUsageAllowed(this))
                    "usageSettings" -> {
                        check(prefs.getBoolean(FocusLockPrefs.CONSENT,false))
                        startActivity(android.content.Intent(android.provider.Settings.ACTION_USAGE_ACCESS_SETTINGS))
                        result.success(true)
                    }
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
                    "openNotificationSettings" -> {
                        startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                        result.success(null)
                    }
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
                    "focusAudio" -> {
                        startAudio(call.argument<String>("mode")?:"None",call.argument<Number>("deadline")?.toLong()?:0L)
                        result.success(null)
                    }
                    "setAutoHighWindows" -> {
                        val rows = JSONArray()
                        val items = call.argument<List<Map<String, Any>>>("windows") ?: emptyList()
                        for (item in items) rows.put(JSONObject(item))
                        val value = rows.toString()
                        if (prefs.getString(FocusLockPrefs.AUTO_HIGH,"[]") != value)
                            check(prefs.edit().putString(FocusLockPrefs.AUTO_HIGH,value).commit())
                        result.success(null)
                    }
                    "getAutoHighCompleted" -> {
                        val rows = JSONArray(prefs.getString(FocusLockPrefs.AUTO_COMPLETED,"[]"))
                        result.success((0 until rows.length()).mapNotNull { rows.optJSONObject(it) }.map { row ->
                            mapOf("id" to row.optString("id"), "start" to row.optLong("start"), "end" to row.optLong("end"))
                        })
                    }
                    "ackAutoHighCompleted" -> {
                        val ids = (call.argument<List<String>>("ids") ?: emptyList()).toSet()
                        val rows = JSONArray(prefs.getString(FocusLockPrefs.AUTO_COMPLETED,"[]"))
                        val keep = JSONArray()
                        for (i in 0 until rows.length()) {
                            val row = rows.optJSONObject(i) ?: continue
                            if (row.optString("id") !in ids) keep.put(row)
                        }
                        check(prefs.edit().putString(FocusLockPrefs.AUTO_COMPLETED,keep.toString()).commit())
                        result.success(null)
                    }
                    "getStandaloneLock" -> result.success(mapOf(
                        "start" to prefs.getLong(FocusLockPrefs.STANDALONE_START,0L),
                        "end" to prefs.getLong(FocusLockPrefs.STANDALONE_END,0L)))
                    "setStandaloneLock" -> {
                        val start = call.argument<Number>("start")?.toLong() ?: 0L
                        val end = call.argument<Number>("end")?.toLong() ?: 0L
                        if (start != 0L) {
                            check(prefs.getBoolean(FocusLockPrefs.CONSENT,false) && serviceEnabled())
                            check(!(prefs.getStringSet(FocusLockPrefs.SELECTED, emptySet()) ?: emptySet()).isEmpty())
                            check(end == 0L || (end > start && end > System.currentTimeMillis()))
                        }
                        check(prefs.edit().putLong(FocusLockPrefs.STANDALONE_START,start)
                            .putLong(FocusLockPrefs.STANDALONE_END,if (start == 0L) 0L else end).commit())
                        result.success(null)
                    }
                    "setInterventionWindows" -> {
                        val items=call.argument<List<Map<String,Any>>>("windows")?:emptyList()
                        val rows=JSONArray()
                        for(item in items) rows.put(JSONObject(item))
                        val value=rows.toString()
                        val active=call.argument<Number>("activeUntil")?.toLong()?:0L
                        if(prefs.getString(InterventionPrefs.WINDOWS,"[]")!=value||prefs.getLong(InterventionPrefs.ACTIVE,0L)!=active)
                            check(prefs.edit().putString(InterventionPrefs.WINDOWS,value).putLong(InterventionPrefs.ACTIVE,active).commit())
                        result.success(null)
                    }
                    "getQuietHours" -> result.success(mapOf("enabled" to prefs.getBoolean(InterventionPrefs.QUIET,false),
                        "start" to prefs.getInt(InterventionPrefs.QUIET_START,1320),"end" to prefs.getInt(InterventionPrefs.QUIET_END,420)))
                    "setQuietHours" -> {
                        val a=call.argument<Number>("start")?.toInt()?:1320
                        val b=call.argument<Number>("end")?.toInt()?:420
                        check(a in 0..1439 && b in 0..1439)
                        check(prefs.edit().putBoolean(InterventionPrefs.QUIET,call.argument<Boolean>("enabled")==true)
                            .putInt(InterventionPrefs.QUIET_START,a).putInt(InterventionPrefs.QUIET_END,b).commit())
                        result.success(null)
                    }
                    "getInterventionEvents" -> {
                        val rows=InterventionPrefs.events(prefs)
                        result.success((0 until rows.length()).mapNotNull{rows.optJSONObject(it)}.map{e->
                            mapOf("id" to e.optString("id"),"habitId" to e.optString("habitId"),"occurrenceId" to e.optString("occurrenceId"),
                                "type" to e.optString("type"),"at" to e.optLong("at"),"packageName" to e.optString("packageName"))
                        })
                    }
                    "ackInterventionEvents" -> {
                        val ids=(call.argument<List<String>>("ids")?:emptyList()).toSet()
                        val rows=InterventionPrefs.events(prefs);val remaining=JSONArray()
                        for(i in 0 until rows.length()){val e=rows.optJSONObject(i)?:continue;if(e.optString("id") !in ids)remaining.put(e)}
                        check(prefs.edit().putString(InterventionPrefs.EVENTS,remaining.toString()).commit())
                        result.success(null)
                    }
                    "focusBannerReady" -> result.success(FocusPopup.ready(this))
                    "focusBannerSettings" -> {
                        if (!FocusPopup.ready(this)) {
                            val screen = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, android.net.Uri.parse("package:$packageName"))
                            startActivity(screen)
                        }
                        result.success(null)
                    }
                    "setFocusBanner" -> {
                        val end = call.argument<Number>("deadline")?.toLong() ?: 0L
                        val allowed = end > System.currentTimeMillis()
                        val title = if (allowed) call.argument<String>("title") ?: "Focus Session" else ""
                        val breakUntil = if (allowed) call.argument<Number>("breakUntil")?.toLong() ?: 0L else 0L
                        val effectiveEnd = if (allowed) end else 0L
                        if (prefs.getLong(FocusLockPrefs.BANNER_DEADLINE,0L) != effectiveEnd ||
                            prefs.getString(FocusLockPrefs.BANNER_TITLE,"") != title ||
                            prefs.getLong(FocusLockPrefs.BANNER_BREAK,0L) != breakUntil)
                            check(prefs.edit().putLong(FocusLockPrefs.BANNER_DEADLINE,effectiveEnd)
                                .putString(FocusLockPrefs.BANNER_TITLE,title).putLong(FocusLockPrefs.BANNER_BREAK,breakUntil).commit())
                        FocusPopup.update(this)
                        result.success(null)
                    }
                    "takeBannerOpen" -> {
                        val open = prefs.getBoolean(FocusLockPrefs.BANNER_OPEN,false)
                        if (open) prefs.edit().remove(FocusLockPrefs.BANNER_OPEN).commit()
                        result.success(open)
                    }
                    "setSession" -> {
                        val deadline = call.argument<Number>("deadline")?.toLong() ?: 0L
                        val breakUntil = call.argument<Number>("breakUntil")?.toLong() ?: 0L
                        val id = call.argument<String>("sessionId") ?: ""
                        val optedIn = prefs.getBoolean(FocusLockPrefs.CONSENT,false) && id.isNotEmpty() && deadline > System.currentTimeMillis()
                        val previousId = prefs.getString(FocusLockPrefs.SESSION,"") ?: ""
                        val editor = prefs.edit()
                        if (!optedIn && previousId.isNotEmpty())
                            editor.putString(FocusLockPrefs.AUTO_SUPPRESSED,previousId)
                        result.success(editor.putString(FocusLockPrefs.SESSION,if(optedIn) id else "")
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