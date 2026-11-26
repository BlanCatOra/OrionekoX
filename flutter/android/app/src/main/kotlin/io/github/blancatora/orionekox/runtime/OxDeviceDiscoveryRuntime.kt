package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.net.Network
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.annotation.ChecksSdkIntAtLeast
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.Inet6Address
import java.net.InetAddress
import java.util.ArrayDeque

/** 通过 Android DNS-SD 查找 Harness 服务，每次扫描最多等待四秒。 */
class OxDeviceDiscoveryRuntime internal constructor(
    private val nsd: NsdManager?,
    private val main: Handler,
    private val sdkInt: Int,
) {
    constructor(context: Context) : this(
        nsdFor(context), Handler(Looper.getMainLooper()), Build.VERSION.SDK_INT,
    )

    data class Device(val name: String, val host: String, val port: Int)

    private data class ServiceKey(val name: String, val network: Network?)
    private class Service(val key: ServiceKey, val info: NsdServiceInfo) {
        var device: Device? = null
    }

    private var active: Scan? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(nsd != null)
            "discover" -> {
                active?.finish()
                if (nsd == null) {
                    result.success(emptyList<Map<String, Any>>())
                } else {
                    val scan = Scan(nsd, result)
                    active = scan
                    scan.start()
                }
            }
            else -> result.notImplemented()
        }
    }

    private inner class Scan(
        private val manager: NsdManager,
        private val result: MethodChannel.Result,
    ) : NsdManager.DiscoveryListener {
        private val services = linkedMapOf<ServiceKey, Service>()
        private val pending = ArrayDeque<Service>()
        private var resolving: Resolution? = null
        private val deadline = Runnable { finish() }
        private var waitingForResolver = false
        private val retry = Runnable {
            waitingForResolver = false
            resolveNext()
        }

        fun start() {
            main.postDelayed(deadline, SCAN_TIMEOUT_MS)
            try {
                manager.discoverServices(SERVICE_TYPE.removeSuffix("."), NsdManager.PROTOCOL_DNS_SD, this)
            } catch (_: RuntimeException) {
                finish(stopDiscovery = false)
            }
        }

        // NSD 回调和定时器在主线程按扫描归属处理。
        private fun onMain(action: () -> Unit) {
            main.post { if (active === this) action() }
        }

        override fun onDiscoveryStarted(serviceType: String) = Unit

        override fun onServiceFound(info: NsdServiceInfo) = onMain {
            val key = serviceKey(info) ?: return@onMain
            if (key in services) return@onMain
            val service = Service(key, info)
            services[key] = service
            pending.addLast(service)
            resolveNext()
        }

        override fun onServiceLost(info: NsdServiceInfo) = onMain {
            val key = serviceKey(info) ?: return@onMain
            services.remove(key)?.let(pending::remove)
        }

        override fun onDiscoveryStopped(serviceType: String) = onMain { finish(stopDiscovery = false) }

        override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) =
            onMain { finish(stopDiscovery = false) }

        override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) = Unit

        @Suppress("DEPRECATION")
        private fun resolveNext() {
            if (active !== this || resolving != null || waitingForResolver) return
            val service = pending.pollFirst() ?: return
            val lookup = Resolution(service)
            resolving = lookup
            try {
                manager.resolveService(service.info, lookup)
            } catch (_: RuntimeException) {
                lookup.onResolveFailed(service.info, NsdManager.FAILURE_INTERNAL_ERROR)
            }
        }

        private inner class Resolution(private val service: Service) : NsdManager.ResolveListener {
            override fun onResolveFailed(info: NsdServiceInfo, errorCode: Int) =
                complete(null, errorCode)

            override fun onServiceResolved(info: NsdServiceInfo) = complete(info, null)

            private fun complete(info: NsdServiceInfo?, error: Int?) = onMain {
                if (resolving !== this) return@onMain
                resolving = null
                if (services[service.key] === service) {
                    if (error == NsdManager.FAILURE_ALREADY_ACTIVE) {
                        // 旧版 Android 在上一轮的解析结束前只接受一个请求。
                        pending.addFirst(service)
                        waitingForResolver = true
                        main.postDelayed(retry, RESOLVE_RETRY_MS)
                        return@onMain
                    }
                    service.device = info?.let { deviceOf(service.key.name, it) }
                    if (service.device == null) services.remove(service.key)
                }
                resolveNext()
            }
        }

        fun finish(stopDiscovery: Boolean = true) {
            if (active !== this) return
            active = null
            main.removeCallbacks(deadline)
            main.removeCallbacks(retry)
            if (stopDiscovery) {
                try {
                    manager.stopServiceDiscovery(this)
                } catch (_: RuntimeException) {
                    // 系统已释放本轮发现监听器。
                }
            }
            val lookup = resolving
            if (isAtLeast(34) && lookup != null) {
                try {
                    manager.stopServiceResolution(lookup)
                } catch (_: RuntimeException) {
                    // 解析可能已结束，回调仍在排队。
                }
            }
            resolving = null
            val devices = services.values.mapNotNull { it.device }.distinct().sortedBy { it.name }
            services.clear()
            pending.clear()
            result.success(devices.map { mapOf("name" to it.name, "host" to it.host, "port" to it.port) })
        }
    }

    private fun serviceKey(info: NsdServiceInfo): ServiceKey? {
        val name = info.serviceName?.takeIf { it.isNotBlank() } ?: return null
        if (!isHarnessType(info.serviceType)) return null
        return ServiceKey(name, if (isAtLeast(33)) info.network else null)
    }

    @Suppress("DEPRECATION")
    private fun deviceOf(name: String, info: NsdServiceInfo): Device? {
        // Android 的解析回调可能在服务类型前加点。
        val type = info.serviceType
        if (!type.isNullOrEmpty() && !isHarnessType(type.removePrefix("."))) return null
        if (!name.equals(info.serviceName, ignoreCase = true) || info.port !in 1..65535) return null
        val host = if (isAtLeast(34)) {
            info.hostAddresses.firstOrNull(::isUsableAddress)
        } else {
            info.host?.takeIf(::isUsableAddress)
        }
        return Device(name, host?.hostAddress ?: return null, info.port)
    }

    @ChecksSdkIntAtLeast(parameter = 0)
    private fun isAtLeast(api: Int): Boolean = sdkInt >= api

    companion object {
        const val CHANNEL = "orionekox/discovery"
        const val SERVICE_TYPE = "_ox-harness._tcp."
        const val SCAN_TIMEOUT_MS = 4000L
        private const val RESOLVE_RETRY_MS = 200L

        private fun isHarnessType(type: String?): Boolean =
            SERVICE_TYPE.removeSuffix(".").equals(type?.removeSuffix("."), ignoreCase = true)

        private fun isUsableAddress(address: InetAddress): Boolean =
            !address.isAnyLocalAddress && !address.isMulticastAddress &&
                (address !is Inet6Address || !address.isLinkLocalAddress || address.scopeId > 0)

        private fun nsdFor(context: Context): NsdManager? = try {
            context.applicationContext.getSystemService(Context.NSD_SERVICE) as? NsdManager
        } catch (_: RuntimeException) {
            null
        }
    }
}
