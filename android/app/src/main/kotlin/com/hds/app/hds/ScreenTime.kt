package com.hds.app.hds

import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.content.pm.ApplicationInfo
import java.io.ByteArrayOutputStream
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Calendar

/** Read-only, on-demand foreground usage for this Android user. No disk or network writes. */
@Suppress("DEPRECATION")
internal object ScreenTime {
    private const val CHANNEL = "com.hds.app.hds/screen_time"
    fun install(activity: MainActivity, messenger: BinaryMessenger) {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "allowed" -> result.success(hdsUsageAllowed(activity))
                "settings" -> {
                    try {
                        activity.startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
                        result.success(null)
                    } catch (_: Exception) {
                        result.error("settings_unavailable", "Usage Access settings unavailable.", null)
                    }
                }
                "read" -> {
                    val day = call.argument<Int>("daysAgo")
                    if (day == null || day !in 0..6) {
                        result.error("invalid_day", "Choose a day within the last seven calendar days.", null)
                        return@setMethodCallHandler
                    }
                    if (!hdsUsageAllowed(activity)) {
                        result.error("permission", "Usage Access is required.", null)
                        return@setMethodCallHandler
                    }
                    val context = activity.applicationContext
                    Thread {
                        try {
                            val data = read(context, day)
                            activity.runOnUiThread {
                                if (hdsUsageAllowed(activity)) result.success(data)
                                else result.error("permission", "Usage Access was revoked.", null)
                            }
                        } catch (_: SecurityException) {
                            activity.runOnUiThread {
                                result.error("permission", "Usage Access is required.", null)
                            }
                        } catch (_: Exception) {
                            activity.runOnUiThread {
                                result.error("unavailable", "Android usage history unavailable.", null)
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun read(context: Context, daysAgo: Int): Map<String, Any> {
        val now = System.currentTimeMillis()
        val startCal = Calendar.getInstance().apply {
            timeInMillis = now
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
            add(Calendar.DATE, -daysAgo)
        }
        val start = startCal.timeInMillis
        val end = minOf(now, (startCal.clone() as Calendar).apply {
            add(Calendar.DATE, 1)
        }.timeInMillis)
        val lookback = (startCal.clone() as Calendar).apply {
            add(Calendar.DATE, -1)
        }.timeInMillis
        val manager = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val events = manager.queryEvents(lookback, end)
            ?: error("Usage history unavailable")
        val totals = mutableMapOf<String, Long>()
        val hourly = mutableMapOf<String, LongArray>()
        var active: String? = null
        var activeClass: String? = null
        var cursor = lookback
        var screenInteractive = true
        var locked = false
        var sawEvent = false
        val event = UsageEvents.Event()

        fun account(until: Long) {
            val bounded = until.coerceIn(cursor, end)
            val span = (bounded - maxOf(cursor, start)).coerceAtLeast(0L)
            val pkg = active
            if (pkg != null && screenInteractive && !locked && span > 0L) {
                totals[pkg] = (totals[pkg] ?: 0L) + span
                var pos = maxOf(cursor, start)
                val hours = hourly.getOrPut(pkg) { LongArray(24) }
                while (pos < bounded) {
                    val hourCal = Calendar.getInstance().apply { timeInMillis = pos }
                    val hour = hourCal.get(Calendar.HOUR_OF_DAY)
                    val next = pos + (3600000L - hourCal.get(Calendar.MINUTE)*60000L -
                        hourCal.get(Calendar.SECOND)*1000L - hourCal.get(Calendar.MILLISECOND))
                    val stop = minOf(next, bounded)
                    hours[hour] += stop - pos
                    pos = stop
                }
            }
            cursor = bounded
        }
        while (events.hasNextEvent() && events.getNextEvent(event)) {
            val at = event.timeStamp
            if (at < cursor || at >= end) continue
            if (event.eventType == UsageEvents.Event.DEVICE_STARTUP) {
                // No reliable end time for an activity across a device restart.
                cursor = at
            } else {
                account(at)
            }
            if (at >= start) sawEvent = true
            when (event.eventType) {
                // MOVE_TO_* and ACTIVITY_* share numeric event values.
                UsageEvents.Event.MOVE_TO_FOREGROUND -> {
                    active = event.packageName?.takeIf { it.isNotBlank() }
                    activeClass = event.className
                }
                UsageEvents.Event.MOVE_TO_BACKGROUND,
                UsageEvents.Event.ACTIVITY_STOPPED -> {
                    if (active == event.packageName && activeClass == event.className) {
                        active = null
                        activeClass = null
                    }
                }
                UsageEvents.Event.SCREEN_NON_INTERACTIVE -> screenInteractive = false
                UsageEvents.Event.DEVICE_SHUTDOWN,
                UsageEvents.Event.DEVICE_STARTUP -> {
                    screenInteractive = false
                    active = null
                    activeClass = null
                }
                UsageEvents.Event.SCREEN_INTERACTIVE -> screenInteractive = true
                UsageEvents.Event.KEYGUARD_SHOWN -> locked = true
                UsageEvents.Event.KEYGUARD_HIDDEN -> locked = false
            }
        }
        account(end)
        val pm = context.packageManager
        val apps = totals.entries.filter { it.value > 0L }
            .sortedWith(compareByDescending<Map.Entry<String, Long>> { it.value }.thenBy { it.key })
            .map { (pkg, duration) ->
                val label = try {
                    pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
                } catch (_: Exception) { pkg }
                val category = try {
                    if (android.os.Build.VERSION.SDK_INT >= 26) {
                        when (pm.getApplicationInfo(pkg, 0).category) {
                            ApplicationInfo.CATEGORY_SOCIAL -> "Social"
                            ApplicationInfo.CATEGORY_VIDEO, ApplicationInfo.CATEGORY_AUDIO,
                            ApplicationInfo.CATEGORY_GAME -> "Entertainment"
                            ApplicationInfo.CATEGORY_PRODUCTIVITY -> "Productivity"
                            else -> "Other"
                        }
                    } else "Other"
                } catch (_: Exception) { "Other" }
                val icon = try {
                    val drawable = pm.getApplicationIcon(pkg)
                    val bitmap = Bitmap.createBitmap(48, 48, Bitmap.Config.ARGB_8888)
                    drawable.setBounds(0, 0, 48, 48)
                    drawable.draw(Canvas(bitmap))
                    val stream = ByteArrayOutputStream()
                    bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
                    bitmap.recycle()
                    stream.toByteArray()
                } catch (_: Exception) { null }
                mapOf("packageName" to pkg, "label" to label, "millis" to duration,
                    "category" to category, "hours" to hourly[pkg]?.toList(), "icon" to icon)
            }
        return mapOf("apps" to apps, "hasEvents" to (sawEvent || totals.isNotEmpty()),
            "totalMillis" to totals.values.sum(), "start" to start, "end" to end)
    }
}
