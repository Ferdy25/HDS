package com.hds.app.hds

import android.accessibilityservice.AccessibilityService
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Build
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import java.util.Calendar

internal object InterventionPrefs {
    const val WINDOWS = "intervention_windows"
    const val ACTIVE = "intervention_active_until"
    const val QUIET = "intervention_quiet"
    const val QUIET_START = "intervention_quiet_start"
    const val QUIET_END = "intervention_quiet_end"
    const val EVENTS = "intervention_events"
    const val STATE = "intervention_state"
    const val DAY = "intervention_day"
    const val COUNT = "intervention_count"
    const val GLOBAL = "intervention_global"
    fun array(s:String?):JSONArray = try { JSONArray(s ?: "[]") } catch(_:Exception){JSONArray()}
    fun obj(s:String?):JSONObject = try { JSONObject(s ?: "{}") } catch(_:Exception){JSONObject()}
    fun events(p:SharedPreferences):JSONArray = array(p.getString(EVENTS,"[]"))
}

internal class InterventionController(
    private val service: AccessibilityService,
    private val prefs: SharedPreferences,
    private val wm: WindowManager,
    private val protectedSet: Set<String>
) {
    private var overlay: View? = null
    private var showingId = ""
    private var showingPkg = ""
    val visible get() = overlay != null
    private val minute = 60_000L
    private fun dp(n:Int) = (n*service.resources.displayMetrics.density).toInt()
    private fun windows():List<JSONObject> {
        val a=InterventionPrefs.array(prefs.getString(InterventionPrefs.WINDOWS,"[]"))
        return (0 until a.length()).mapNotNull{a.optJSONObject(it)}
    }
    private fun state() = InterventionPrefs.obj(prefs.getString(InterventionPrefs.STATE,"{}"))
    private fun putState(s:JSONObject){prefs.edit().putString(InterventionPrefs.STATE,s.toString()).commit()}
    private fun quiet():Boolean {
        if(!prefs.getBoolean(InterventionPrefs.QUIET,false))return false
        val cal=Calendar.getInstance()
        val now=cal.get(Calendar.HOUR_OF_DAY)*60+cal.get(Calendar.MINUTE)
        val a=prefs.getInt(InterventionPrefs.QUIET_START,1320)
        val b=prefs.getInt(InterventionPrefs.QUIET_END,420)
        return if(a==b)true else if(a<b)now in a until b else now>=a||now<b
    }
    private fun log(w:JSONObject,type:String,pkg:String=""){
        val events=InterventionPrefs.events(prefs)
        events.put(JSONObject().put("id","intervention:"+UUID.randomUUID().toString())
            .put("habitId",w.optString("habitId")).put("occurrenceId",w.optString("id"))
            .put("type",type).put("at",System.currentTimeMillis()).put("packageName",pkg))
        prefs.edit().putString(InterventionPrefs.EVENTS,events.toString()).commit()
    }
    private fun today()=SimpleDateFormat("yyyy-MM-dd",Locale.US).format(Date())
    private fun dailyCount():Int=if(prefs.getString(InterventionPrefs.DAY,"")==today())prefs.getInt(InterventionPrefs.COUNT,0) else 0
    private fun notifyHabit(w:JSONObject){
        val manager=service.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if(Build.VERSION.SDK_INT>=24 && !manager.areNotificationsEnabled())return
        val id="hds_intervention_reminder"
        if(Build.VERSION.SDK_INT>=26)manager.createNotificationChannel(NotificationChannel(id,"Habit follow-up reminders",NotificationManager.IMPORTANCE_DEFAULT))
        val intent=Intent(service,MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val pending=PendingIntent.getActivity(service,0,intent,PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b=if(Build.VERSION.SDK_INT>=26)Notification.Builder(service,id) else Notification.Builder(service)
        try {
            manager.notify(w.optString("id").hashCode(),b.setSmallIcon(R.drawable.ic_habit_reminder)
                .setColor(Color.rgb(255,138,20))
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setCategory(Notification.CATEGORY_REMINDER)
                .setContentTitle(w.optString("title","Habit reminder"))
                .setContentText("Still have a minute? Open HDS to pick up where you left off.")
                .setOnlyAlertOnce(true)
                .setContentIntent(pending).setAutoCancel(true).build())
            log(w,"intervention_reminder")
        }catch(_:Exception){}
    }
    fun reconcile(pkg:String?,focusActive:Boolean) {
        val now=System.currentTimeMillis()
        val eligible=windows().filter{now>=it.optLong("start")&&now<it.optLong("end")}
        if(!prefs.getBoolean(FocusLockPrefs.CONSENT,false)||focusActive||now<prefs.getLong(InterventionPrefs.ACTIVE,0L)){
            hide();return
        }
        val s=state()
        var changed=false
        // Keep today's cooldown records even if a habit is temporarily removed/rescheduled.
        val keys=s.keys().asSequence().toList()
        for(key in keys){
            val r=s.optJSONObject(key)?:continue
            if(now-r.optLong("last",now)>48*60*minute){s.remove(key);changed=true;continue}
            val w=eligible.firstOrNull{it.optString("id")==key}
            if(w==null && r.optLong("remind",0)>0){r.put("remind",0);changed=true}
            if(w!=null && r.optString("mode")=="continue" && r.optLong("remind",Long.MAX_VALUE) in 1..now){
                if(!quiet())notifyHabit(w)
                r.put("remind",now+10*minute);changed=true
            }
        }
        if(changed)putState(s)
        if(quiet()||pkg==null||pkg in protectedSet||pkg !in (prefs.getStringSet(FocusLockPrefs.SELECTED,emptySet())?:emptySet())){
            hide();return
        }
        val w=eligible.firstOrNull()?:run{hide();return}
        val id=w.optString("id")
        if(visible){if(showingId==id&&showingPkg==pkg)return;hide()}
        val r=s.optJSONObject(id)?:JSONObject()
        if(r.optString("mode")=="continue"||now<r.optLong("until",0))return
        val leaseExpired=r.optString("mode")=="temporary"&&r.optLong("until",0)>0
        val dayCount=dailyCount()
        if(dayCount>=5)return
        // A 5-minute lease is a continuation of the original prompt; its expiry may
        // re-prompt while the daily cap still allows. Normal new prompts respect both cooldowns.
        if(!leaseExpired&&(now-prefs.getLong(InterventionPrefs.GLOBAL,0)<30*minute||now-r.optLong("last",0)<60*minute))return
        if(!show(w,pkg))return
        r.put("mode","shown").put("last",now).put("until",0)
        s.put(id,r);putState(s)
        prefs.edit().putString(InterventionPrefs.DAY,today()).putInt(InterventionPrefs.COUNT,dayCount+1)
            .putLong(InterventionPrefs.GLOBAL,now).commit()
        log(w,"intervention_shown",pkg)
    }
    private fun show(w:JSONObject,pkg:String):Boolean{
        val id=w.optString("id")
        val name=try{service.packageManager.getApplicationLabel(service.packageManager.getApplicationInfo(pkg,0)).toString()}catch(_:Exception){pkg}
        val root=LinearLayout(service).apply{
            orientation=LinearLayout.VERTICAL;gravity=Gravity.CENTER;setPadding(dp(24),dp(24),dp(24),dp(24))
            setBackgroundColor(Color.rgb(20,21,23));isClickable=true
        }
        fun text(value:String,size:Float,color:Int=Color.rgb(245,243,242))=TextView(service).apply{
            text=value;textSize=size;gravity=Gravity.CENTER;setTextColor(color);setPadding(0,dp(12),0,dp(12))
        }
        root.addView(android.widget.ImageView(service).apply {
            setImageResource(R.drawable.hds_mark)
        }, LinearLayout.LayoutParams(dp(54),dp(54)))
        root.addView(text("Habit reminder",15f,Color.rgb(255,174,85)))
        root.addView(text(w.optString("title","Your habit"),24f).apply { maxLines=2; ellipsize=android.text.TextUtils.TruncateAt.END })
        root.addView(text("Ready to start? You can leave $name now or take five minutes.",16f))
        fun choose(mode:String){
            val now=System.currentTimeMillis()
            val s=state();val r=s.optJSONObject(id)?:JSONObject()
            r.put("mode",mode).put("last",now)
            if(mode=="temporary")r.put("until",now+5*minute)
            if(mode=="continue")r.put("remind",now+10*minute)
            s.put(id,r);putState(s);log(w,"intervention_"+mode,pkg)
            hide()
            if(mode=="cancel")service.performGlobalAction(AccessibilityService.GLOBAL_ACTION_HOME)
        }
        root.addView(Button(service).apply{text="Use $name for 5 minutes";setOnClickListener{choose("temporary")}})
        root.addView(Button(service).apply{text="Continue anyway";setOnClickListener{choose("continue")}})
        root.addView(Button(service).apply{text="Leave $name";setOnClickListener{choose("cancel")}})
        val params=WindowManager.LayoutParams(WindowManager.LayoutParams.MATCH_PARENT,WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,PixelFormat.TRANSLUCENT)
        val scroll = android.widget.ScrollView(service).apply {
            isFillViewport=true
            setBackgroundColor(Color.rgb(20,21,23))
            addView(root)
        }
        return try{wm.addView(scroll,params);overlay=scroll;showingId=id;showingPkg=pkg;true}catch(_:Exception){hide();false}
    }
    fun hide(){
        overlay?.let{try{wm.removeViewImmediate(it)}catch(_:Exception){}}
        overlay=null;showingId="";showingPkg=""
    }
}