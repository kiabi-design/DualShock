package com.control4free.controller

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONObject
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * Updates from GitHub Releases: finds the newest release of the repository this APK was built in, downloads its APK
 * and hands it to the system installer. Works because every build is signed with the same permanent key.
 */
object Updater {
    data class Release(val version: String, val notes: String, val apkUrl: String, val size: Long)

    sealed interface Check {
        data class Newer(val release: Release) : Check
        data object UpToDate : Check
        data class Failed(val reason: String) : Check
    }

    /** Empty for local builds: only CI knows the repository. */
    val repo: String get() = BuildConfig.UPDATE_REPO
    val isAvailable: Boolean get() = repo.contains('/')

    private val main = Handler(Looper.getMainLooper())
    private val http = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .build()

    /** "2.10.1" > "2.9.3": compares number by number. */
    fun isNewer(candidate: String, current: String): Boolean {
        val a = candidate.removePrefix("v").split(".").map { it.toIntOrNull() ?: 0 }
        val b = current.removePrefix("v").split(".").map { it.toIntOrNull() ?: 0 }
        for (i in 0 until maxOf(a.size, b.size)) {
            val x = a.getOrElse(i) { 0 }
            val y = b.getOrElse(i) { 0 }
            if (x != y) return x > y
        }
        return false
    }

    /** Release notes as short lines: the "- change (hash)" list without Markdown decorations. */
    fun cleanNotes(body: String): String =
        body.lines()
            .map { it.trim() }
            .filter { it.startsWith("- ") || it.startsWith("* ") }
            .map { "• " + it.drop(2).replace(Regex("\\s*\\([0-9a-f]{7,}\\)$"), "") }
            .take(15)
            .joinToString("\n")

    fun check(onResult: (Check) -> Unit) {
        if (!isAvailable) { onResult(Check.Failed("no repository")); return }
        Thread {
            val result = try {
                val request = Request.Builder()
                    .url("https://api.github.com/repos/$repo/releases/latest")
                    .header("Accept", "application/vnd.github+json")
                    .build()
                http.newCall(request).execute().use { response ->
                    when {
                        response.code == 404 -> Check.UpToDate // no releases yet (or a private repository)
                        !response.isSuccessful -> Check.Failed("HTTP ${response.code}")
                        else -> parse(JSONObject(response.body?.string() ?: "{}"))
                    }
                }
            } catch (e: Exception) {
                Check.Failed(e.message ?: e.javaClass.simpleName)
            }
            main.post { onResult(result) }
        }.start()
    }

    private fun parse(json: JSONObject): Check {
        val version = json.optString("tag_name").removePrefix("v")
        val assets = json.optJSONArray("assets") ?: return Check.UpToDate
        for (i in 0 until assets.length()) {
            val asset = assets.optJSONObject(i) ?: continue
            if (asset.optString("name").endsWith(".apk")) {
                // The release may exist before its APK is uploaded (the other app's build): then there is nothing to install yet.
                if (!isNewer(version, BuildConfig.VERSION_NAME)) return Check.UpToDate
                return Check.Newer(Release(version, cleanNotes(json.optString("body")),
                    asset.optString("browser_download_url"), asset.optLong("size")))
            }
        }
        return Check.UpToDate
    }

    /** Downloads the APK into the cache; progress is 0...1 (or -1 when the size is unknown). */
    fun download(context: Context, release: Release, onProgress: (Float) -> Unit, onDone: (File?, String?) -> Unit) {
        val app = context.applicationContext
        Thread {
            var file: File? = null
            var error: String? = null
            try {
                val dir = File(app.cacheDir, "updates").apply { mkdirs(); listFiles()?.forEach { it.delete() } }
                val target = File(dir, "Control4Free-${release.version}.apk")
                http.newCall(Request.Builder().url(release.apkUrl).build()).execute().use { response ->
                    if (!response.isSuccessful) throw IllegalStateException("HTTP ${response.code}")
                    val body = response.body ?: throw IllegalStateException("empty")
                    val total = body.contentLength().takeIf { it > 0 } ?: release.size
                    var done = 0L
                    var lastReport = 0L
                    body.byteStream().use { input ->
                        target.outputStream().use { output ->
                            val buffer = ByteArray(64 * 1024)
                            while (true) {
                                val n = input.read(buffer)
                                if (n < 0) break
                                output.write(buffer, 0, n)
                                done += n
                                val now = System.currentTimeMillis()
                                if (now - lastReport > 100) {
                                    lastReport = now
                                    val p = if (total > 0) done.toFloat() / total else -1f
                                    main.post { onProgress(p) }
                                }
                            }
                        }
                    }
                }
                file = target
            } catch (e: Exception) {
                error = e.message ?: e.javaClass.simpleName
            }
            main.post { onDone(file, error) }
        }.start()
    }

    /** True when the system installer was opened; false when the user must first allow installs from this app. */
    fun install(context: Context, apk: File): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !context.packageManager.canRequestPackageInstalls()) {
            val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${context.packageName}"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try { context.startActivity(intent) } catch (e: ActivityNotFoundException) { /* ignore */ }
            return false
        }
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", apk)
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        try { context.startActivity(intent) } catch (e: ActivityNotFoundException) { return false }
        return true
    }
}
