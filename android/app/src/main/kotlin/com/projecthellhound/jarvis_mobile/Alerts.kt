package com.projecthellhound.jarvis_mobile

import android.app.*
import android.app.job.*
import android.content.*
import android.media.*
import android.net.Uri
import android.os.*
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import com.google.android.gms.tasks.Tasks
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.net.URL
import java.util.concurrent.TimeUnit
import javax.net.ssl.HttpsURLConnection

/** Store only local reminder details and pre-rendered speech. No keys or mail. */
internal class Alerts(private val ctx: Context) {
    private val prefs = ctx.getSharedPreferences("jarvis_alerts_v1", Context.MODE_PRIVATE)
    private val notifications = ctx.getSystemService(NotificationManager::class.java)
    private val alarms = ctx.getSystemService(AlarmManager::class.java)
    private val jobs = ctx.getSystemService(JobScheduler::class.java)
    private val channel = "jarvis.spoken.v1"
    private fun clip(id: Int) = File(ctx.noBackupFilesDir, "alert-$id.audio")
    private fun pending(id: Int) = PendingIntent.getBroadcast(ctx, id,
        Intent(ctx, AlertReceiver::class.java).putExtra("id",id),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    fun allowed(): Boolean {
        if (Build.VERSION.SDK_INT >= 26) {
            val group = NotificationChannel(channel, "Jarvis reminders", NotificationManager.IMPORTANCE_DEFAULT)
            group.setSound(null, null)
            group.enableVibration(false)
            notifications.createNotificationChannel(group)
            if (notifications.getNotificationChannel(channel)?.importance == NotificationManager.IMPORTANCE_NONE) return false
        }
        return Build.VERSION.SDK_INT < 24 || notifications.areNotificationsEnabled()
    }
    private val sleep get() = QuietHours(
        prefs.getBoolean("quiet", false), prefs.getInt("bed", 0), prefs.getInt("wake", 540))

    fun setQuiet(hours: QuietHours) {
        check(prefs.edit().putBoolean("quiet", hours.enabled)
            .putInt("bed", hours.start).putInt("wake", hours.end).commit())
    }

    private fun held() = prefs.all.filterKeys { it.startsWith("held.") }
    fun report(details: Boolean): Map<String,Any> {
        val hours = sleep
        val waiting = held()
        val rows = if (!details) emptyList() else waiting.map { (key, data) ->
            val row = JSONObject(data as String)
            mapOf("id" to key, "at" to row.getLong("at"), "text" to row.getString("text"))
        }.sortedByDescending { it["at"] as Long }
        return mapOf("enabled" to hours.enabled, "start" to hours.start, "end" to hours.end,
            "active" to hours.active(), "count" to waiting.size, "items" to rows)
    }

    fun dismissHeld(ids: List<String>) {
        val edit = prefs.edit()
        ids.filter { it.startsWith("held.") }.forEach { edit.remove(it) }
        edit.apply()
    }

    private fun hold(text: String) {
        val key = "held." + System.currentTimeMillis()
        val item = JSONObject().put("text", text).put("at", System.currentTimeMillis())
        val edit = prefs.edit()
        for (old in held().keys.sortedDescending().drop(49)) edit.remove(old)
        edit.putString(key + "." + java.util.UUID.randomUUID(), item.toString()).apply()
    }

    private fun precise() = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()
    private fun arm(id: Int, at: Long) {
        if (precise()) {
            try {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,pending(id))
                return
            } catch (_:SecurityException) { /* permission changed */ }
        }
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,pending(id))
        // Android batches inexact alarms. For short waits, also request
        // delivery from the live process. The alarm survives process death.
        val delay = at - System.currentTimeMillis()
        if (delay in 1L..60000L) {
            val app = ctx.applicationContext
            val state = prefs
            Handler(Looper.getMainLooper()).postDelayed({
                val item = state.getString("item.$id", null)
                if (item != null && JSONObject(item).optLong("at") == at &&
                    System.currentTimeMillis() >= at) {
                    app.sendBroadcast(Intent(app, AlertReceiver::class.java).putExtra("id", id))
                }
            }, delay)
        }
    }
    private fun entries() = prefs.all.filterKeys { it.startsWith("item.") }.map {
        JSONObject(it.value as String)
    }
    fun restore() {
        for (row in entries()) {
            val id=row.getInt("id")
            if (id != WATCH) arm(id,row.getLong("at"))
        }
    }
    fun list() = entries().sortedBy { it.getLong("at") }.map { row ->
        val id=row.getInt("id")
        mapOf("id" to id,"text" to row.getString("text"),"at" to row.getLong("at"),
            "allowDuringQuiet" to row.optBoolean("allowDuringQuiet",false), "watch" to (id==WATCH),"voice" to clip(id).exists(),"exact" to precise(),
            "last" to (if(id==WATCH)prefs.getString("watchState","Waiting for first check") else null))
    }
    fun save(text:String, at:Long, watch:Boolean, audio:ByteArray?, rate:Double, allowDuringQuiet:Boolean):Boolean {
        require(allowed() && text.isNotBlank() && text.length<=220)
        require(watch || at>System.currentTimeMillis())
        val id=if(watch) WATCH else prefs.getInt("next",1000)
        val row=JSONObject().put("id",id).put("text",text).put("at",at).put("rate",rate.coerceIn(0.7,1.1))
            .put("allowDuringQuiet",!watch && allowDuringQuiet)
        try {
            if (audio!=null && audio.isNotEmpty()) clip(id).writeBytes(audio) else clip(id).delete()
            val edit=prefs.edit().putString("item.$id",row.toString())
            if (!watch) edit.putInt("next",id+1)
            else edit.putLong("since",System.currentTimeMillis()/1000).remove("watchState").remove("seen")
            check(edit.commit())
            if (watch) {
                val spec=JobInfo.Builder(WATCH,ComponentName(ctx,MailWatch::class.java))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPeriodic(TimeUnit.HOURS.toMillis(4)).setPersisted(true).build()
                check(jobs.schedule(spec)==JobScheduler.RESULT_SUCCESS)
            } else arm(id,at)
            return precise()
        } catch(e:Exception) { cancel(id);throw e }
    }
    fun cancel(id:Int) {
        if (id==WATCH) {
            jobs.cancel(WATCH)
            prefs.edit().remove("since").remove("watchState").remove("seen").apply()
        } else alarms.cancel(pending(id))
        notifications.cancel(id)
        prefs.edit().remove("item.$id").apply()
        clip(id).delete()
    }
    fun clear(){
        entries().forEach {cancel(it.getInt("id"))}
        notifications.cancelAll()
        prefs.edit().clear().apply()
    }
    fun notify(id:Int, done:()->Unit) {
        val data=prefs.getString("item.$id",null) ?: return done()
        val row=JSONObject(data)
        val text=row.getString("text")
        fun heldBack() = sleep.shouldHold(id == WATCH, row.optBoolean("allowDuringQuiet",false))
        val file=clip(id)
        if (id != WATCH) {
            // Both delivery paths run on the main looper. Claim before
            // playback so a late broadcast cannot repeat the announcement.
            prefs.edit().remove("item.$id").apply()
            alarms.cancel(pending(id))
        }
        fun finish() { if(id!=WATCH) file.delete();done() }
        try {
            if(!allowed())return finish()
            // Evaluate on delivery, including delayed alarms and background Gmail.
            // Do not post a lock screen notification, vibrate or start a player.
            if (heldBack()) {
                hold(text)
                return finish()
            }
            val launch=PendingIntent.getActivity(ctx, id, Intent(ctx, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE)
            @Suppress("DEPRECATION")
            val builder=if(Build.VERSION.SDK_INT>=26) Notification.Builder(ctx,channel) else Notification.Builder(ctx)
            val note=builder.setSmallIcon(R.drawable.ic_jarvis_alert)
                .setContentTitle(if(id==WATCH)"Jarvis · Gmail" else "Jarvis · Reminder")
                .setContentText(text).setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(launch).setAutoCancel(true)
                .setVisibility(Notification.VISIBILITY_PRIVATE).setCategory(Notification.CATEGORY_REMINDER)
                .setSilentCompat().build()
            notifications.notify(id,note)
            val sound=ctx.getSystemService(AudioManager::class.java)
            if (!file.exists() || sound.ringerMode!=AudioManager.RINGER_MODE_NORMAL ||
                sound.getStreamVolume(AudioManager.STREAM_NOTIFICATION)==0 ||
                notifications.currentInterruptionFilter!=NotificationManager.INTERRUPTION_FILTER_ALL) return finish()
            if(Build.VERSION.SDK_INT>=26) {
                val ch=notifications.getNotificationChannel(channel)
                if (ch.importance<NotificationManager.IMPORTANCE_DEFAULT || ch.sound!=null) return finish()
            }
            val player=MediaPlayer()
            var ended=false
            val stop=Runnable { if(!ended){ ended=true; player.release(); finish() } }
            val handler=Handler(Looper.getMainLooper())
            handler.postDelayed(stop,8500)
            try{
                // MediaPlayer releases its partial wake lock on stop or release.
                // Keep the screen off. The receiver has an 8.5 second deadline.
                player.setWakeMode(ctx.applicationContext, PowerManager.PARTIAL_WAKE_LOCK)
                player.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                player.setDataSource(file.path)
                player.setOnCompletionListener {stop.run()}
                player.setOnErrorListener {_,_,_->stop.run();true}
                player.setOnPreparedListener {
                    if (ended || heldBack()) {
                        stop.run()
                    } else {
                        val rate = row.optDouble("rate", 1.0).toFloat()
                        runCatching {
                            it.start()
                            if (rate != 1f) it.playbackParams = it.playbackParams.setSpeed(rate).setPitch(1f)
                        }.onFailure { if (!runCatching { player.isPlaying }.getOrDefault(false)) stop.run() }
                    }
                }
                player.prepareAsync()
            }catch(_:Exception){stop.run()}
        } catch(_:Exception) {finish()}
    }
    @Suppress("DEPRECATION")
    private fun Notification.Builder.setSilentCompat()=setDefaults(0).setSound(null)
    companion object { const val WATCH=708 }
}

class AlertReceiver:BroadcastReceiver() {
    override fun onReceive(context:Context,intent:Intent) {
        val alerts=Alerts(context)
        if(intent.action!=null){alerts.restore();return}
        val pending=goAsync()
        alerts.notify(intent.getIntExtra("id",-1)){pending.finish()}
    }
}

/** The fixed Gmail search retrieves message IDs only. No mail is sent to an AI. */
class MailWatch:JobService(){
    @Volatile private var generation=0
    override fun onStopJob(params:JobParameters):Boolean {generation++;return true}
    override fun onStartJob(params:JobParameters):Boolean {
        val ticket=++generation
        val prefs=getSharedPreferences("jarvis_alerts_v1",MODE_PRIVATE)
        val since=prefs.getLong("since",-1)
        if(since<0)return false
        Thread {
            var result:Set<String>?=null
            var status="Couldn’t check Gmail. Try reconnecting."
            try {
                val scope=Scope("https://www.googleapis.com/auth/gmail.readonly")
                val req=AuthorizationRequest.builder().setRequestedScopes(listOf(scope)).build()
                val auth=Tasks.await(Identity.getAuthorizationClient(applicationContext).authorize(req),20,TimeUnit.SECONDS)
                val token=requireNotNull(auth.accessToken)
                val query="""in:inbox after:$since {subject:"application update" subject:"your application" subject:"job application" subject:"interview" subject:"job offer" subject:"shortlisted" subject:"application status" subject:"next steps" subject:"hiring decision"}"""
                val endpoint=Uri.parse("https://gmail.googleapis.com/gmail/v1/users/me/messages")
                    .buildUpon().appendQueryParameter("q",query).appendQueryParameter("maxResults","100")
                    .appendQueryParameter("fields","messages(id)").build()
                val conn=URL(endpoint.toString()).openConnection() as HttpsURLConnection
                try {
                    conn.instanceFollowRedirects=false
                    conn.setRequestProperty("Authorization","Bearer $token")
                    conn.connectTimeout=10000; conn.readTimeout=10000
                    val body=JSONObject(conn.inputStream.bufferedReader().use{it.readText()})
                    val messages=body.optJSONArray("messages")
                    val ids=mutableSetOf<String>()
                    if(messages!=null) for(i in 0 until messages.length()) ids.add(messages.getJSONObject(i).getString("id"))
                    result=ids
                    status="Last check: "+java.text.DateFormat.getDateTimeInstance(3,3).format(java.util.Date())
                }finally{conn.disconnect()}
            }catch(_:Exception){ /* no tokens, email or server response in logs */ }
            Handler(Looper.getMainLooper()).post {
                if(ticket!=generation || since!=prefs.getLong("since",-1))return@post
                val seen=prefs.getStringSet("seen",emptySet()).orEmpty()
                val fresh=result.orEmpty()-seen
                val alerts=Alerts(this)
                if(fresh.isNotEmpty() && alerts.allowed()){
                    prefs.edit().putStringSet("seen",(fresh+seen).take(500).toSet()).apply()
                    alerts.notify(Alerts.WATCH){jobFinished(params,false)}
                }else jobFinished(params,false)
                prefs.edit().putString("watchState",status).apply()
            }
        }.start()
        return true
    }
}
