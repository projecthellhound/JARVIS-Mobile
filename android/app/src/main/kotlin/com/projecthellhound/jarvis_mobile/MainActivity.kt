package com.projecthellhound.jarvis_mobile

import android.Manifest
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
                    if (name == "stop") sounds.stop() else sounds.play(name)
                    result.success(null)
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
