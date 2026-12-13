package com.hds.app.hds

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Handler
import android.os.Looper
import android.view.Gravity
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
    private var banner: LinearLayout? = null
    private var bannerTitle: TextView? = null
    private var bannerTimer: TextView? = null
    private var homes = emptySet<String>()
    private var countdown: TextView? = null
    private var overlayPackage: String? = null
    private var protectedSet = emptySet<String>()
    private var intervention: InterventionController? = null
    private val tick = object : Runnable {
        override fun run() {
            reconcile()
            reconcileBanner()
            if (deadline() > System.currentTimeMillis() || bannerDeadline() > System.currentTimeMillis()) handler.postDelayed(this,500L)
            else if (prefs.getString(InterventionPrefs.WINDOWS,"[]") != "[]") handler.postDelayed(this,2000L)
        }
    }
    private var observedLease: String? = null
    private val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, _ ->
        val lease = prefs.getString(FocusLockPrefs.LEASE, null)
        if (lease != observedLease) {
            observedLease = lease
            hideOverlay()
            hideBanner()
            intervention?.hide()
            intervention = InterventionController(this,prefs,wm,protectedSet)
        }
        handler.post { restartTicker() }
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
        restartTicker()
    }
    private fun deadline(): Long = if (::prefs.isInitialized && prefs.getBoolean(FocusLockPrefs.CONSENT,false) && !prefs.getString(FocusLockPrefs.SESSION,"").isNullOrEmpty()) prefs.getLong(FocusLockPrefs.DEADLINE,0L) else 0L
    private fun restartTicker() { handler.removeCallbacks(tick); handler.post(tick) }
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (!::prefs.isInitialized || event == null || event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val pkg = event.packageName?.toString() ?: return
        // Ignore only events emitted by the service's own blocking window.
        // Navigating to HDS itself always clears the overlay.
        if ((overlay != null || intervention?.visible == true || banner != null) && pkg == packageName && event.className?.toString() != MainActivity::class.java.name) return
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
        if (now < prefs.getLong(FocusLockPrefs.BREAK,0L)) {hideOverlay(); return}
        val pkg = foreground
        val selected = prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet()) ?: emptySet()
        if (pkg == null || pkg !in selected || !isEligible(pkg)) {hideOverlay(); return}
        if (overlay == null || overlayPackage != pkg) showOverlay(pkg)
        val seconds = ((end - now + 999L) / 1000L).coerceAtLeast(0L)
        countdown?.text = String.format(Locale.US,"%02d:%02d:%02d",seconds/3600,seconds%3600/60,seconds%60)
    }
    private fun bannerDeadline(): Long = if (::prefs.isInitialized &&
        prefs.getBoolean(FocusLockPrefs.CONSENT,false)) prefs.getLong(FocusLockPrefs.BANNER_DEADLINE,0L) else 0L
    private fun hideBanner() {
        banner?.let { if (::wm.isInitialized) try { wm.removeViewImmediate(it) } catch (_:Exception) {} }
        banner = null; bannerTitle = null; bannerTimer = null
    }
    private fun reconcileBanner() {
        val now = System.currentTimeMillis()
        val end = bannerDeadline()
        val pkg = foreground
        if (now >= end || pkg == null || pkg == packageName ||
            (pkg in protectedSet && pkg !in homes) ||
            overlay != null || intervention?.visible == true) { hideBanner(); return }
        if (banner == null) {
            val root = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(15),dp(8),dp(15),dp(8))
                background = GradientDrawable().apply {
                    setColor(Color.rgb(196,79,0))
                    cornerRadius = dp(24).toFloat()
                }
                elevation = 0f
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
            root.addView(TextView(this).apply {
                text = "◷"; textSize = 24f; setTextColor(Color.WHITE)
                setPadding(0,0,dp(10),0)
            })
            val labels = LinearLayout(this).apply { orientation=LinearLayout.VERTICAL }
            val title = TextView(this).apply { textSize=12f; setTextColor(Color.WHITE); maxLines=1; ellipsize=android.text.TextUtils.TruncateAt.END }
            val timer = TextView(this).apply { textSize=18f; setTextColor(Color.WHITE); setTypeface(null,android.graphics.Typeface.BOLD) }
            labels.addView(title); labels.addView(timer)
            root.addView(labels,LinearLayout.LayoutParams(0,WindowManager.LayoutParams.WRAP_CONTENT,1f))
            root.addView(TextView(this).apply { text="↗"; textSize=22f; setTextColor(Color.WHITE); setPadding(dp(10),0,0,0) })
            val width = minOf(dp(290),resources.displayMetrics.widthPixels-dp(24)).coerceAtLeast(dp(120))
            val params = WindowManager.LayoutParams(width,WindowManager.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL,
                PixelFormat.TRANSLUCENT).apply { gravity=Gravity.TOP or Gravity.CENTER_HORIZONTAL; y=dp(12) }
            try { wm.addView(root,params); banner=root; bannerTitle=title; bannerTimer=timer } catch (e:Exception) { android.util.Log.w("HDSFocus","Unable to attach banner",e); hideBanner(); return }
        }
        val pause = prefs.getLong(FocusLockPrefs.BANNER_BREAK,0L)
        val until = if (pause > now) pause else end
        val seconds = ((until-now+999L)/1000L).coerceAtLeast(0L)
        val title = prefs.getString(FocusLockPrefs.BANNER_TITLE,"Focus Session") ?: "Focus Session"
        bannerTitle?.text = if (pause > now) "Break · $title" else title
        bannerTimer?.text = if (seconds>=3600) String.format(Locale.US,"%02d:%02d:%02d",seconds/3600,seconds%3600/60,seconds%60)
            else String.format(Locale.US,"%02d:%02d",seconds/60,seconds%60)
    }
    private fun dp(n:Int):Int = (n * resources.displayMetrics.density).toInt()
    private fun showOverlay(pkg:String) {
        hideOverlay()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER
            setPadding(dp(24),dp(24),dp(24),dp(24)); setBackgroundColor(Color.rgb(255,248,244))
            isClickable = true
        }
        root.addView(TextView(this).apply {text="FOCUS SESSION"; textSize=15f; gravity=Gravity.CENTER; setTextColor(Color.rgb(246,139,19))})
        val timer = TextView(this).apply {textSize=38f; gravity=Gravity.CENTER; setTextColor(Color.rgb(37,33,46)); setPadding(0,dp(20),0,dp(20))}
        root.addView(timer)
        root.addView(TextView(this).apply {text="This app is paused while you focus. You can return to the habit app or use Android Settings to disable App Lock.";textSize=17f;gravity=Gravity.CENTER;setPadding(0,0,0,dp(20))})
        if (prefs.getBoolean(FocusLockPrefs.ALLOW_BREAK,false)) {
            root.addView(Button(this).apply {text="Break options";setOnClickListener {
                prefs.edit().putString(FocusLockPrefs.BREAK_REQUEST_ID,prefs.getString(FocusLockPrefs.SESSION,""))
                    .putLong(FocusLockPrefs.BREAK_REQUEST_AT,System.currentTimeMillis()).commit()
                foreground=null;hideOverlay()
                try {startActivity(Intent(this@FocusLockService,MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))} catch (_:Exception) {performGlobalAction(GLOBAL_ACTION_HOME)}
            }})
        }
        root.addView(Button(this).apply {text="Go Home";setOnClickListener {foreground=null;hideOverlay();performGlobalAction(GLOBAL_ACTION_HOME)}})
        root.addView(Button(this).apply {text="Return to focus";setOnClickListener {
            foreground=null;hideOverlay()
            try {startActivity(Intent(this@FocusLockService,MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP))} catch (_:Exception) {performGlobalAction(GLOBAL_ACTION_HOME)}
        }})
        val params = WindowManager.LayoutParams(WindowManager.LayoutParams.MATCH_PARENT,WindowManager.LayoutParams.MATCH_PARENT,WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,PixelFormat.TRANSLUCENT)
        try {wm.addView(root,params);overlay=root;overlayPackage=pkg;countdown=timer} catch (_:Exception) {hideOverlay()}
    }
    private fun hideOverlay() {
        overlay?.let {if (::wm.isInitialized) {try {wm.removeViewImmediate(it)} catch (_:Exception) {}}}
        overlay=null;overlayPackage=null;countdown=null
    }
    override fun onInterrupt() {foreground=null;hideBanner();hideOverlay();intervention?.hide();handler.removeCallbacks(tick)}
    override fun onDestroy() {
        if (::prefs.isInitialized) prefs.unregisterOnSharedPreferenceChangeListener(listener)
        handler.removeCallbacksAndMessages(null);hideBanner();hideOverlay();intervention?.hide();super.onDestroy()
    }
}