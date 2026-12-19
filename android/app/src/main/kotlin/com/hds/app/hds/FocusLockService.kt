package com.hds.app.hds

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import org.json.JSONArray
import org.json.JSONObject
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.accessibility.AccessibilityEvent
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.util.Locale

/** Observes window package changes only. Never retrieves window contents. */
class FocusLockService : AccessibilityService() {
    private val handler = Handler(Looper.getMainLooper())
    private lateinit var prefs: SharedPreferences
    private lateinit var wm: WindowManager
    private var foreground: String? = null
    private var overlay: View? = null
    private var navigatingUntil = 0L
    private fun leaveBlockedApp(toFocus: Boolean) {
        if (android.os.SystemClock.uptimeMillis() < navigatingUntil) return
        navigatingUntil = android.os.SystemClock.uptimeMillis() + 650L
        // Keep covering the target until Android confirms a real transition.
        // Do not expose the previous activity while Home is being drawn.
        if (toFocus) {
            prefs.edit().putBoolean(FocusLockPrefs.BANNER_OPEN,true).apply()
            try {
                startActivity(Intent(this,MainActivity::class.java).addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
            } catch (_: Exception) {
                performGlobalAction(GLOBAL_ACTION_HOME)
            }
        } else {
            performGlobalAction(GLOBAL_ACTION_HOME)
        }
        handler.postDelayed({ restartTicker() },700L)
    }
    private fun temporaryWindow(pkg:String, name:String): Boolean {
        val lower = name.lowercase(Locale.ROOT)
        if (lower.contains("screenshot") || lower.contains("screencapture") ||
            lower.contains("screenrecorder") || lower.contains("inputmethod") ||
            lower.contains("headsup") || lower.contains("notificationstack") ||
            lower.endsWith(".toast")) return true
        if (pkg == "com.android.systemui" && overlay != null) {
            return !(lower.contains("keyguard") || lower.contains("recents") ||
                lower.contains("globalactions") || lower.contains("permission") ||
                lower.contains("emergency") || lower.contains("bouncer"))
        }
        return false
    }
    private var banner: LinearLayout? = null
    private var bannerTitle: TextView? = null
    private var bannerTimer: TextView? = null
    private var bannerCollapsed = false
    private var homes = emptySet<String>()
    private var countdown: TextView? = null
    private var overlayPackage: String? = null
    private var protectedSet = emptySet<String>()
    private var intervention: InterventionController? = null
    // Schedule separately from UI updates. Repeated window events must not
    // postpone enforcement when the user stays in an already open app.
    private var armedAt = 0L
    private val boundary = Runnable {
        armedAt = 0L
        restartTicker()
    }
    private fun scheduleBoundary() {
        val now = System.currentTimeMillis()
        var next = Long.MAX_VALUE
        fun consider(at: Long) {
            if (at > now && at < next) next = at
        }
        if (permitted()) {
            val rows = try { JSONArray(prefs.getString(FocusLockPrefs.AUTO_HIGH,"[]")) } catch (_:Exception) { JSONArray() }
            for (i in 0 until rows.length()) {
                val row = rows.optJSONObject(i) ?: continue
                consider(row.optLong("start"))
                consider(row.optLong("end"))
            }
            consider(sessionEnd())
            consider(prefs.getLong(FocusLockPrefs.BREAK,0L))
            consider(prefs.getLong(FocusLockPrefs.STANDALONE_START,0L))
            consider(prefs.getLong(FocusLockPrefs.STANDALONE_END,0L))
        }
        if (next == armedAt) return
        handler.removeCallbacks(boundary)
        armedAt = next
        if (next != Long.MAX_VALUE) handler.postDelayed(boundary, (next - System.currentTimeMillis()).coerceAtLeast(0L))
    }
    private val tick = object : Runnable {
        override fun run() {
            scheduleBoundary()
            observeAutoHigh()
            reconcile()
            reconcileBanner()
            handler.removeCallbacks(this)
            if (deadline() > System.currentTimeMillis() || bannerDeadline() > System.currentTimeMillis()) handler.postDelayed(this,500L)
            else if (prefs.getString(InterventionPrefs.WINDOWS,"[]") != "[]" ||
                prefs.getString(FocusLockPrefs.AUTO_HIGH,"[]") != "[]" ||
                prefs.getLong(FocusLockPrefs.STANDALONE_START,0L) > 0L) handler.postDelayed(this,1000L)
        }
    }
    private var observedLease: String? = null
    private var observedHigh: JSONObject? = null
    private val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, _ ->
        val lease = prefs.getString(FocusLockPrefs.LEASE, null)
        if (lease != observedLease) {
            observedLease = lease
            observedHigh = null
            bannerCollapsed = false
            hideOverlay()
            hideBanner()
            intervention?.hide()
            intervention = InterventionController(this,prefs,wm,protectedSet)
        }
        restartTicker()
    }
    override fun onServiceConnected() {
        super.onServiceConnected()
        if (::prefs.isInitialized) prefs.unregisterOnSharedPreferenceChangeListener(listener)
        prefs = FocusLockPrefs.get(this)
        observedLease = prefs.getString(FocusLockPrefs.LEASE, null)
        wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        protectedSet = protectedPackages(this)
        homes = packageManager.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME),0)
            .map { it.activityInfo.packageName }.toSet()
        intervention?.hide()
        intervention = InterventionController(this,prefs,wm,protectedSet)
        prefs.registerOnSharedPreferenceChangeListener(listener)
        HdsFocusBannerVisibility.onChanged = {
            if (HdsFocusBannerVisibility.visible) { foreground = packageName; hideOverlay(); hideBanner() }
            else restartTicker()
        }
        restartTicker()
    }
    private fun permitted(): Boolean = ::prefs.isInitialized &&
        prefs.getBoolean(FocusLockPrefs.CONSENT,false)
    private fun sessionEnd(): Long = if (permitted() &&
        !prefs.getString(FocusLockPrefs.SESSION,"").isNullOrEmpty())
        prefs.getLong(FocusLockPrefs.DEADLINE,0L) else 0L
    // A native schedule gives background enforcement without forcibly launching
    // an Activity. Flutter owns occurrence history and reconciles on resume.
    private fun autoWindow(now: Long): JSONObject? {
        if (!permitted() || (prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet()) ?: emptySet()).isEmpty()) return null
        if (sessionEnd() > now) return null
        val rows = try { JSONArray(prefs.getString(FocusLockPrefs.AUTO_HIGH,"[]")) } catch (_: Exception) { JSONArray() }
        val suppressed = prefs.getString(FocusLockPrefs.AUTO_SUPPRESSED,"")
        var best: JSONObject? = null
        for (i in 0 until rows.length()) {
            val row = rows.optJSONObject(i) ?: continue
            if (row.optString("id") == suppressed || row.optLong("start") > now || row.optLong("end") <= now) continue
            if (best == null || row.optLong("start") < best.optLong("start")) best = row
        }
        return best
    }
    private fun observeAutoHigh() {
        val now = System.currentTimeMillis()
        val current = autoWindow(now)
        val old = observedHigh
        if (old != null && old.optLong("end") <= now && permitted()) {
            // Credit only a window actually observed by this live service; a
            // killed/disabled service cannot invent a completed occurrence.
            val id = old.optString("id")
            val rows = try { JSONArray(prefs.getString(FocusLockPrefs.AUTO_HIGH,"[]")) } catch (_: Exception) { JSONArray() }
            val stillScheduled = (0 until rows.length()).any {
                val row = rows.optJSONObject(it)
                row != null && row.optString("id") == id && row.optLong("start") == old.optLong("start") &&
                    row.optLong("end") == old.optLong("end")
            }
            if (stillScheduled && id != prefs.getString(FocusLockPrefs.AUTO_SUPPRESSED,"") &&
                sessionEnd() <= now && !(prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet()) ?: emptySet()).isEmpty()) {
                val reports = try { JSONArray(prefs.getString(FocusLockPrefs.AUTO_COMPLETED,"[]")) } catch (_: Exception) { JSONArray() }
                if ((0 until reports.length()).none { reports.optJSONObject(it)?.optString("id") == id }) {
                    reports.put(JSONObject().put("id",id).put("start",old.optLong("start")).put("end",old.optLong("end")))
                    // Bound memory; the report contains only the occurrence identity and timestamps.
                    while (reports.length() > 400) reports.remove(0)
                    prefs.edit().putString(FocusLockPrefs.AUTO_COMPLETED,reports.toString()).commit()
                }
            }
        }
        observedHigh = current
    }
    private fun standaloneEnd(now: Long): Long {
        if (!permitted()) return 0L
        val start = prefs.getLong(FocusLockPrefs.STANDALONE_START,0L)
        val end = prefs.getLong(FocusLockPrefs.STANDALONE_END,0L)
        if (start <= 0L || start > now || (end != 0L && end <= now)) return 0L
        return if (end == 0L) Long.MAX_VALUE else end
    }
    private fun deadline(): Long {
        val now = System.currentTimeMillis()
        val explicit = if (now < prefs.getLong(FocusLockPrefs.BREAK,0L)) 0L else sessionEnd()
        return maxOf(explicit, standaloneEnd(now), autoWindow(now)?.optLong("end") ?: 0L)
    }
    private fun restartTicker() { handler.removeCallbacks(tick); handler.post(tick) }
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (!::prefs.isInitialized || event == null) return
        val pkg = event.packageName?.toString() ?: return
        // A restored task can regain input focus without another activity
        // transition. Only consult package metadata, never view content.
        if (event.eventType == AccessibilityEvent.TYPE_VIEW_FOCUSED) {
            if (pkg == foreground || HdsFocusBannerVisibility.visible ||
                !permitted() || !isEligible(pkg) ||
                prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet())?.contains(pkg) != true ||
                deadline() <= System.currentTimeMillis()) return
            foreground = pkg
            restartTicker()
            return
        }
        if (event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        // Heads-up notifications, toasts and the keyboard are not app switches.
        val window = event.className?.toString().orEmpty()
        if (temporaryWindow(pkg,window)) {
            if (overlay!=null) restartTicker()
            return
        }
        // Ignore only events emitted by the service's own blocking window.
        // Navigating to HDS itself always clears the overlay.
        if (pkg == packageName && !HdsFocusBannerVisibility.visible && window != MainActivity::class.java.name) return
        if (pkg == foreground && overlay != null && overlayPackage == pkg) return
        foreground = pkg
        restartTicker()
    }
    @Suppress("DEPRECATION")
    private fun isEligible(pkg: String): Boolean {
        if (pkg in protectedSet || pkg == packageName) return false
        return true // Only packages in the user-selected eligible list can reach this guard.
    }
    private fun reconcile() {
        val now = System.currentTimeMillis()
        val end = deadline()
        if (now >= end) {
            hideOverlay()
            intervention?.reconcile(foreground,false)
            return
        }
        intervention?.reconcile(null,true)
        val pkg = foreground
        val selected = prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet()) ?: emptySet()
        if (pkg == null || pkg !in selected || !isEligible(pkg)) {hideOverlay(); return}
        if (overlay == null || overlayPackage != pkg) showOverlay(pkg)
        val seconds = if (end == Long.MAX_VALUE) 0L else ((end - now + 999L) / 1000L).coerceAtLeast(0L)
        countdown?.text = if (end == Long.MAX_VALUE) "Until stopped" else String.format(Locale.US,"%02d:%02d:%02d",seconds/3600,seconds%3600/60,seconds%60)
    }
    private fun bannerDeadline(): Long {
        if (!permitted()) return 0L
        val stored = prefs.getLong(FocusLockPrefs.BANNER_DEADLINE,0L)
        return maxOf(stored,autoWindow(System.currentTimeMillis())?.optLong("end") ?: 0L)
    }
    private fun hideBanner() {
        banner?.let { if (::wm.isInitialized) try { wm.removeViewImmediate(it) } catch (_:Exception) {} }
        banner = null; bannerTitle = null; bannerTimer = null
    }
    private fun reconcileBanner() {
        val now = System.currentTimeMillis()
        val end = bannerDeadline()
        val pkg = foreground
        if (HdsFocusBannerVisibility.visible || now >= end || pkg == null || pkg == packageName ||
            (pkg in protectedSet && pkg !in homes) ||
            overlay != null || intervention?.visible == true) { hideBanner(); return }
        if (banner == null) {
            val root = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(15),dp(8),dp(15),dp(8))
                background = GradientDrawable().apply {
                    colors = intArrayOf(Color.rgb(70,47,32),Color.rgb(37,36,39))
                    cornerRadius = dp(19).toFloat()
                }
                elevation = dp(8).toFloat()
                isClickable = true
                contentDescription = "Return to Focus Session"
                setOnClickListener {
                    prefs.edit().putBoolean(FocusLockPrefs.BANNER_OPEN,true).commit()
                    hideBanner()
                    try {
                        startActivity(Intent(this@FocusLockService,MainActivity::class.java)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))
                    } catch (_:Exception) {}
                }
            }
            val indicator = TextView(this).apply {
                text = "•"; textSize = 20f; setTextColor(Color.rgb(255,174,85))
                setPadding(0,0,dp(10),0)
            }
            root.addView(indicator)
            val labels = LinearLayout(this).apply { orientation=LinearLayout.VERTICAL }
            val title = TextView(this).apply { textSize=12f; setTextColor(Color.WHITE); maxLines=1; ellipsize=android.text.TextUtils.TruncateAt.END }
            val timer = TextView(this).apply { textSize=18f; setTextColor(Color.rgb(255,174,85)); setTypeface(null,android.graphics.Typeface.BOLD) }
            labels.addView(title); labels.addView(timer)
            root.addView(labels,LinearLayout.LayoutParams(0,WindowManager.LayoutParams.WRAP_CONTENT,1f))
            val arrow = TextView(this).apply { text="⌃"; textSize=23f; gravity=Gravity.CENTER; minWidth=dp(44); minHeight=dp(44); contentDescription="Minimize focus timer"; setTextColor(Color.rgb(255,174,85)); setPadding(dp(10),0,0,0) }
            root.addView(arrow)
            val width = minOf(dp(290),resources.displayMetrics.widthPixels-dp(24)).coerceAtLeast(dp(120))
            val params = WindowManager.LayoutParams(width,WindowManager.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
                PixelFormat.TRANSLUCENT).apply { gravity=Gravity.TOP or Gravity.CENTER_HORIZONTAL; y=dp(12) }
            fun applyCollapsed(update: Boolean) {
                title.visibility = if (bannerCollapsed) View.GONE else View.VISIBLE
                indicator.visibility = if (bannerCollapsed) View.GONE else View.VISIBLE
                arrow.visibility = if (bannerCollapsed) View.GONE else View.VISIBLE
                root.contentDescription = if (bannerCollapsed) "Expand focus timer" else "Return to Focus Session"
                params.width = if (bannerCollapsed) WindowManager.LayoutParams.WRAP_CONTENT else width
                labels.layoutParams = LinearLayout.LayoutParams(if (bannerCollapsed) WindowManager.LayoutParams.WRAP_CONTENT else 0, WindowManager.LayoutParams.WRAP_CONTENT, if (bannerCollapsed) 0f else 1f)
                params.gravity = Gravity.TOP or (if (bannerCollapsed) Gravity.END else Gravity.CENTER_HORIZONTAL)
                params.x = if (bannerCollapsed) dp(10) else 0
                timer.textSize = if (bannerCollapsed) 14f else 18f
                if (update) {
                    try { wm.updateViewLayout(root,params) } catch (_:Exception) {}
                    root.scaleX = 0.94f
                    root.animate().scaleX(1f).setDuration(160L).start()
                }
            }
            root.accessibilityDelegate = object : View.AccessibilityDelegate() {
                override fun performAccessibilityAction(host: View, action: Int, args: android.os.Bundle?): Boolean {
                    if (bannerCollapsed && action == android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK) {
                        bannerCollapsed = false
                        applyCollapsed(true)
                        return true
                    }
                    return super.performAccessibilityAction(host, action, args)
                }
            }
            arrow.setOnClickListener { bannerCollapsed = true; applyCollapsed(true) }
            var downY = 0f
            root.setOnTouchListener { _, event ->
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN -> { downY = event.rawY; true }
                    MotionEvent.ACTION_UP -> {
                        val dy = event.rawY - downY
                        if (dy < -dp(18)) { bannerCollapsed = true; applyCollapsed(true) }
                        else if (dy > dp(18)) { bannerCollapsed = false; applyCollapsed(true) }
                        else if (bannerCollapsed) { bannerCollapsed = false; applyCollapsed(true) }
                        else root.performClick()
                        true
                    }
                    MotionEvent.ACTION_CANCEL -> true
                    else -> true
                }
            }
            applyCollapsed(false)
            try { wm.addView(root,params); banner=root; bannerTitle=title; bannerTimer=timer } catch (e:Exception) { android.util.Log.w("HDSFocus","Unable to attach banner",e); hideBanner(); return }
        }
        val pause = prefs.getLong(FocusLockPrefs.BANNER_BREAK,0L)
        val until = if (pause > now) pause else end
        val seconds = ((until-now+999L)/1000L).coerceAtLeast(0L)
        val title = autoWindow(now)?.optString("title","Focus Session") ?: prefs.getString(FocusLockPrefs.BANNER_TITLE,"Focus Session") ?: "Focus Session"
        bannerTitle?.text = if (pause > now) "Break · $title" else title
        bannerTimer?.text = if (seconds>=3600) String.format(Locale.US,"%02d:%02d:%02d",seconds/3600,seconds%3600/60,seconds%60)
            else String.format(Locale.US,"%02d:%02d",seconds/60,seconds%60)
    }
    private fun dp(n:Int):Int = (n * resources.displayMetrics.density).toInt()
    private fun showOverlay(pkg:String) {
        hideOverlay()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER
            setPadding(dp(24),dp(24),dp(24),dp(24)); setBackgroundColor(Color.rgb(20,21,23))
            isClickable = true
        }
        root.addView(TextView(this).apply {text="APP LOCK"; textSize=15f; gravity=Gravity.CENTER; setTextColor(Color.rgb(246,139,19))})
        val timer = TextView(this).apply {textSize=38f; gravity=Gravity.CENTER; setTextColor(Color.rgb(255,174,85)); setPadding(0,dp(20),0,dp(20))}
        root.addView(timer)
        root.addView(TextView(this).apply {text="This app is locked for the active session. Return to HDS to manage the session, or use Android Settings to disable App Lock.";textSize=17f;setTextColor(Color.WHITE);gravity=Gravity.CENTER;setPadding(0,0,0,dp(20))})
        if (prefs.getBoolean(FocusLockPrefs.ALLOW_BREAK,false) && standaloneEnd(System.currentTimeMillis()) == 0L && autoWindow(System.currentTimeMillis()) == null) {
            root.addView(Button(this).apply {text="Break options";setOnClickListener {
                prefs.edit().putString(FocusLockPrefs.BREAK_REQUEST_ID,prefs.getString(FocusLockPrefs.SESSION,""))
                    .putLong(FocusLockPrefs.BREAK_REQUEST_AT,System.currentTimeMillis()).commit()
                leaveBlockedApp(true)
            }})
        }
        root.addView(Button(this).apply {text="Go Home";setOnClickListener {leaveBlockedApp(false)}})
        root.addView(Button(this).apply {text="Return to focus";setOnClickListener {leaveBlockedApp(true)}})
        for (i in 0 until root.childCount) {
            val button = root.getChildAt(i) as? Button ?: continue
            button.isAllCaps = false
            button.setTextColor(Color.WHITE)
            button.background = GradientDrawable().apply {
                setColor(if (i == root.childCount - 1) Color.rgb(163,69,0) else Color.rgb(58,57,60))
                cornerRadius = dp(16).toFloat()
            }
            button.layoutParams = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT,dp(52)).apply { topMargin=dp(8) }
        }
        val params = WindowManager.LayoutParams(WindowManager.LayoutParams.MATCH_PARENT,WindowManager.LayoutParams.MATCH_PARENT,WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_SECURE,PixelFormat.TRANSLUCENT)
        val scroll=android.widget.ScrollView(this).apply {
            isFillViewport=true
            setBackgroundColor(Color.rgb(20,21,23))
            addView(root)
        }
        try {wm.addView(scroll,params);overlay=scroll;overlayPackage=pkg;countdown=timer} catch (_:Exception) {hideOverlay()}
    }
    private fun hideOverlay() {
        overlay?.let {if (::wm.isInitialized) {try {wm.removeViewImmediate(it)} catch (_:Exception) {}}}
        overlay=null;overlayPackage=null;countdown=null
    }
    override fun onInterrupt() { if (::prefs.isInitialized) restartTicker() }
    override fun onDestroy() {
        HdsFocusBannerVisibility.onChanged = null
        if (::prefs.isInitialized) prefs.unregisterOnSharedPreferenceChangeListener(listener)
        handler.removeCallbacksAndMessages(null);hideBanner();hideOverlay();intervention?.hide();super.onDestroy()
    }
}