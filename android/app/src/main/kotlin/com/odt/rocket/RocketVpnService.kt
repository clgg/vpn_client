package com.odt.rocket

import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager.NameNotFoundException
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.ProxyInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.Process
import android.system.OsConstants
import android.util.Log
import io.nekohasekai.libbox.CommandServer
import io.nekohasekai.libbox.CommandServerHandler
import io.nekohasekai.libbox.ConnectionOwner
import io.nekohasekai.libbox.InterfaceUpdateListener
import io.nekohasekai.libbox.LocalDNSTransport
import io.nekohasekai.libbox.NetworkInterfaceIterator
import io.nekohasekai.libbox.Notification as BoxNotification
import io.nekohasekai.libbox.OverrideOptions
import io.nekohasekai.libbox.PlatformInterface
import io.nekohasekai.libbox.RoutePrefix
import io.nekohasekai.libbox.RoutePrefixIterator
import io.nekohasekai.libbox.StringIterator
import io.nekohasekai.libbox.SystemProxyStatus
import io.nekohasekai.libbox.TunOptions
import io.nekohasekai.libbox.WIFIState
import java.net.Inet6Address
import java.net.InetSocketAddress
import java.net.InetAddress
import java.net.NetworkInterface
import java.security.KeyStore
import java.util.Base64
import kotlin.concurrent.thread
import io.nekohasekai.libbox.NetworkInterface as BoxNetworkInterface

class RocketVpnService :
    VpnService(),
    PlatformInterface,
    CommandServerHandler {
    private var commandServer: CommandServer? = null
    private var fileDescriptor: ParcelFileDescriptor? = null
    private var currentConfigJson: String? = null
    private var currentProfileName: String = "clg 的小火箭"

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        currentProfileName = intent?.getStringExtra(EXTRA_PROFILE_NAME) ?: currentProfileName
        currentConfigJson = intent?.getStringExtra(EXTRA_CONFIG_JSON) ?: currentConfigJson
        startForegroundCompat(buildNotification("连接中"))
        val config = currentConfigJson
        if (config.isNullOrBlank()) {
            Log.e(TAG, "empty sing-box config")
            stopSelf()
            return START_NOT_STICKY
        }
        thread(name = "rocket-sing-box") {
            runCatching {
                Log.i(TAG, "starting sing-box profile=$currentProfileName")
                startOrReload(config)
                val manager = getSystemService(NotificationManager::class.java)
                manager.notify(NOTIFICATION_ID, buildNotification("已连接"))
            }.onFailure {
                Log.e(TAG, "start sing-box", it)
                val manager = getSystemService(NotificationManager::class.java)
                manager.notify(NOTIFICATION_ID, buildNotification("连接失败: ${it.message ?: "unknown"}"))
                stopSelf()
            }
        }
        return START_STICKY
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    override fun onDestroy() {
        closeCore()
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    override fun onRevoke() {
        closeCore()
        stopSelf()
    }

    @Synchronized
    private fun startOrReload(configJson: String) {
        var server = commandServer
        if (server == null) {
            server = CommandServer(this, this)
            server.start()
            commandServer = server
        }
        server.startOrReloadService(configJson, OverrideOptions())
    }

    @Synchronized
    private fun closeCore() {
        val pfd = fileDescriptor
        if (pfd != null) {
            runCatching { pfd.close() }
            fileDescriptor = null
        }
        val server = commandServer
        if (server != null) {
            runCatching { server.closeService() }
            runCatching { server.close() }
            commandServer = null
        }
    }

    override fun serviceStop() {
        closeCore()
        stopSelf()
    }

    override fun serviceReload() {
        currentConfigJson?.let { startOrReload(it) }
    }

    override fun getSystemProxyStatus(): SystemProxyStatus? = null

    override fun setSystemProxyEnabled(isEnabled: Boolean) {
        serviceReload()
    }

    override fun writeDebugMessage(message: String?) {
        Log.d(TAG, message.orEmpty())
    }

    override fun usePlatformAutoDetectInterfaceControl(): Boolean = true

    override fun autoDetectInterfaceControl(fd: Int) {
        protect(fd)
    }

    override fun useProcFS(): Boolean = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q

    override fun openTun(options: TunOptions): Int {
        if (prepare(this) != null) error("android: missing vpn permission")
        val inet4Addresses = options.inet4Address.toRoutePrefixList()
        val inet6Addresses = options.inet6Address.toRoutePrefixList()
        val inet4Routes = options.inet4RouteAddress.toRoutePrefixList()
        val inet6Routes = options.inet6RouteAddress.toRoutePrefixList()
        val inet4RouteRanges = options.inet4RouteRange.toRoutePrefixList()
        val inet6RouteRanges = options.inet6RouteRange.toRoutePrefixList()
        val inet4RouteExcludes = options.inet4RouteExcludeAddress.toRoutePrefixList()
        val inet6RouteExcludes = options.inet6RouteExcludeAddress.toRoutePrefixList()
        val includePackages = options.includePackage.toList()
        val excludePackages = options.excludePackage.toList().toMutableList()
        val dnsServers = listOf(REMOTE_DNS)
        if (includePackages.isEmpty() && packageName !in excludePackages) {
            excludePackages.add(packageName)
        }
        Log.i(
            TAG,
            "openTun mtu=${options.mtu} autoRoute=${options.autoRoute} " +
                "inet4=${inet4Addresses.toLogString()} inet6=${inet6Addresses.toLogString()} " +
                "routes4=${inet4Routes.toLogString()} ranges4=${inet4RouteRanges.toLogString()} " +
                "dns=$dnsServers exclude=$excludePackages include=$includePackages",
        )

        val builder = Builder()
            .setSession(currentProfileName)
            .setMtu(options.mtu)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }

        for (address in inet4Addresses) {
            builder.addAddress(address.address(), address.prefix())
        }

        for (address in inet6Addresses) {
            builder.addAddress(address.address(), address.prefix())
        }

        if (options.autoRoute) {
            for (dnsServer in dnsServers) {
                builder.addDnsServer(dnsServer)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                if (inet4Routes.isNotEmpty()) {
                    inet4Routes.forEach { builder.addRoute(it.toIpPrefix()) }
                } else if (inet4Addresses.isNotEmpty()) {
                    builder.addRoute("0.0.0.0", 0)
                }

                if (inet6Routes.isNotEmpty()) {
                    inet6Routes.forEach { builder.addRoute(it.toIpPrefix()) }
                } else if (inet6Addresses.isNotEmpty()) {
                    builder.addRoute("::", 0)
                }

                inet4RouteExcludes.forEach { builder.excludeRoute(it.toIpPrefix()) }
                inet6RouteExcludes.forEach { builder.excludeRoute(it.toIpPrefix()) }
            } else {
                if (inet4RouteRanges.isEmpty() && inet4Addresses.isNotEmpty()) {
                    builder.addRoute("0.0.0.0", 0)
                }
                for (address in inet4RouteRanges) {
                    builder.addRoute(address.address(), address.prefix())
                }
                if (inet6RouteRanges.isEmpty() && inet6Addresses.isNotEmpty()) {
                    builder.addRoute("::", 0)
                }
                for (address in inet6RouteRanges) {
                    builder.addRoute(address.address(), address.prefix())
                }
            }

            for (packageName in includePackages) {
                try {
                    builder.addAllowedApplication(packageName)
                } catch (error: NameNotFoundException) {
                    Log.e(TAG, "addAllowedApplication", error)
                }
            }
            if (includePackages.isEmpty()) {
                for (packageName in excludePackages) {
                    try {
                        builder.addDisallowedApplication(packageName)
                    } catch (error: NameNotFoundException) {
                        Log.e(TAG, "addDisallowedApplication", error)
                    }
                }
            }
        }

        if (options.isHTTPProxyEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setHttpProxy(
                ProxyInfo.buildDirectProxy(
                    options.httpProxyServer,
                    options.httpProxyServerPort,
                    options.httpProxyBypassDomain.toList(),
                ),
            )
        }

        val pfd = builder.establish() ?: error("android: establish VPN failed")
        fileDescriptor = pfd
        Log.i(TAG, "VPN established fd=${pfd.fd}")
        return pfd.fd
    }

    override fun findConnectionOwner(
        ipProtocol: Int,
        sourceAddress: String,
        sourcePort: Int,
        destinationAddress: String,
        destinationPort: Int,
    ): ConnectionOwner {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            error("android: connection owner is unavailable")
        }
        val connectivity = getSystemService(ConnectivityManager::class.java)
        val uid = connectivity.getConnectionOwnerUid(
            ipProtocol,
            InetSocketAddress(sourceAddress, sourcePort),
            InetSocketAddress(destinationAddress, destinationPort),
        )
        if (uid == Process.INVALID_UID) error("android: connection owner not found")
        val packages = packageManager.getPackagesForUid(uid)
        return ConnectionOwner().also {
            it.userId = uid
            it.userName = packages?.firstOrNull() ?: ""
            it.androidPackageName = packages?.firstOrNull() ?: ""
        }
    }

    override fun startDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
    }

    override fun closeDefaultInterfaceMonitor(listener: InterfaceUpdateListener) {
    }

    override fun getInterfaces(): NetworkInterfaceIterator {
        val connectivity = getSystemService(ConnectivityManager::class.java)
        val networkInterfaces = NetworkInterface.getNetworkInterfaces().toList()
        val interfaces = mutableListOf<BoxNetworkInterface>()
        for (network in connectivity.allNetworks) {
            val linkProperties = connectivity.getLinkProperties(network) ?: continue
            val capabilities = connectivity.getNetworkCapabilities(network) ?: continue
            val name = linkProperties.interfaceName ?: continue
            val networkInterface = networkInterfaces.find { it.name == name } ?: continue
            val boxInterface = BoxNetworkInterface()
            boxInterface.name = name
            boxInterface.dnsServer = StringArray(linkProperties.dnsServers.mapNotNull { it.hostAddress })
            boxInterface.type = when {
                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> 1
                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> 2
                capabilities.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> 3
                else -> 0
            }
            boxInterface.index = networkInterface.index
            runCatching { boxInterface.mtu = networkInterface.mtu }
            boxInterface.addresses = StringArray(
                networkInterface.interfaceAddresses.map {
                    if (it.address is Inet6Address) {
                        "${Inet6Address.getByAddress(it.address.address).hostAddress}/${it.networkPrefixLength}"
                    } else {
                        "${it.address.hostAddress}/${it.networkPrefixLength}"
                    }
                },
            )
            var flags = 0
            if (capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) {
                flags = OsConstants.IFF_UP or OsConstants.IFF_RUNNING
            }
            if (networkInterface.isLoopback) flags = flags or OsConstants.IFF_LOOPBACK
            if (networkInterface.isPointToPoint) flags = flags or OsConstants.IFF_POINTOPOINT
            if (networkInterface.supportsMulticast()) flags = flags or OsConstants.IFF_MULTICAST
            boxInterface.flags = flags
            boxInterface.metered = !capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
            interfaces.add(boxInterface)
        }
        return InterfaceArray(interfaces.iterator())
    }

    override fun underNetworkExtension(): Boolean = false

    override fun includeAllNetworks(): Boolean = false

    override fun clearDNSCache() {
    }

    override fun readWIFIState(): WIFIState? = null

    override fun localDNSTransport(): LocalDNSTransport? = null

    override fun systemCertificates(): StringIterator {
        val certificates = mutableListOf<String>()
        val keyStore = KeyStore.getInstance("AndroidCAStore")
        keyStore.load(null, null)
        val aliases = keyStore.aliases()
        while (aliases.hasMoreElements()) {
            val cert = keyStore.getCertificate(aliases.nextElement())
            certificates.add(
                "-----BEGIN CERTIFICATE-----\n" +
                    Base64.getMimeEncoder(64, "\n".toByteArray()).encodeToString(cert.encoded) +
                    "\n-----END CERTIFICATE-----",
            )
        }
        return StringArray(certificates)
    }

    override fun sendNotification(notification: BoxNotification) {
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(notification.typeID, buildNotification(notification.body ?: notification.title ?: "sing-box"))
    }

    private fun buildNotification(text: String): Notification {
        ensureNotificationChannel(this)
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent ?: Intent(),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
                .setSmallIcon(applicationInfo.icon)
                .setContentTitle("clg 的小火箭")
                .setContentText(text)
                .setContentIntent(pendingIntent)
                .setOngoing(true)
                .build()
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
                .setSmallIcon(applicationInfo.icon)
                .setContentTitle("clg 的小火箭")
                .setContentText(text)
                .setContentIntent(pendingIntent)
                .setOngoing(true)
                .build()
        }
    }

    private class InterfaceArray(private val iterator: Iterator<BoxNetworkInterface>) : NetworkInterfaceIterator {
        override fun hasNext(): Boolean = iterator.hasNext()

        override fun next(): BoxNetworkInterface = iterator.next()
    }

    class StringArray(items: List<String>) : StringIterator {
        private val values = items.toList()
        private var index = 0

        override fun len(): Int = values.size

        override fun hasNext(): Boolean = index < values.size

        override fun next(): String = values[index++]
    }

    private fun io.nekohasekai.libbox.RoutePrefix.toIpPrefix() =
        android.net.IpPrefix(InetAddress.getByName(address()), prefix())

    private fun RoutePrefixIterator.toRoutePrefixList(): List<RoutePrefix> {
        val result = mutableListOf<RoutePrefix>()
        while (hasNext()) {
            result.add(next())
        }
        return result
    }

    private fun StringIterator.toList(): List<String> {
        val result = mutableListOf<String>()
        while (hasNext()) {
            result.add(next())
        }
        return result
    }

    private fun List<RoutePrefix>.toLogString(): String =
        joinToString(prefix = "[", postfix = "]") { "${it.address()}/${it.prefix()}" }

    companion object {
        const val EXTRA_PROFILE_NAME = "profile_name"
        const val EXTRA_CONFIG_JSON = "config_json"
        private const val TAG = "RocketVpnService"
        private const val CHANNEL_ID = "rocket_vpn_status"
        private const val NOTIFICATION_ID = 3273
        private const val REMOTE_DNS = "1.1.1.1"

        fun ensureNotificationChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java)
            val channel = NotificationChannel(
                CHANNEL_ID,
                "VPN 状态",
                NotificationManager.IMPORTANCE_LOW,
            )
            manager.createNotificationChannel(channel)
        }
    }
}
