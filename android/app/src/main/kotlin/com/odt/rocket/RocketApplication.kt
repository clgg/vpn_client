package com.odt.rocket

import android.os.Build
import io.flutter.app.FlutterApplication
import io.nekohasekai.libbox.Libbox
import io.nekohasekai.libbox.SetupOptions
import java.io.File
import java.util.Locale

class RocketApplication : FlutterApplication() {
    override fun onCreate() {
        super.onCreate()
        Libbox.setLocale(Locale.getDefault().toLanguageTag().replace("-", "_"))
        val workingDir = getExternalFilesDir(null) ?: filesDir
        Libbox.setup(
            SetupOptions().also {
                it.basePath = filesDir.path
                it.workingPath = workingDir.path
                it.tempPath = cacheDir.path
                it.fixAndroidStack = true
                it.logMaxLines = 300
                it.debug = BuildConfig.DEBUG
            },
        )
        Libbox.redirectStderr(File(workingDir, "sing-box-stderr.log").path)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            RocketVpnService.ensureNotificationChannel(this)
        }
    }
}
