package com.hds.app.hds

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.text.TextUtils
import android.view.Gravity
import android.view.WindowManager
import android.widget.LinearLayout
import android.widget.TextView
import java.util.Locale

// Display-only fallback for a regular session. Never reads the foreground
// package, the selected apps, or the App Lock deadline.
internal object FocusPopup {
    private val main = Handler(Looper.getMainLooper())
    private var outside = false
    private var root: LinearLayout? = null
    private var title: TextView? = null
    private var time: TextView? = null
    private var compact = false
    private var timer: Runnable? = null

    private fun handled(context: Context) = HdsFocusBannerVisibility.onChanged != null &&
        FocusLockPrefs.get(context).getBoolean(FocusLockPrefs.CONSENT, false)

    fun ready(context: Context) = handled(context) || Settings.canDrawOverlays(context)

    fun leave(context: Context) {
        outside = true
        update(context)
    }

    fun enter(context: Context) {
        outside = false
        hide(context)
    }

    fun hide(context: Context) {
        timer?.let { main.removeCallbacks(it) }
        timer = null
        val old = root
        root = null
        title = null
        time = null
        if (old != null) runCatching { manager(context).removeViewImmediate(old) }
    }

    private fun manager(c: Context) = c.applicationContext.getSystemService(Context.WINDOW_SERVICE) as WindowManager

    fun update(context: Context) {
        val c = context.applicationContext
        val prefs = FocusLockPrefs.get(c)
        val end = prefs.getLong(FocusLockPrefs.BANNER_DEADLINE, 0)
        val now = System.currentTimeMillis()
        if (end <= now) compact = false
        if (!outside || end <= now || handled(c) || !Settings.canDrawOverlays(c)) {
            hide(c)
            return
        }
        val locked = (c.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isKeyguardLocked
        val awake = (c.getSystemService(Context.POWER_SERVICE) as PowerManager).isInteractive
        if (locked || !awake) {
            hide(c)
        } else {
            if (root?.isAttachedToWindow != true) {
                hide(c)
                try { attach(c) } catch (_: RuntimeException) { hide(c); return }
            }
            val pause = prefs.getLong(FocusLockPrefs.BANNER_BREAK, 0)
            val until = if (pause > now) minOf(end, pause) else end
            val seconds = (until - now + 999) / 1000
            title?.text = if (pause > now) "Break remaining" else
                prefs.getString(FocusLockPrefs.BANNER_TITLE, null)?.takeIf { it.isNotBlank() } ?: "Focus Session"
            time?.text = String.format(Locale.US, "%02d:%02d:%02d", seconds/3600, seconds/60%60, seconds%60)
        }
        timer?.let { main.removeCallbacks(it) }
        val next = Runnable { update(c) }
        timer = next
        main.postDelayed(next, minOf(end-now, if (awake) 1000L else 5000L))
    }

    @Suppress("DEPRECATION")
    private fun attach(c: Context) {
        val metrics = c.resources.displayMetrics
        fun dp(n: Int) = (n * metrics.density + 0.5f).toInt()
        val bar = LinearLayout(c).apply {
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(14), dp(5), dp(10), dp(5))
            minimumHeight = dp(48)
            background = GradientDrawable().apply {
                setColor(Color.rgb(39,38,40))
                cornerRadius = dp(20).toFloat()
            }
        }
        root = bar
        if (!compact) {
            val name = TextView(c).apply {
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
                textSize = 15f
                setTextColor(Color.WHITE)
            }
            title = name
            bar.addView(name, LinearLayout.LayoutParams(0,-2,1f))
        }
        val clock = TextView(c).apply {
            setTextColor(Color.rgb(255,184,95))
            textSize = 17f
            setPadding(dp(6),0,dp(6),0)
        }
        time = clock
        bar.addView(clock)
        fun resize() {
            compact = !compact
            hide(c)
            update(c)
        }
        if (!compact) {
            bar.addView(TextView(c).apply {
                text = "⌃"
                textSize = 21f
                gravity = Gravity.CENTER
                contentDescription = "Collapse focus timer"
                setTextColor(Color.WHITE)
                setOnClickListener { resize() }
            },dp(46),dp(44))
        }
        bar.setOnClickListener {
            if (compact) resize() else {
                FocusLockPrefs.get(c).edit().putBoolean(FocusLockPrefs.BANNER_OPEN,true).apply()
                runCatching {
                    c.startActivity(Intent(c,MainActivity::class.java).addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT))
                }
            }
        }
        val params = WindowManager.LayoutParams(
            if (compact) -2 else minOf(dp(390),metrics.widthPixels-dp(24)), -2,
            if (Build.VERSION.SDK_INT >= 26) WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY else WindowManager.LayoutParams.TYPE_PHONE,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_SECURE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or (if (compact) Gravity.END else Gravity.CENTER_HORIZONTAL)
            x = if (compact) dp(10) else 0
            y = dp(12)
        }
        manager(c).addView(bar,params)
    }
}
