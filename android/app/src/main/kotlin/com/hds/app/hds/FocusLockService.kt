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
    // Compare activity times, not callback arrival order. Never read view text.
    private var observedAt = 0L
    private var lastCheck = 0L
    private var pendingCheck = false
    private val worker = java.util.concurrent.Executors.newSingleThreadExecutor()
    private var destroyed = false
    // A temporary system surface must not advance the last app timestamp.
    private var recheckUntil = 0L
    private val recheck = Runnable {
        if (!destroyed && permitted()) { lastCheck=0L; restartTicker() }
    }
    private fun verifyTransition() {
        recheckUntil = android.os.SystemClock.uptimeMillis()+1800L
        handler.removeCallbacks(recheck)
        handler.postDelayed(recheck,120L)
    }
    private fun selectedTarget(p: String):Boolean =
        isEligible(p) && prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet())?.contains(p)==true
    private fun checkRestoredTask() {
        val now = System.currentTimeMillis()
        if (now >= deadline() || !permitted()) { lastCheck=0L; return }
        if (pendingCheck || now-lastCheck in 0L..(if (android.os.SystemClock.uptimeMillis()<recheckUntil) 89L else 349L) ||
            HdsFocusBannerVisibility.visible ||
            !(getSystemService(Context.POWER_SERVICE) as android.os.PowerManager).isInteractive) return
        if (observedAt > now) observedAt=0L
        val since = if (lastCheck in 1L..now) maxOf(now-90000L,lastCheck-3000L) else now-90000L
        lastCheck=now
        pendingCheck=true
        worker.execute {
            var at=0L
            var latest:String?=null
            try {
                if (hdsUsageAllowed(this)) {
                    val manager=getSystemService(Context.USAGE_STATS_SERVICE) as android.app.usage.UsageStatsManager
                    val events=manager.queryEvents(since,now+1L)
                    val row=android.app.usage.UsageEvents.Event()
                    while (events != null && events.hasNextEvent()) {
                        events.getNextEvent(row)
                        if (row.eventType != android.app.usage.UsageEvents.Event.ACTIVITY_RESUMED) continue
                        val p=row.packageName ?: continue
                        if (!selectedTarget(p) && (p=="com.android.systemui" || transientPackage(p) ||
                            temporaryWindow(p,row.className.orEmpty()))) continue
                        if (row.timeStamp >= at) { latest=p; at=row.timeStamp }
                    }
                }
            } catch (_:RuntimeException) { latest=null }
            handler.post {
                pendingCheck=false
                if (!destroyed && latest!=null && at>observedAt &&
                    !HdsFocusBannerVisibility.visible && permitted() &&
                    deadline()>System.currentTimeMillis()) {
                    observedAt=at
                    foreground=latest
                    reconcile()
                    reconcileBanner()
                }
            }
        }
    }
    private fun transientPackage(pkg:String):Boolean {
        val p=pkg.lowercase(Locale.ROOT)
        return p.contains("screenshot") || p.contains("screencapture") ||
            p.contains("screenrecorder") || p.contains("smartcapture") ||
            p.contains("screen.capture") || p.contains("screencap") ||
            p.endsWith(".floatassistant") || p.endsWith(".screenassist") ||
            p.endsWith(".screenrecorder") || p.endsWith(".screenshotservice") ||
            p.contains(".inputmethod.")
    }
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
        // Revalidate the resumed package even on launchers that skip the
        // first window event. Never infer an unlock from a button press.
        verifyTransition()
        restartTicker()
    }
    private fun temporaryWindow(pkg:String, name:String): Boolean {
        val lower = name.lowercase(Locale.ROOT)
        if (lower.contains("screenshot") || lower.contains("screencapture") ||
            lower.contains("screenrecorder") || lower.contains("inputmethod") ||
            lower.contains("smartcapture") || lower.contains("headsup") || lower.contains("notificationstack") ||
            lower.endsWith(".toast")) return true
        if (pkg == "com.android.systemui") {
            return !(lower.contains("keyguard") ||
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
            checkRestoredTask()
            reconcile()
            reconcileBanner()
            handler.removeCallbacks(this)
            if (deadline() > System.currentTimeMillis() || bannerDeadline() > System.currentTimeMillis()) handler.postDelayed(this, if (android.os.SystemClock.uptimeMillis()<recheckUntil) 125L else 500L)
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
        if (permitted()) FocusPopup.hide(this)
        HdsFocusBannerVisibility.onChanged = {
            if (HdsFocusBannerVisibility.visible) { foreground = packageName; observedAt=System.currentTimeMillis(); hideOverlay(); hideBanner() }
            else { verifyTransition();restartTicker() }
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
    private fun restartTicker() {
        if (destroyed) return
        handler.removeCallbacks(tick)
        handler.post(tick)
    }
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (!::prefs.isInitialized || event == null) return
        val pkg = event.packageName?.toString() ?: return
        val at=System.currentTimeMillis()-(android.os.SystemClock.uptimeMillis()-event.eventTime).coerceAtLeast(0L)
        if (at < observedAt && observedAt <= System.currentTimeMillis()) return
        // A restored task can regain input focus without another activity
        // transition. Only consult package metadata, never view content.
        if (event.eventType == AccessibilityEvent.TYPE_VIEW_FOCUSED ||
            event.eventType == AccessibilityEvent.TYPE_VIEW_CLICKED ||
            event.eventType == AccessibilityEvent.TYPE_VIEW_SCROLLED) {
            if ((pkg == foreground && overlay?.isAttachedToWindow == true) || HdsFocusBannerVisibility.visible ||
                !permitted() || !isEligible(pkg) ||
                prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet())?.contains(pkg) != true ||
                deadline() <= System.currentTimeMillis()) return
            observedAt=at
            foreground = pkg
            reconcile()
            restartTicker()
            return
        }
        if (event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        // Heads-up notifications, toasts and the keyboard are not app switches.
        val window = event.className?.toString().orEmpty()
        if ((temporaryWindow(pkg,window) || transientPackage(pkg)) &&
            prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet())?.contains(pkg) != true) {
            if (deadline()>System.currentTimeMillis()) {
                verifyTransition()
                if (selectedTarget(foreground.orEmpty())) reconcile()
            }
            return
        }
        // Ignore only events emitted by the service's own blocking window.
        // Navigating to HDS itself always clears the overlay.
        if (pkg == packageName && !HdsFocusBannerVisibility.visible && window != MainActivity::class.java.name) return
        if (deadline()>System.currentTimeMillis() && !selectedTarget(pkg)) {
            verifyTransition()
            if (overlay!=null && pkg !in protectedSet && pkg != packageName &&
                (window.isBlank() || window.startsWith("android.widget.") ||
                 window.startsWith("android.view.") || window.contains("Dialog") ||
                 window.contains("PopupWindow"))) return
        }
        observedAt=at
        if (pkg == foreground && overlay?.isAttachedToWindow == true && overlayPackage == pkg) return
        foreground = pkg
        if (pkg in homes && !HdsFocusBannerVisibility.visible) {
            // Transfer the guard to the floating clock only after Android
            // confirms Home. No lease, start time or deadline is rewritten.
            reconcile()
            reconcileBanner()
        } else if (selectedTarget(pkg) && deadline()>System.currentTimeMillis()) {
            hideBanner()
            reconcile()
        }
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
        if (overlay?.isAttachedToWindow != true) showOverlay(pkg)
        else {
            overlayPackage=pkg
            if (overlay?.visibility != View.VISIBLE) overlay?.visibility=View.VISIBLE
        }
        val seconds = if (end == Long.MAX_VALUE) 0L else ((end - now + 999L) / 1000L).coerceAtLeast(0L)
        countdown?.text = if (end == Long.MAX_VALUE) "Until stopped" else String.format(Locale.US,"%02d:%02d:%02d",seconds/3600,seconds%3600/60,seconds%60)
    }
    private fun bannerDeadline(): Long {
        if (!permitted()) return 0L
        val now = System.currentTimeMillis()
        val stored = prefs.getLong(FocusLockPrefs.BANNER_DEADLINE,0L)
        val focusEnd = maxOf(stored, sessionEnd(), autoWindow(now)?.optLong("end") ?: 0L)
        val lockEnd = if (foreground?.let { it in homes } == true) standaloneEnd(now) else 0L
        return maxOf(focusEnd,lockEnd)
    }
    private fun hideBanner() {
        val previous = banner
        banner = null; bannerTitle = null; bannerTimer = null
        previous?.let { if (::wm.isInitialized) try { wm.removeViewImmediate(it) } catch (_:Exception) {} }
    }
    private fun reconcileBanner() {
        val now = System.currentTimeMillis()
        val end = bannerDeadline()
        val pkg = foreground
        if (HdsFocusBannerVisibility.visible || now >= end || pkg == null || pkg == packageName ||
            (pkg in protectedSet && pkg !in homes) ||
            overlay != null || intervention?.visible == true) { hideBanner(); return }
        if (banner != null && banner?.isAttachedToWindow != true) hideBanner()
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
            val indicator = android.widget.ImageView(this).apply {
                setImageResource(R.drawable.hds_mark)
                setPadding(0,0,dp(10),0)
                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            }
            root.addView(indicator,LinearLayout.LayoutParams(dp(46),dp(36)))
            val labels = LinearLayout(this).apply { orientation=LinearLayout.VERTICAL }
            val title = TextView(this).apply { textSize=12f; setTextColor(Color.WHITE); maxLines=1; ellipsize=android.text.TextUtils.TruncateAt.END }
            val timer = TextView(this).apply { textSize=18f; setTextColor(Color.rgb(255,174,85)); setTypeface(null,android.graphics.Typeface.BOLD) }
            labels.addView(title); labels.addView(timer)
            root.addView(labels,LinearLayout.LayoutParams(0,WindowManager.LayoutParams.WRAP_CONTENT,1f))
            val arrow = TextView(this).apply { text="⌃"; textSize=23f; gravity=Gravity.CENTER; minWidth=dp(48); minHeight=dp(48); contentDescription="Minimize focus timer"; setTextColor(Color.rgb(255,174,85)); setPadding(dp(10),0,0,0) }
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
            root.addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
                override fun onViewAttachedToWindow(v: View) {}
                override fun onViewDetachedFromWindow(v: View) {
                    if (destroyed || banner !== v) return
                    banner=null; bannerTitle=null; bannerTimer=null
                    handler.removeCallbacks(recheck)
                    handler.postDelayed(recheck,120L)
                }
            })
            applyCollapsed(false)
            try { wm.addView(root,params); banner=root; bannerTitle=title; bannerTimer=timer } catch (e:Exception) { android.util.Log.w("HDSFocus","Unable to attach banner",e); hideBanner(); return }
        }
        val lockOnly = pkg in homes && end == standaloneEnd(now)
        val pause = if (lockOnly) 0L else prefs.getLong(FocusLockPrefs.BANNER_BREAK,0L)
        val until = if (pause > now) minOf(pause,end) else end
        val label = when {
            lockOnly -> "App Lock"
            pause > now -> "Break remaining"
            else -> autoWindow(now)?.optString("title")?.takeIf { it.isNotBlank() }
                ?: prefs.getString(FocusLockPrefs.BANNER_TITLE,null)?.takeIf { it.isNotBlank() }
                ?: "Focus session"
        }
        if (bannerTitle?.text?.toString() != label) bannerTitle?.text = label
        val display = when (until) {
            Long.MAX_VALUE -> "Until stopped"
            else -> {
                val seconds = ((until-now+999L)/1000L).coerceAtLeast(0L)
                if (seconds>=3600) String.format(Locale.US,"%02d:%02d:%02d",seconds/3600,seconds%3600/60,seconds%60)
                else String.format(Locale.US,"%02d:%02d",seconds/60,seconds%60)
            }
        }
        if (bannerTimer?.text?.toString() != display) bannerTimer?.text = display
    }
    private fun dp(n:Int):Int = (n * resources.displayMetrics.density).toInt()
    private fun showOverlay(pkg:String) {
        hideOverlay()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER
            setPadding(dp(24),dp(24),dp(24),dp(24)); setBackgroundColor(Color.rgb(20,21,23))
            isClickable = true
        }
        root.addView(TextView(this).apply {text="App Lock"; textSize=20f; gravity=Gravity.CENTER; setTextColor(Color.rgb(246,139,19))})
        val timer = TextView(this).apply {textSize=38f; gravity=Gravity.CENTER; setTextColor(Color.rgb(255,174,85)); setPadding(0,dp(20),0,dp(20))}
        root.addView(timer)
        root.addView(TextView(this).apply {text="This app is locked. Going Home keeps the timer running. You can manage App Lock in HDS or disable it in Android Settings.";textSize=17f;setTextColor(Color.WHITE);gravity=Gravity.CENTER;setPadding(0,0,0,dp(20))})
        if (prefs.getBoolean(FocusLockPrefs.ALLOW_BREAK,false) && standaloneEnd(System.currentTimeMillis()) == 0L && autoWindow(System.currentTimeMillis()) == null) {
            root.addView(Button(this).apply {text="Break options";setOnClickListener {
                prefs.edit().putString(FocusLockPrefs.BREAK_REQUEST_ID,prefs.getString(FocusLockPrefs.SESSION,""))
                    .putLong(FocusLockPrefs.BREAK_REQUEST_AT,System.currentTimeMillis()).commit()
                leaveBlockedApp(true)
            }})
        }
        root.addView(Button(this).apply {text="Go Home";setOnClickListener {leaveBlockedApp(false)}})
        root.addView(Button(this).apply {text="Open HDS";setOnClickListener {leaveBlockedApp(true)}})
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
        val params = WindowManager.LayoutParams(WindowManager.LayoutParams.MATCH_PARENT,WindowManager.LayoutParams.MATCH_PARENT,WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_SECURE,PixelFormat.OPAQUE)
        val scroll=android.widget.ScrollView(this).apply {
            isFillViewport=true
            setBackgroundColor(Color.rgb(20,21,23))
            addView(root)
            addOnAttachStateChangeListener(object: View.OnAttachStateChangeListener {
                override fun onViewAttachedToWindow(v: View) {}
                override fun onViewDetachedFromWindow(v: View) {
                    // A system removal is not a successful unlock. Explicit removals clear overlay first.
                    if (!destroyed && this@FocusLockService.overlay === v) {
                        this@FocusLockService.overlay=null
                        overlayPackage=null
                        countdown=null
                        verifyTransition()
                        restartTicker()
                    }
                }
            })
        }
        try {wm.addView(scroll,params);overlay=scroll;overlayPackage=pkg;countdown=timer}
        catch (_:Exception) {
            hideOverlay()
            if (foreground==pkg && selectedTarget(pkg) && deadline()>System.currentTimeMillis()) leaveBlockedApp(false)
        }
    }
    private fun hideOverlay() {
        val previous=overlay
        overlay=null
        previous?.let {if (::wm.isInitialized) {try {wm.removeViewImmediate(it)} catch (_:Exception) {}}}
        overlay=null;overlayPackage=null;countdown=null
    }
    override fun onInterrupt() { if (::prefs.isInitialized) restartTicker() }
    override fun onDestroy() {
        destroyed=true
        worker.shutdownNow()
        HdsFocusBannerVisibility.onChanged = null
        FocusPopup.update(this)
        if (::prefs.isInitialized) prefs.unregisterOnSharedPreferenceChangeListener(listener)
        handler.removeCallbacksAndMessages(null);hideBanner();hideOverlay();intervention?.hide();super.onDestroy()
    }
}
@Suppress("DEPRECATION")
internal fun hdsUsageAllowed(c:Context):Boolean {
    val ops=c.getSystemService(Context.APP_OPS_SERVICE) as android.app.AppOpsManager
    return try {
        ops.checkOpNoThrow(android.app.AppOpsManager.OPSTR_GET_USAGE_STATS,
            android.os.Process.myUid(),c.packageName)==android.app.AppOpsManager.MODE_ALLOWED
    } catch (_:SecurityException) { false }
}
