package com.unicornsonlsd.finamp

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.content.pm.PackageInfoCompat
import androidx.lifecycle.lifecycleScope
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.security.MessageDigest

class CarUpdateProvider : FileProvider()

fun MainActivity.registerCarUpdater(engine: FlutterEngine) {
    MethodChannel(engine.dartExecutor.binaryMessenger, "dev.caramp/updates")
        .setMethodCallHandler { call, result ->
            if (call.method != "install") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val apk = File(cacheDir, "car-updates/update.apk")
            lifecycleScope.launch {
                try {
                    withContext(Dispatchers.IO) {
                        verifyUpdate(apk, call.argument<Int>("build")!!, call.argument<String>("digest")!!)
                    }
                    if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")))
                        result.success(false)
                    } else {
                        val uri = FileProvider.getUriForFile(this@registerCarUpdater, "$packageName.updates", apk)
                        startActivity(Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        })
                        result.success(true)
                    }
                } catch (e: Exception) {
                    result.error("UPDATE", e.message ?: "Android could not open the installer.", null)
                }
            }
        }
}

// GET_SIGNATURES also works on the Android 7 and 8 head units supported by this build.
@Suppress("DEPRECATION")
private fun MainActivity.verifyUpdate(apk: File, build: Int, digest: String) {
    val sha = MessageDigest.getInstance("SHA-256")
    apk.inputStream().use { input ->
        val buffer = ByteArray(128 * 1024)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            sha.update(buffer, 0, count)
        }
    }
    require(sha.digest().joinToString("") { "%02x".format(it) } == digest) {
        "The APK checksum did not match GitHub. Download again."
    }
    val installed = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
    val update = packageManager.getPackageArchiveInfo(apk.path, PackageManager.GET_SIGNATURES)
        ?: error("Android could not read the downloaded APK.")
    require(update.packageName == packageName &&
        !installed.signatures.isNullOrEmpty() && installed.signatures.contentEquals(update.signatures)) {
        "This APK has a different app ID or signing key. Your installation was left unchanged."
    }
    require(PackageInfoCompat.getLongVersionCode(update) == build.toLong() &&
        build > PackageInfoCompat.getLongVersionCode(installed)) {
        "The APK version does not match the advertised upgrade."
    }
}
