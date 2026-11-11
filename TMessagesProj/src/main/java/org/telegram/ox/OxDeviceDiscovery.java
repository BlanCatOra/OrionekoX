package org.telegram.ox;

import android.content.Context;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

public final class OxDeviceDiscovery {

    /** 服务类型。bridge 侧注册这个类型。 */
    public static final String SERVICE_TYPE = "_orionekox-harness._tcp.";

    /** 发现到的一台设备。 */
    public static final class Device {
        /** 服务名（通常是主机名）。 */
        @NonNull public final String name;
        /** 主机地址（IP 或 .local）。 */
        @NonNull public final String host;
        /** 端口。 */
        public final int port;

        Device(@NonNull String name, @NonNull String host, int port) {
            this.name = name;
            this.host = host;
            this.port = port;
        }

        /** 拼成 {@code http://host:port}，直接能填进 harnessEndpoint。 */
        @NonNull
        public String endpoint() {
            return "http://" + host + ":" + port;
        }

        @NonNull
        @Override
        public String toString() {
            return name + " · " + endpoint();
        }
    }

    /** 发现回调。 */
    public interface Listener {
        /** 设备列表变了（新增或移除）。 */
        void onChanged(@NonNull List<Device> devices);
        /** 出错（权限不足、服务不可用等）。 */
        void onError(@NonNull String message);
    }

    @Nullable private final NsdManager nsd;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Map<String, Device> found = new LinkedHashMap<>();
    @Nullable private Listener listener;
    @Nullable private NsdManager.DiscoveryListener discovery;
    private boolean running;

    public OxDeviceDiscovery(@NonNull Context context) {
        NsdManager m = null;
        try {
            m = (NsdManager) context.getApplicationContext()
                    .getSystemService(Context.NSD_SERVICE);
        } catch (Throwable ignored) {
            // 某些精简 ROM 没有 NSD 服务
        }
        this.nsd = m;
    }

    /** 系统有没有 NSD 服务。没有时 UI 应提示「本机不支持局域网发现」。 */
    public boolean isSupported() {
        return nsd != null;
    }

    /** 开始发现。重复调用无副作用。 */
    public void start(@NonNull Listener l) {
        this.listener = l;
        if (nsd == null) {
            l.onError("本机没有局域网发现服务（NsdManager 不可用）");
            return;
        }
        if (running) return;
        running = true;
        found.clear();

        discovery = new NsdManager.DiscoveryListener() {
            @Override public void onDiscoveryStarted(@NonNull String serviceType) { }

            @Override public void onServiceFound(@NonNull NsdServiceInfo info) {
                // 只认我们自己的服务类型
                if (!SERVICE_TYPE.equals(info.getServiceType())) return;
                resolve(info);
            }

            @Override public void onServiceLost(@NonNull NsdServiceInfo info) {
                main.post(() -> {
                    if (found.remove(info.getServiceName()) != null) publish();
                });
            }

            @Override public void onDiscoveryStopped(@NonNull String serviceType) { }

            @Override public void onStartDiscoveryFailed(@NonNull String serviceType, int errorCode) {
                running = false;
                main.post(() -> {
                    Listener ll = listener;
                    if (ll != null) ll.onError("启动发现失败（错误码 " + errorCode + "）");
                });
            }

            @Override public void onStopDiscoveryFailed(@NonNull String serviceType, int errorCode) {
                running = false;
            }
        };

        try {
            nsd.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, discovery);
        } catch (Throwable t) {
            running = false;
            l.onError("启动发现失败：" + t.getClass().getSimpleName());
        }
    }

    /** 解析一个服务，拿到 host 和 port。 */
    private void resolve(@NonNull NsdServiceInfo info) {
        if (nsd == null) return;
        try {
            nsd.resolveService(info, new NsdManager.ResolveListener() {
                @Override public void onResolveFailed(@NonNull NsdServiceInfo i, int errorCode) {
                    // 解析失败不报错——设备可能在忙，下次发现会重试
                }

                @Override public void onServiceResolved(@NonNull NsdServiceInfo i) {
                    String host = hostOf(i);
                    if (host == null || i.getPort() <= 0) return;
                    Device d = new Device(i.getServiceName(), host, i.getPort());
                    main.post(() -> {
                        found.put(d.name, d);
                        publish();
                    });
                }
            });
        } catch (Throwable ignored) {
            // 解析异常不影响其他设备
        }
    }

    /** 从 NsdServiceInfo 取主机地址。API 34 起 getHost() 废弃，用 getHostAddresses()。 */
    @Nullable
    private static String hostOf(@NonNull NsdServiceInfo info) {
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                // API 34 起 getHostAddresses() 返回 List<InetAddress>
                java.util.List<java.net.InetAddress> addrs = info.getHostAddresses();
                if (addrs != null && !addrs.isEmpty() && addrs.get(0) != null) {
                    String h = addrs.get(0).getHostAddress();
                    if (h != null && !h.isEmpty()) return h;
                }
            }
        } catch (Throwable ignored) {
            // 落到旧 API
        }
        try {
            java.net.InetAddress a = info.getHost();
            if (a != null) {
                String h = a.getHostAddress();
                if (h != null && !h.isEmpty()) return h;
            }
        } catch (Throwable ignored) {
            // 没有地址
        }
        return null;
    }

    private void publish() {
        Listener l = listener;
        if (l == null) return;
        l.onChanged(current());
    }

    /** 当前发现的设备（按名字排序，稳定）。 */
    @NonNull
    public List<Device> current() {
        List<Device> out = new ArrayList<>(found.values());
        Collections.sort(out, (a, b) -> a.name.compareTo(b.name));
        return out;
    }

    /** 停止发现。 */
    public void stop() {
        running = false;
        listener = null;
        if (nsd != null && discovery != null) {
            try {
                nsd.stopServiceDiscovery(discovery);
            } catch (Throwable ignored) {
                // 已经停了
            }
        }
        discovery = null;
        found.clear();
    }

    /** 是否正在发现。 */
    public boolean isRunning() {
        return running;
    }

    /**
     * 手动加一台设备（用户知道 IP 但 mDNS 没广播时用）。
     *
     * @param name 显示名
     * @param host IP 或主机名
     * @param port 端口
     */
    public void addManual(@NonNull String name, @NonNull String host, int port) {
        if (host.isEmpty() || port <= 0) return;
        Device d = new Device(name.isEmpty() ? host : name, host, port);
        found.put(d.name, d);
        publish();
    }
}
