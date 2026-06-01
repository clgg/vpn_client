package com.odt.rocket

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.net.VpnService
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingConnect: MethodChannel.Result? = null
    private var pendingName: String? = null
    private var pendingConfigJson: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestNotificationPermission" -> {
                    requestNotificationPermission()
                    result.success(null)
                }
                "connect" -> connect(call.arguments, result)
                "disconnect" -> {
                    stopService(Intent(this, RocketVpnService::class.java))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun connect(arguments: Any?, result: MethodChannel.Result) {
        val map = arguments as? Map<*, *>
        val name = map?.get("name") as? String ?: "clg 的小火箭"
        val configJson = map?.get("configJson") as? String
        if (configJson.isNullOrBlank()) {
            result.error("empty_config", "配置为空", null)
            return
        }
        val prepareIntent = VpnService.prepare(this)
        if (prepareIntent != null) {
            pendingConnect = result
            pendingName = name
            pendingConfigJson = configJson
            startActivityForResult(prepareIntent, VPN_REQUEST_CODE)
            return
        }
        startRocketVpn(name, configJson)
        result.success(null)
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_REQUEST_CODE)
        }
    }

    private fun startRocketVpn(name: String, configJson: String) {
        val intent = Intent(this, RocketVpnService::class.java).apply {
            putExtra(RocketVpnService.EXTRA_PROFILE_NAME, name)
            putExtra(RocketVpnService.EXTRA_CONFIG_JSON, configJson)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != VPN_REQUEST_CODE) return
        val result = pendingConnect ?: return
        val name = pendingName
        val configJson = pendingConfigJson
        pendingConnect = null
        pendingName = null
        pendingConfigJson = null
        if (resultCode == Activity.RESULT_OK) {
            if (name == null || configJson == null) {
                result.error("empty_config", "配置为空", null)
                return
            }
            startRocketVpn(name, configJson)
            result.success(null)
        } else {
            result.error("vpn_permission_denied", "VPN 权限未授权", null)
        }
    }

    companion object {
        private const val CHANNEL = "com.odt.rocket/vpn"
        private const val VPN_REQUEST_CODE = 2701
        private const val NOTIFICATION_REQUEST_CODE = 2702
    }
}
