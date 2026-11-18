package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.net.InetAddress
import java.util.Collections

/**
 * 局域网设备发现。
 *
 * 对应 Dart 侧 `ox_device_discovery.dart` 的 `orionekox/discovery`。
 *
 * ## 为什么在这里重写
 *
 * 原生 `org.telegram.ox.OxDeviceDiscovery` 在 `TMessagesProj` 模块里，
 * 而 Flutter 工程的 `settings.gradle` 只 include 了 `:terminalnative`
 * （`TMessagesProj_Terminal`）。那个类在编译时不可见。
 *
 * 本类按原生实现逐条对齐：同样的服务类型、同样的 NSD 流程、
 * 同样的 host 解析（API 34 起 `getHost()` 废弃，改用 `getHostAddresses()`）、
 * 同样的失败不抛异常。
 *
 * ## 能力
 *
 * 只做一次有界扫描：4 秒后统一返回，避免无限等待。
 * 不支持 NSD 时 `isSupported` 返回 false，`discover` 返回空列表——
 * 不伪造设备。
 */
class OxDeviceDiscoveryRuntime(private val context: Context) {

    private val nsd: NsdManager? = try {
        context.applicationContext.getSystemService(Context.NSD_SERVICE) as? NsdManager
    } catch (t: Throwable) {
        null
    }

    private val main = Handler(Looper.getMainLooper())
    private val found = LinkedHashMap<String, Device>()
    private var discovery: NsdManager.DiscoveryListener? = null
    private var running = false

    /** 发现到的一台设备。 */
    data class Device(val name: String, val host: String, val port: Int)

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(nsd != null)
            "discover" -> discover(result)
            else -> result.notImplemented()
        }
    }

    /**
     * 一次有界扫描。
     *
     * 4 秒后无论发现多少都返回；期间收集到的设备按名字排序。
     * 重复调用会先停掉上一次。
     */
    private fun discover(result: MethodChannel.Result) {
        stop()
        if (nsd == null) {
            result.success(emptyList<Map<String, Any>>())
            return
        }
        found.clear()
        running = true
        val finished = java.util.concurrent.atomic.AtomicBoolean(false)

        val done = Runnable {
            if (finished.compareAndSet(false, true)) {
                stop()
                result.success(deviceMaps())
            }
        }
        main.postDelayed(done, SCAN_TIMEOUT_MS)

        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(serviceType: String) {}

            override fun onServiceFound(info: NsdServiceInfo) {
                if (SERVICE_TYPE != info.serviceType) return
                resolve(info)
            }

            override fun onServiceLost(info: NsdServiceInfo) {
                main.post { found.remove(info.serviceName) }
            }

            override fun onDiscoveryStopped(serviceType: String) {}

            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                running = false
                // 启动失败：提前返回已收集的（通常为空），不等满 4 秒。
                main.post {
                    if (finished.compareAndSet(false, true)) {
                        main.removeCallbacks(done)
                        result.success(deviceMaps())
                    }
                }
            }

            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {
                running = false
            }
        }
        discovery = listener
        try {
            nsd.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, listener)
        } catch (t: Throwable) {
            running = false
            if (finished.compareAndSet(false, true)) {
                main.removeCallbacks(done)
                result.success(emptyList<Map<String, Any>>())
            }
        }
    }

    /** 解析一个服务，拿到 host 与 port。失败静默——设备可能在忙。 */
    private fun resolve(info: NsdServiceInfo) {
        val manager = nsd ?: return
        try {
            manager.resolveService(info, object : NsdManager.ResolveListener {
                override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
                    // 解析失败不报错，下次发现会重试。
                }

                override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                    val host = hostOf(serviceInfo) ?: return
                    if (serviceInfo.port <= 0) return
                    val device = Device(serviceInfo.serviceName, host, serviceInfo.port)
                    main.post { found[device.name] = device }
                }
            })
        } catch (t: Throwable) {
            // 解析异常不影响其他设备。
        }
    }

    /**
     * 从 NsdServiceInfo 取主机地址。
     *
     * API 34 起 `getHost()` 废弃，用 `getHostAddresses()`。
     */
    private fun hostOf(info: NsdServiceInfo): String? {
        if (Build.VERSION.SDK_INT >= 34) {
            try {
                val addrs: List<InetAddress>? = info.hostAddresses
                val first = addrs?.firstOrNull()
                val h = first?.hostAddress
                if (!h.isNullOrEmpty()) return h
            } catch (t: Throwable) {
                // 落到旧 API
            }
        }
        try {
            val a = info.host
            val h = a?.hostAddress
            if (!h.isNullOrEmpty()) return h
        } catch (t: Throwable) {
            // 没有地址
        }
        return null
    }

    /** 当前发现的设备，按名字排序。 */
    private fun deviceMaps(): List<Map<String, Any>> {
        val list = found.values.toMutableList()
        Collections.sort(list) { a, b -> a.name.compareTo(b.name) }
        return list.map {
            mapOf(
                "name" to it.name,
                "host" to it.host,
                "port" to it.port,
            )
        }
    }

    /** 停止发现。 */
    private fun stop() {
        running = false
        val d = discovery
        discovery = null
        if (nsd != null && d != null) {
            try {
                nsd.stopServiceDiscovery(d)
            } catch (t: Throwable) {
                // 已经停了
            }
        }
    }

    companion object {
        const val CHANNEL = "orionekox/discovery"

        /** bridge 侧注册的服务类型。 */
        const val SERVICE_TYPE = "_orionekox-harness._tcp."

        /** 有界扫描时长。 */
        const val SCAN_TIMEOUT_MS = 4000L
    }
}
