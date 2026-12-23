package com.projecthellhound.jarvis_mobile

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

class ApkUpdates(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "jarvis/updates")
    private val pm = activity.packageManager
    private val pkg = activity.packageName
    private val folder = File(activity.cacheDir, "updates")
    private val apk = File(folder, "Jarvis.apk")
    @Volatile private var cancelled = false

    companion object {
        private val busy = AtomicBoolean()
    }

    init {
        channel.setMethodCallHandler { call, result ->
            val tag = call.argument<String>("tag").orEmpty()
            val digest = call.argument<String>("digest").orEmpty()
            val size = call.argument<Number>("size")?.toLong() ?: 0L
            when {
                call.method == "cancel" -> {
                    cancelled = true
                    result.success(null)
                }
                call.method == "settings" -> {
                    try {
                        activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$pkg")))
                        result.success(null)
                    } catch (_: Exception) {
                        result.error("settings", "Open Android settings and allow installs from Jarvis.", null)
                    }
                }
                call.method !in listOf("download", "install") -> result.notImplemented()
                !tag.matches(Regex("""v\d+\.\d+\.\d+""")) ||
                    !digest.matches(Regex("sha256:[a-f0-9]{64}")) || size !in 1..268435456L ->
                    result.error("metadata", "Incomplete release information. Check again later.", null)
                !busy.compareAndSet(false, true) ->
                    result.error("busy", "Finishing the previous check. Please retry shortly.", null)
                else -> {
                    cancelled = false
                    thread {
                        val part = File(folder, "download.part.apk")
                        try {
                            if (call.method == "download" && !valid(apk, tag, size, digest)) {
                                folder.mkdirs()
                                apk.delete()
                                download(tag, size, part)
                                check(!cancelled && valid(part, tag, size, digest))
                                check(part.renameTo(apk))
                            } else if (call.method == "install") {
                                check(valid(apk, tag, size, digest))
                            }
                            activity.runOnUiThread {
                                try {
                                    check(!cancelled && !activity.isDestroyed && !activity.isFinishing)
                                    result.success(if (call.method == "install") install() else "ready")
                                } catch (_: Exception) {
                                    result.error("installer", "Could not open the Android installer.", null)
                                }
                            }
                        } catch (e: Exception) {
                            val message = if (e is java.io.IOException)
                                "Download interrupted. Check your connection and free space."
                            else "Could not verify the update. Nothing was installed."
                            result.error("update", message, null)
                        } finally {
                            part.delete()
                            busy.set(false)
                        }
                    }
                }
            }
        }
    }

    private fun download(tag: String, size: Long, part: File) {
        var url = URL("https://github.com/projecthellhound/JARVIS-Mobile/releases/download/$tag/jarvis.apk")
        repeat(5) {
            check(!cancelled && url.protocol == "https" &&
                (url.host == "github.com" || url.host.endsWith(".githubusercontent.com")))
            val connection = url.openConnection() as HttpURLConnection
            try {
                connection.instanceFollowRedirects = false
                connection.connectTimeout = 15000
                connection.readTimeout = 30000
                when (connection.responseCode) {
                    301, 302, 303, 307, 308 -> url = URL(url, connection.getHeaderField("Location"))
                    200 -> {
                        connection.inputStream.use { input ->
                            part.outputStream().use { out ->
                                val buffer = ByteArray(65536)
                                var total = 0L
                                var last = 0L
                                while (!cancelled) {
                                    val count = input.read(buffer)
                                    if (count < 0) break
                                    total += count
                                    check(total <= size)
                                    out.write(buffer, 0, count)
                                    if (total - last >= 262144 || total == size) {
                                        last = total
                                        val bytes = total
                                        activity.runOnUiThread {
                                            if (!activity.isDestroyed && !cancelled) channel.invokeMethod("progress", bytes)
                                        }
                                    }
                                }
                                check(total == size)
                            }
                        }
                        return
                    }
                    else -> throw java.io.IOException()
                }
            } finally {
                connection.disconnect()
            }
        }
        error("Too many redirects")
    }

    @Suppress("DEPRECATION")
    private fun valid(file: File, tag: String, size: Long, digest: String): Boolean {
        if (file.length() != size) return false
        val hash = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(65536)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                hash.update(buffer, 0, count)
            }
        }
        if ("sha256:" + hash.digest().joinToString("") { "%02x".format(it) } != digest) return false
        val next = pm.getPackageArchiveInfo(file.path, PackageManager.GET_SIGNATURES) ?: return false
        val current = pm.getPackageInfo(pkg, PackageManager.GET_SIGNATURES)
        return next.packageName == pkg && "v" + next.versionName == tag &&
            next.versionCode > current.versionCode && !current.signatures.isNullOrEmpty() &&
            current.signatures.contentEquals(next.signatures)
    }

    private fun install(): String {
        if (Build.VERSION.SDK_INT >= 26 && !pm.canRequestPackageInstalls()) return "permission"
        val uri = FileProvider.getUriForFile(activity, "$pkg.updates", apk)
        activity.startActivity(Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        return "opened"
    }
}
