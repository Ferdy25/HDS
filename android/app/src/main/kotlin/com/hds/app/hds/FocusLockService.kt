package com.hds.app.hds

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.graphics.PixelFormat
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
    private var countdown: TextView? = null
    private var overlayPackage: String? = null
    private var protectedSet = emptySet<String>()
    private val tick = object : Runnable {
        override fun run() {
            reconcile()
            if (deadline() > System.currentTimeMillis()) handler.postDelayed(this,500L)
        }
    }
    private val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, _ ->
        handler.post { restartTicker() }
    }
    override fun onServiceConnected() {
        super.onServiceConnected()
        if (::prefs.isInitialized) prefs.unregisterOnSharedPreferenceChangeListener(listener)
        prefs = FocusLockPrefs.get(this)
        wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        protectedSet = protectedPackages(this)
        prefs.registerOnSharedPreferenceChangeListener(listener)
        restartTicker()
    }
    private fun deadline(): Long = if (::prefs.isInitialized && prefs.getBoolean(FocusLockPrefs.CONSENT,false) && !prefs.getString(FocusLockPrefs.SESSION,"").isNullOrEmpty()) prefs.getLong(FocusLockPrefs.DEADLINE,0L) else 0L
    private fun restartTicker() { handler.removeCallbacks(tick); handler.post(tick) }
    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        if (!::prefs.isInitialized || event == null || event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        if (deadline() <= System.currentTimeMillis()) {foreground = null; hideOverlay(); return}
        val pkg = event.packageName?.toString() ?: return
        // Ignore only events emitted by the service's own blocking window.
        // Navigating to HDS itself always clears the overlay.
        if (overlay != null && pkg == packageName && event.className?.toString() != MainActivity::class.java.name) return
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
        if (now >= end) {foreground = null; hideOverlay(); return}
        if (now < prefs.getLong(FocusLockPrefs.BREAK,0L)) {hideOverlay(); return}
        val pkg = foreground
        val selected = prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet()) ?: emptySet()
        if (pkg == null || pkg !in selected || !isEligible(pkg)) {hideOverlay(); return}
        if (overlay == null || overlayPackage != pkg) showOverlay(pkg)
        val seconds = ((end - now + 999L) / 1000L).coerceAtLeast(0L)
        countdown?.text = String.format(Locale.US,"%02d:%02d:%02d",seconds/3600,seconds%3600/60,seconds%60)
    }
    private fun dp(n:Int):Int = (n * resources.displayMetrics.density).toInt()
    private fun showOverlay(pkg:String) {
        hideOverlay()
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL; gravity = Gravity.CENTER
            setPadding(dp(24),dp(24),dp(24),dp(24)); setBackgroundColor(Color.WHITE)
            isClickable = true
        }
        root.addView(TextView(this).apply {text="FOCUS SESSION"; textSize=15f; gravity=Gravity.CENTER; setTextColor(Color.rgb(114,86,203))})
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
    override fun onInterrupt() {foreground=null;hideOverlay();handler.removeCallbacks(tick)}
    override fun onDestroy() {
        if (::prefs.isInitialized) prefs.unregisterOnSharedPreferenceChangeListener(listener)
        handler.removeCallbacksAndMessages(null);hideOverlay();super.onDestroy()
    }
}