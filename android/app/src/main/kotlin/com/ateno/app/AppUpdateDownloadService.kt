package com.ateno.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URL
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class AppUpdateDownloadService : Service() {

    companion object {
        const val CHANNEL_ID = "ateno_app_update"
        const val CHANNEL_NAME = "App updates"
        const val NOTIFICATION_ID = 4102
        const val EXTRA_OPEN_UPDATE_INSTALL = "open_update_install"

        private const val ACTION_START = "com.ateno.app.action.START_UPDATE_DOWNLOAD"
        private const val ACTION_CANCEL = "com.ateno.app.action.CANCEL_UPDATE_DOWNLOAD"
        private const val EXTRA_URL = "url"
        private const val EXTRA_DEST = "destinationPath"
        private const val EXTRA_SHA256 = "expectedSha256"
        private const val EXTRA_DISPLAY_VERSION = "displayVersion"
        private const val EXTRA_TAG_NAME = "tagName"
        private const val EXTRA_SIZE_BYTES = "sizeBytes"

        private const val PREFS_NAME = "ateno_app_update_bg_state"
        private const val KEY_STATUS = "status"
        private const val KEY_URL = "url"
        private const val KEY_DEST = "destinationPath"
        private const val KEY_SHA256 = "expectedSha256"
        private const val KEY_DISPLAY_VERSION = "displayVersion"
        private const val KEY_TAG_NAME = "tagName"
        private const val KEY_RECEIVED = "receivedBytes"
        private const val KEY_TOTAL = "totalBytes"
        private const val KEY_ERROR = "errorMessage"
        private const val KEY_UPDATED_AT = "updatedAtMs"

        @Volatile
        var listener: ((Map<String, Any?>) -> Unit)? = null

        @Volatile
        private var currentSnapshot: Map<String, Any?>? = null

        private val cancelRequested = AtomicBoolean(false)

        fun start(
            context: Context,
            url: String,
            destinationPath: String,
            expectedSha256: String,
            displayVersion: String,
            tagName: String?,
            sizeBytes: Long?,
        ) {
            cancelRequested.set(false)
            val intent = Intent(context, AppUpdateDownloadService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_URL, url)
                putExtra(EXTRA_DEST, destinationPath)
                putExtra(EXTRA_SHA256, expectedSha256.lowercase())
                putExtra(EXTRA_DISPLAY_VERSION, displayVersion)
                if (tagName != null) putExtra(EXTRA_TAG_NAME, tagName)
                if (sizeBytes != null && sizeBytes > 0) putExtra(EXTRA_SIZE_BYTES, sizeBytes)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun cancel(context: Context) {
            cancelRequested.set(true)
            val intent = Intent(context, AppUpdateDownloadService::class.java).apply {
                action = ACTION_CANCEL
            }
            context.startService(intent)
        }

        fun currentStatusMap(context: Context): Map<String, Any?> {
            currentSnapshot?.let { return it }
            val prefs = context.applicationContext.getSharedPreferences(
                PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            val status = prefs.getString(KEY_STATUS, "idle") ?: "idle"
            val total = prefs.getLong(KEY_TOTAL, -1L)
            return hashMapOf(
                "status" to status,
                "url" to prefs.getString(KEY_URL, null),
                "destinationPath" to prefs.getString(KEY_DEST, null),
                "expectedSha256" to prefs.getString(KEY_SHA256, null),
                "displayVersion" to prefs.getString(KEY_DISPLAY_VERSION, null),
                "tagName" to prefs.getString(KEY_TAG_NAME, null),
                "receivedBytes" to prefs.getLong(KEY_RECEIVED, 0L),
                "totalBytes" to if (total > 0L) total else null,
                "errorMessage" to prefs.getString(KEY_ERROR, null),
                "updatedAtMs" to prefs.getLong(KEY_UPDATED_AT, 0L),
            )
        }

        fun clearStatus(context: Context) {
            currentSnapshot = null
            context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .clear()
                .apply()
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            nm?.cancel(NOTIFICATION_ID)
        }
    }

    private val executor: ExecutorService = Executors.newSingleThreadExecutor()
    private val isRunning = AtomicBoolean(false)

    @Volatile
    private var activeConnection: HttpURLConnection? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureNotificationChannel()
        when (intent?.action) {
            ACTION_CANCEL -> {
                cancelRequested.set(true)
                try {
                    activeConnection?.disconnect()
                } catch (_: Exception) {
                }
                if (!isRunning.get()) {
                    emitAndPersist(
                        status = "cancelled",
                        url = currentSnapshot?.get("url") as? String,
                        dest = currentSnapshot?.get("destinationPath") as? String,
                        sha = currentSnapshot?.get("expectedSha256") as? String,
                        displayVersion = currentSnapshot?.get("displayVersion") as? String ?: "",
                        tagName = currentSnapshot?.get("tagName") as? String,
                        received = (currentSnapshot?.get("receivedBytes") as? Number)?.toLong() ?: 0L,
                        total = (currentSnapshot?.get("totalBytes") as? Number)?.toLong(),
                        error = null,
                    )
                    stopForegroundCompat()
                    getNotificationManager().cancel(NOTIFICATION_ID)
                    stopSelf(startId)
                }
                return START_NOT_STICKY
            }

            ACTION_START -> {
                val url = intent.getStringExtra(EXTRA_URL)
                val dest = intent.getStringExtra(EXTRA_DEST)
                val sha = intent.getStringExtra(EXTRA_SHA256)
                val displayVersion = intent.getStringExtra(EXTRA_DISPLAY_VERSION) ?: "Ateno update"
                val tagName = intent.getStringExtra(EXTRA_TAG_NAME)
                val sizeExtra = intent.getLongExtra(EXTRA_SIZE_BYTES, -1L)
                val expectedTotal = if (sizeExtra > 0) sizeExtra else null

                if (url.isNullOrBlank() || dest.isNullOrBlank() || sha.isNullOrBlank()) {
                    stopSelf(startId)
                    return START_NOT_STICKY
                }

                // Always promote immediately to foreground when started via startForegroundService.
                startForegroundCompat(
                    buildProgressNotification(
                        displayVersion = displayVersion,
                        received = 0L,
                        total = expectedTotal,
                        verifying = false,
                    )
                )

                if (!isRunning.compareAndSet(false, true)) {
                    return START_NOT_STICKY
                }

                cancelRequested.set(false)
                emitAndPersist(
                    status = "downloading",
                    url = url,
                    dest = dest,
                    sha = sha,
                    displayVersion = displayVersion,
                    tagName = tagName,
                    received = 0L,
                    total = expectedTotal,
                    error = null,
                )

                executor.execute {
                    try {
                        performDownload(
                            url = url,
                            destinationPath = dest,
                            expectedSha256 = sha,
                            displayVersion = displayVersion,
                            tagName = tagName,
                            initialExpectedTotal = expectedTotal,
                        )
                    } finally {
                        isRunning.set(false)
                        stopSelf(startId)
                    }
                }
                return START_NOT_STICKY
            }

            else -> {
                stopSelf(startId)
                return START_NOT_STICKY
            }
        }
    }

    override fun onDestroy() {
        executor.shutdownNow()
        super.onDestroy()
    }

    private fun performDownload(
        url: String,
        destinationPath: String,
        expectedSha256: String,
        displayVersion: String,
        tagName: String?,
        initialExpectedTotal: Long?,
    ) {
        val target = File(destinationPath)
        target.parentFile?.mkdirs()
        val part = File("${target.absolutePath}.part")

        var resumeFrom = 0L
        if (part.exists()) {
            val len = part.length()
            if (len > 0L && (initialExpectedTotal == null || len < initialExpectedTotal)) {
                resumeFrom = len
            } else {
                part.delete()
            }
        }

        var keepPartialOnAbort = false
        var received = resumeFrom
        var effectiveTotal = initialExpectedTotal

        try {
            var connection = openConnection(url, resumeFrom)
            activeConnection = connection

            if (connection.responseCode == 416 && resumeFrom > 0L) {
                connection.disconnect()
                part.delete()
                resumeFrom = 0L
                received = 0L
                connection = openConnection(url, 0L)
                activeConnection = connection
            }

            val code = connection.responseCode
            if (code == 403 || code == 429) {
                throw DownloadException("Download rate limit reached (HTTP $code). Please try again later.")
            }
            if (code == 404) {
                throw DownloadException("APK file not found on server (HTTP 404).")
            }

            val isResumed = resumeFrom > 0L && code == HttpURLConnection.HTTP_PARTIAL
            if (code != HttpURLConnection.HTTP_OK && !isResumed) {
                throw DownloadException("APK download returned HTTP $code.")
            }

            if (!isResumed) {
                if (part.exists()) part.delete()
                received = 0L
            }

            val contentLen = connection.contentLengthLong
            if (effectiveTotal == null && contentLen >= 0L) {
                effectiveTotal = if (isResumed) received + contentLen else contentLen
            }

            val buffer = ByteArray(65536)
            var lastNotifyMs = 0L
            var lastPercent = -1

            connection.inputStream.use { input ->
                FileOutputStream(part, isResumed).use { output ->
                    while (true) {
                        if (cancelRequested.get()) {
                            keepPartialOnAbort = true
                            throw CancelledException()
                        }
                        val read = input.read(buffer)
                        if (read == -1) break
                        if (cancelRequested.get()) {
                            keepPartialOnAbort = true
                            throw CancelledException()
                        }
                        output.write(buffer, 0, read)
                        received += read

                        val nowMs = System.currentTimeMillis()
                        val pct = if (effectiveTotal != null && effectiveTotal > 0L) {
                            ((received * 100L) / effectiveTotal).toInt().coerceIn(0, 100)
                        } else {
                            -1
                        }
                        if (nowMs - lastNotifyMs >= 350L || (pct >= 0 && pct != lastPercent && pct % 2 == 0)) {
                            lastNotifyMs = nowMs
                            lastPercent = pct
                            emitAndPersist(
                                status = "downloading",
                                url = url,
                                dest = destinationPath,
                                sha = expectedSha256,
                                displayVersion = displayVersion,
                                tagName = tagName,
                                received = received,
                                total = effectiveTotal,
                                error = null,
                            )
                            getNotificationManager().notify(
                                NOTIFICATION_ID,
                                buildProgressNotification(
                                    displayVersion = displayVersion,
                                    received = received,
                                    total = effectiveTotal,
                                    verifying = false,
                                ),
                            )
                        }
                    }
                    output.fd.sync()
                }
            }
            connection.disconnect()
            activeConnection = null

            if (cancelRequested.get()) {
                keepPartialOnAbort = true
                throw CancelledException()
            }

            if (effectiveTotal != null && effectiveTotal > 0L && received != effectiveTotal) {
                throw DownloadException("Downloaded APK is incomplete ($received / $effectiveTotal bytes).")
            }

            emitAndPersist(
                status = "verifying",
                url = url,
                dest = destinationPath,
                sha = expectedSha256,
                displayVersion = displayVersion,
                tagName = tagName,
                received = received,
                total = effectiveTotal,
                error = null,
            )
            getNotificationManager().notify(
                NOTIFICATION_ID,
                buildProgressNotification(
                    displayVersion = displayVersion,
                    received = received,
                    total = effectiveTotal,
                    verifying = true,
                ),
            )

            val actualSha = computeSha256(part)
            if (!actualSha.equals(expectedSha256, ignoreCase = true)) {
                part.delete()
                throw DownloadException("Downloaded APK failed SHA-256 verification.")
            }

            if (target.exists()) target.delete()
            if (!part.renameTo(target)) {
                part.copyTo(target, overwrite = true)
                part.delete()
            }

            emitAndPersist(
                status = "completed",
                url = url,
                dest = target.absolutePath,
                sha = expectedSha256,
                displayVersion = displayVersion,
                tagName = tagName,
                received = received,
                total = effectiveTotal ?: received,
                error = null,
            )
            stopForegroundCompat()
            getNotificationManager().notify(
                NOTIFICATION_ID,
                buildReadyNotification(displayVersion),
            )
        } catch (_: CancelledException) {
            keepPartialOnAbort = true
            activeConnection = null
            emitAndPersist(
                status = "cancelled",
                url = url,
                dest = destinationPath,
                sha = expectedSha256,
                displayVersion = displayVersion,
                tagName = tagName,
                received = received,
                total = effectiveTotal,
                error = null,
            )
            stopForegroundCompat()
            getNotificationManager().cancel(NOTIFICATION_ID)
        } catch (err: Exception) {
            activeConnection = null
            val transientNetwork = err is SocketTimeoutException || err is IOException
            if (!keepPartialOnAbort && !transientNetwork) {
                part.delete()
            }
            val message = when {
                err is DownloadException -> err.message ?: "APK download failed."
                err is SocketTimeoutException -> "Timed out while downloading APK."
                err is IOException && cancelRequested.get() -> {
                    emitAndPersist(
                        status = "cancelled",
                        url = url,
                        dest = destinationPath,
                        sha = expectedSha256,
                        displayVersion = displayVersion,
                        tagName = tagName,
                        received = received,
                        total = effectiveTotal,
                        error = null,
                    )
                    stopForegroundCompat()
                    getNotificationManager().cancel(NOTIFICATION_ID)
                    return
                }
                err is IOException -> "Connection lost while downloading APK."
                else -> err.message ?: "Could not download the APK update."
            }
            emitAndPersist(
                status = "error",
                url = url,
                dest = destinationPath,
                sha = expectedSha256,
                displayVersion = displayVersion,
                tagName = tagName,
                received = received,
                total = effectiveTotal,
                error = message,
            )
            stopForegroundCompat()
            getNotificationManager().notify(
                NOTIFICATION_ID,
                buildErrorNotification(message),
            )
        }
    }

    private fun openConnection(urlString: String, resumeFrom: Long): HttpURLConnection {
        var currentUrl = urlString
        var redirects = 0
        while (redirects < 8) {
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                connectTimeout = 20000
                readTimeout = 30000
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "Ateno-Updater/1.0")
                if (resumeFrom > 0L) {
                    setRequestProperty("Range", "bytes=$resumeFrom-")
                }
            }
            val code = conn.responseCode
            if (code == HttpURLConnection.HTTP_MOVED_PERM ||
                code == HttpURLConnection.HTTP_MOVED_TEMP ||
                code == HttpURLConnection.HTTP_SEE_OTHER ||
                code == 307 ||
                code == 308
            ) {
                val location = conn.getHeaderField("Location")
                conn.disconnect()
                if (location.isNullOrBlank()) {
                    throw DownloadException("Redirect missing Location header.")
                }
                currentUrl = URL(URL(currentUrl), location).toString()
                redirects += 1
                continue
            }
            return conn
        }
        throw DownloadException("Too many redirects while downloading APK.")
    }

    private fun computeSha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(65536)
        file.inputStream().use { input ->
            while (true) {
                val read = input.read(buffer)
                if (read == -1) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun emitAndPersist(
        status: String,
        url: String?,
        dest: String?,
        sha: String?,
        displayVersion: String,
        tagName: String?,
        received: Long,
        total: Long?,
        error: String?,
    ) {
        val now = System.currentTimeMillis()
        val snapshot = hashMapOf<String, Any?>(
            "status" to status,
            "url" to url,
            "destinationPath" to dest,
            "expectedSha256" to sha,
            "displayVersion" to displayVersion,
            "tagName" to tagName,
            "receivedBytes" to received,
            "totalBytes" to total,
            "errorMessage" to error,
            "updatedAtMs" to now,
        )
        currentSnapshot = snapshot
        applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_STATUS, status)
            .putString(KEY_URL, url)
            .putString(KEY_DEST, dest)
            .putString(KEY_SHA256, sha)
            .putString(KEY_DISPLAY_VERSION, displayVersion)
            .putString(KEY_TAG_NAME, tagName)
            .putLong(KEY_RECEIVED, received)
            .putLong(KEY_TOTAL, total ?: -1L)
            .putString(KEY_ERROR, error)
            .putLong(KEY_UPDATED_AT, now)
            .apply()
        listener?.invoke(snapshot)
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getNotificationManager()
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Shows progress for in-app Ateno updates"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(channel)
            }
        }
    }

    private fun getNotificationManager(): NotificationManager {
        return getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun stopForegroundCompat() {
        stopForeground(STOP_FOREGROUND_REMOVE)
    }

    private fun openAppPendingIntent(openInstall: Boolean): PendingIntent {
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            if (openInstall) {
                putExtra(EXTRA_OPEN_UPDATE_INSTALL, true)
            }
        }
        return PendingIntent.getActivity(
            this,
            if (openInstall) 2 else 1,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun buildProgressNotification(
        displayVersion: String,
        received: Long,
        total: Long?,
        verifying: Boolean,
    ): Notification {
        val cancelIntent = Intent(this, AppUpdateDownloadService::class.java).apply {
            action = ACTION_CANCEL
        }
        val cancelPending = PendingIntent.getService(
            this,
            3,
            cancelIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_ateno)
            .setContentTitle(if (verifying) "Verifying Ateno update" else "Downloading Ateno update")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openAppPendingIntent(openInstall = false))
            .addAction(0, "Cancel", cancelPending)

        if (verifying) {
            builder
                .setContentText("Checking $displayVersion integrity…")
                .setProgress(0, 0, true)
        } else if (total != null && total > 0L) {
            val pct = ((received * 100L) / total).toInt().coerceIn(0, 100)
            builder
                .setContentText("$displayVersion · $pct% (${formatBytes(received)} / ${formatBytes(total)})")
                .setProgress(100, pct, false)
        } else {
            builder
                .setContentText("$displayVersion · ${formatBytes(received)}")
                .setProgress(0, 0, true)
        }
        return builder.build()
    }

    private fun buildReadyNotification(displayVersion: String): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_ateno)
            .setContentTitle("Ateno update ready")
            .setContentText("$displayVersion downloaded. Tap to install.")
            .setAutoCancel(true)
            .setContentIntent(openAppPendingIntent(openInstall = true))
            .build()
    }

    private fun buildErrorNotification(message: String): Notification {
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_ateno)
            .setContentTitle("Update download failed")
            .setContentText(message)
            .setAutoCancel(true)
            .setContentIntent(openAppPendingIntent(openInstall = false))
            .build()
    }

    private fun formatBytes(bytes: Long): String {
        return if (bytes >= 1024L * 1024L) {
            String.format(Locale.US, "%.1f MB", bytes / (1024.0 * 1024.0))
        } else {
            "${((bytes + 1023L) / 1024L)} KB"
        }
    }

    private class CancelledException : Exception()
    private class DownloadException(message: String) : Exception(message)
}
