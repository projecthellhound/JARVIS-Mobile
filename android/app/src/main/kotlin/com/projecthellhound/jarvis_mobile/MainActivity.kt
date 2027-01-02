package com.projecthellhound.jarvis_mobile

import android.Manifest
import android.app.ActivityManager
import android.content.IntentFilter
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.BatteryManager
import android.os.Build
import android.os.StatFs
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.AlarmClock
import android.provider.CalendarContract
import android.provider.CalendarContract.Instances
import android.provider.Settings
import java.text.SimpleDateFormat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Calendar
import java.util.Date

class MainActivity : FlutterActivity() {
    private var offline: OfflineSpeech? = null
    private val sounds = HudSounds()

    override fun onDestroy() {
        offline?.close()
        sounds.dispose()
        super.onDestroy()
    }

    private var gmail: GmailAccess? = null

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (gmail?.handle(requestCode, resultCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    private val access = mapOf(
        "microphone" to Manifest.permission.RECORD_AUDIO,
        "calendar" to Manifest.permission.READ_CALENDAR,
        "location" to Manifest.permission.ACCESS_COARSE_LOCATION
    )
    private var pending: (() -> Unit)? = null
    private var locationCleanup: (() -> Unit)? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        offline = OfflineSpeech(this, engine.dartExecutor.binaryMessenger)
        ApkUpdates(this, engine.dartExecutor.binaryMessenger)
        gmail = GmailAccess(this, engine.dartExecutor.binaryMessenger)
        MethodChannel(engine.dartExecutor.binaryMessenger, "jarvis/launch").setMethodCallHandler { call, result ->
            when (call.method) {
                "sound" -> {
                    val name = call.argument<String>("name").orEmpty()
                    sounds.update(name, call.argument<Number>("gain")?.toFloat() ?: .6f,
                        call.argument<Boolean>("speech") == true)
                    result.success(null)
                    return@setMethodCallHandler
                }
                "notificationPermission" -> {
                    if(Build.VERSION.SDK_INT>=33) permitted(Manifest.permission.POST_NOTIFICATIONS,result){result.success(Alerts(this).allowed())}
                    else result.success(Alerts(this).allowed())
                    return@setMethodCallHandler
                }
                "quietHours", "setQuietHours", "dismissHeld",
                "saveAlert","listAlerts","cancelAlert","clearAlerts","exactSettings" -> {
                    val alerts=Alerts(this)
                    try{
                        when(call.method) {
                            "quietHours" -> result.success(alerts.report(call.argument<Boolean>("details")==true))
                            "setQuietHours" -> {
                                alerts.setQuiet(QuietHours(call.argument<Boolean>("enabled")!!,
                                    call.argument<Int>("start")!!, call.argument<Int>("end")!!))
                                result.success(null)
                            }
                            "dismissHeld" -> {
                                alerts.dismissHeld(call.argument<List<String>>("ids").orEmpty())
                                result.success(null)
                            }
                            "saveAlert" -> result.success(alerts.save(call.argument<String>("text").orEmpty(),call.argument<Number>("at")!!.toLong(),call.argument<Boolean>("watch")==true,call.argument<ByteArray>("audio"),call.argument<Number>("rate")?.toDouble() ?: 1.0, call.argument<Boolean>("allowDuringQuiet") == true))
                            "listAlerts" -> result.success(alerts.list())
                            "cancelAlert" -> {alerts.cancel(call.argument<Int>("id")!!);result.success(null)}
                            "clearAlerts" -> {alerts.clear();result.success(null)}
                            else -> {
                                if(Build.VERSION.SDK_INT>=31)startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,android.net.Uri.parse("package:$packageName")))
                                result.success(null)
                            }
                        }
                    } catch(_:Exception){result.error("alert",null,null)}
                    return@setMethodCallHandler
                }
                "system" -> {
                    try { result.success(systemReport()) }
                    catch (_: RuntimeException) { result.error("system", null, null) }
                    return@setMethodCallHandler
                }
                "access" -> {
                    result.success(access.mapValues { checkSelfPermission(it.value) == PackageManager.PERMISSION_GRANTED })
                    return@setMethodCallHandler
                }
                "requestAccess" -> {
                    val permission = access[call.argument<String>("key").orEmpty()]
                    if (permission == null) result.error("invalid", null, null)
                    else permitted(permission, result) { result.success(true) }
                    return@setMethodCallHandler
                }
                "agenda" -> {
                    val tomorrow = call.argument<Boolean>("tomorrow") == true
                    permitted(Manifest.permission.READ_CALENDAR, result) { agenda(tomorrow, result) }
                    return@setMethodCallHandler
                }
                "location" -> {
                    permitted(Manifest.permission.ACCESS_COARSE_LOCATION, result) { locate(result) }
                    return@setMethodCallHandler
                }
            }
            val intent = when (call.method) {
                "timer" -> {
                    val seconds = call.argument<Int>("seconds")
                    if (seconds == null || seconds !in 1..86399) {
                        result.error("duration", null, null)
                        return@setMethodCallHandler
                    }
                    Intent(AlarmClock.ACTION_SET_TIMER)
                        .putExtra(AlarmClock.EXTRA_LENGTH, seconds)
                        .putExtra(AlarmClock.EXTRA_SKIP_UI, false)
                }
                "alarm" -> {
                    val minutes = call.argument<Int>("minutes")
                    if (minutes == null || minutes !in 0..1439) {
                        result.error("time", null, null)
                        return@setMethodCallHandler
                    }
                    Intent(AlarmClock.ACTION_SET_ALARM)
                        .putExtra(AlarmClock.EXTRA_HOUR, minutes / 60)
                        .putExtra(AlarmClock.EXTRA_MINUTES, minutes % 60)
                        .putExtra(AlarmClock.EXTRA_SKIP_UI, false)
                }
                "calculator" -> Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_CALCULATOR)
                "clock" -> Intent(AlarmClock.ACTION_SHOW_ALARMS)
                "appSettings" -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    android.net.Uri.fromParts("package", packageName, null))
                "phone settings" -> Intent(Settings.ACTION_SETTINGS)
                "calendar" -> Intent(Intent.ACTION_VIEW, CalendarContract.CONTENT_URI.buildUpon()
                    .appendPath("time").appendPath(System.currentTimeMillis().toString()).build())
                "event" -> Intent(Intent.ACTION_INSERT, CalendarContract.Events.CONTENT_URI)
                    .putExtra(CalendarContract.Events.TITLE, call.argument<String>("title").orEmpty())
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            try {
                startActivity(intent)
                result.success(true)
            } catch (_: RuntimeException) {
                result.success(false)
            }
        }
    }

    // One snapshot per explicit request. No device identifiers, network
    // names, location data or background polling.
    private fun systemReport(): Map<String, Any?> {
        val cell = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = cell?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = cell?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
        val state = cell?.getIntExtra(BatteryManager.EXTRA_STATUS, -1)
        val ram = ActivityManager.MemoryInfo()
        getSystemService(ActivityManager::class.java).getMemoryInfo(ram)
        val disk = StatFs(filesDir.path)
        val cm = getSystemService(ConnectivityManager::class.java)
        val net = cm.getNetworkCapabilities(cm.activeNetwork)
        val connection = when {
            net == null -> "offline"
            net.hasTransport(NetworkCapabilities.TRANSPORT_VPN) -> "VPN"
            net.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
            net.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile data"
            net.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "Ethernet"
            else -> "another network"
        }
        return mapOf(
            "model" to Build.MODEL, "android" to Build.VERSION.RELEASE,
            "battery" to if (level in 0..scale && scale > 0) level * 100 / scale else null,
            "charging" to (state == BatteryManager.BATTERY_STATUS_CHARGING),
            "available" to disk.availableBytes, "capacity" to disk.totalBytes,
            "memory" to ram.availMem, "ram" to ram.totalMem,
            "connection" to connection,
            "online" to (net?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true)
        )
    }

    private fun permitted(permission: String, result: MethodChannel.Result, block: () -> Unit) {
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) return block()
        if (pending != null) return result.error("busy", null, null)
        pending = {
            if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) block()
            else result.error("denied", null, null)
        }
        requestPermissions(arrayOf(permission), 4821)
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code == 4821) {
            val resume = pending
            pending = null
            resume?.invoke()
        }
    }

    private fun agenda(tomorrow: Boolean, result: MethodChannel.Result) {
        val day = Calendar.getInstance().apply {
            if (tomorrow) add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        val start = day.timeInMillis
        day.add(Calendar.DAY_OF_YEAR, 1)
        val end = day.timeInMillis
        val uri = Instances.CONTENT_URI.buildUpon()
        ContentUris.appendId(uri, start)
        ContentUris.appendId(uri, end)
        val time = SimpleDateFormat("h:mm a", java.util.Locale.US)
        Thread {
            try {
                val entries = mutableListOf<String>()
                val columns = arrayOf(Instances.BEGIN, Instances.TITLE, Instances.ALL_DAY)
                val cursor = contentResolver.query(uri.build(), columns,
                    "visible=1 AND begin < ? AND end > ?", arrayOf(end.toString(), start.toString()), "begin ASC")
                    ?: error("Calendar unavailable")
                cursor.use {
                    while (it.moveToNext()) {
                        val at = if (it.getInt(2) == 1) "All day" else if (it.getLong(0) < start) "Ongoing"
                            else time.format(Date(it.getLong(0)))
                        entries.add("$at  ·  ${it.getString(1) ?: "Untitled"}")
                    }
                }
                runOnUiThread { result.success(entries) }
            } catch (_: Exception) {
                runOnUiThread { result.error("calendar", null, null) }
            }
        }.start()
    }

    @Suppress("DEPRECATION", "MissingPermission")
    private fun locate(result: MethodChannel.Result) {
        locationCleanup?.invoke()
        val manager = getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val handler = Handler(Looper.getMainLooper())
        val listener = object : LocationListener {
            var done = false
            fun finish(point: Location?) {
                if (done) return
                done = true
                handler.removeCallbacksAndMessages(null)
                locationCleanup = null
                runCatching { manager.removeUpdates(this) }
                if (point == null) result.error("location", null, null)
                else result.success(listOf(point.latitude, point.longitude))
            }
            override fun onLocationChanged(point: Location) = finish(point)
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) = finish(null)
        }
        locationCleanup = { listener.finish(null) }
        try {
            handler.postDelayed({ listener.finish(null) }, 10000)
            manager.requestSingleUpdate(LocationManager.NETWORK_PROVIDER, listener, Looper.getMainLooper())
        } catch (_: RuntimeException) { listener.finish(null) }
    }

    override fun onStop() {
        locationCleanup?.invoke()
        super.onStop()
    }
}
