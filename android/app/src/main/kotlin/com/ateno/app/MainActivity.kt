package com.ateno.app

import android.content.Intent
import android.content.ActivityNotFoundException
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import android.app.AlarmManager
import android.content.Context
import android.provider.Settings
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private companion object {
        const val CHANNEL_NAME = "com.ateno.app/share"
        const val ALARM_CHANNEL = "com.ateno.app/alarm"
        const val APP_UPDATE_CHANNEL = "com.ateno.app/app_update"
        const val METHOD_SHARE_TEXT = "shareText"
        const val METHOD_CAN_SCHEDULE_EXACT = "canScheduleExactAlarms"
        const val METHOD_REQUEST_EXACT = "requestExactAlarmPermission"
        const val ARG_TEXT = "text"
        const val ARG_SUBJECT = "subject"
        const val ARG_TITLE = "title"
    }

    @Suppress("DEPRECATION")
    private fun extractVersionCode(info: PackageInfo): Int {
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }
        return code.toInt()
    }

    @Suppress("DEPRECATION")
    private fun extractSigningSha256(info: PackageInfo): String? {
        val signature = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo ?: return null
            val signers = if (signingInfo.hasMultipleSigners()) {
                signingInfo.apkContentsSigners
            } else {
                signingInfo.signingCertificateHistory
            }
            signers?.firstOrNull()
        } else {
            info.signatures?.firstOrNull()
        } ?: return null

        val digest = MessageDigest.getInstance("SHA-256").digest(signature.toByteArray())
        return digest.joinToString("") { "%02x".format(it) }
    }

    @Suppress("DEPRECATION")
    private fun getSelfPackageInfo(): PackageInfo {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(
                packageName,
                PackageManager.PackageInfoFlags.of(flags.toLong()),
            )
        } else {
            packageManager.getPackageInfo(packageName, flags)
        }
    }

    @Suppress("DEPRECATION")
    private fun getArchivePackageInfo(apkPath: String): PackageInfo? {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageArchiveInfo(
                apkPath,
                PackageManager.PackageInfoFlags.of(flags.toLong()),
            )
        } else {
            packageManager.getPackageArchiveInfo(apkPath, flags)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Share channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    METHOD_SHARE_TEXT -> {
                        val arguments = call.arguments as? Map<*, *>
                        val text = arguments?.get(ARG_TEXT) as? String

                        if (text.isNullOrBlank()) {
                            result.error("invalid_args", "text is required", null)
                            return@setMethodCallHandler
                        }

                        val subject = arguments?.get(ARG_SUBJECT) as? String
                        val title = arguments?.get(ARG_TITLE) as? String
                        val shareIntent = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, text)
                            if (!subject.isNullOrBlank()) putExtra(Intent.EXTRA_SUBJECT, subject)
                            if (!title.isNullOrBlank()) putExtra(Intent.EXTRA_TITLE, title)
                        }

                        try {
                            startActivity(Intent.createChooser(shareIntent, title))
                            result.success(null)
                        } catch (_: ActivityNotFoundException) {
                            result.error("activity_not_found", "No activity found to share content", null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        // Alarm permission channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ALARM_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    METHOD_CAN_SCHEDULE_EXACT -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val alarmManager = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                            result.success(alarmManager.canScheduleExactAlarms())
                        } else {
                            result.success(true)
                        }
                    }
                    METHOD_REQUEST_EXACT -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val intent = Intent(
                                Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM
                            ).apply {
                                data = Uri.fromParts("package", packageName, null)
                            }
                            startActivity(intent)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Custom in-app update channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_UPDATE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInstalledVersionCode" -> {
                        try {
                            result.success(extractVersionCode(getSelfPackageInfo()))
                        } catch (error: Exception) {
                            result.error("VERSION_ERROR", error.message, null)
                        }
                    }
                    "getInstalledAppInfo" -> {
                        try {
                            val info = getSelfPackageInfo()
                            result.success(
                                hashMapOf<String, Any?>(
                                    "packageName" to info.packageName,
                                    "versionName" to (info.versionName ?: ""),
                                    "versionCode" to extractVersionCode(info),
                                    "firstInstallTimeMs" to info.firstInstallTime,
                                    "lastUpdateTimeMs" to info.lastUpdateTime,
                                    "signingCertSha256" to extractSigningSha256(info),
                                )
                            )
                        } catch (error: Exception) {
                            result.error("APP_INFO_ERROR", error.message, null)
                        }
                    }
                    "inspectApkArchive" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "Missing APK path", null)
                            return@setMethodCallHandler
                        }
                        val file = File(path)
                        if (!file.exists()) {
                            result.error("FILE_NOT_FOUND", "APK file not found", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val info = getArchivePackageInfo(file.absolutePath)
                            if (info == null) {
                                result.error("INVALID_APK", "Downloaded file is not a valid Android APK archive.", null)
                                return@setMethodCallHandler
                            }
                            result.success(
                                hashMapOf<String, Any?>(
                                    "packageName" to info.packageName,
                                    "versionName" to (info.versionName ?: ""),
                                    "versionCode" to extractVersionCode(info),
                                    "signingCertSha256" to extractSigningSha256(info),
                                )
                            )
                        } catch (error: Exception) {
                            result.error("INVALID_APK", error.message, null)
                        }
                    }
                    "getDownloadDirectory" -> {
                        try {
                            val dir = File(cacheDir, "updates")
                            if (!dir.exists()) {
                                dir.mkdirs()
                            }
                            result.success(dir.absolutePath)
                        } catch (error: Exception) {
                            result.error("DOWNLOAD_DIR_ERROR", error.message, null)
                        }
                    }
                    "canRequestPackageInstalls" -> {
                        val allowed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(allowed)
                    }
                    "openInstallPermissionSettings" -> {
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName"),
                                )
                                startActivity(intent)
                            }
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("SETTINGS_ERROR", error.message, null)
                        }
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "Missing APK path", null)
                            return@setMethodCallHandler
                        }
                        val file = File(path)
                        if (!file.exists()) {
                            result.error("FILE_NOT_FOUND", "APK file not found", null)
                            return@setMethodCallHandler
                        }
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            result.success("permissionRequired")
                            return@setMethodCallHandler
                        }
                        try {
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file,
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success("installLaunched")
                        } catch (error: Exception) {
                            result.error("INSTALL_ERROR", error.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
