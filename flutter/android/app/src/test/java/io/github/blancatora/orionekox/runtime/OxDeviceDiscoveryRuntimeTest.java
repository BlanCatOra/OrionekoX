package io.github.blancatora.orionekox.runtime;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.verifyNoMoreInteractions;
import static org.mockito.Mockito.when;

import android.net.Network;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Handler;

import org.junit.Before;
import org.junit.Test;

import java.net.Inet6Address;
import java.net.InetAddress;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;

import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

@SuppressWarnings("deprecation")
public class OxDeviceDiscoveryRuntimeTest {
    private static final String TYPE = "_ox-harness._tcp";
    private static final long TIMEOUT = OxDeviceDiscoveryRuntime.SCAN_TIMEOUT_MS;
    private final NsdManager nsd = mock(NsdManager.class);
    private final Handler main = mock(Handler.class);
    private final List<NsdManager.DiscoveryListener> scans = new ArrayList<>();
    private final List<String> queryTypes = new ArrayList<>();
    private final List<Lookup> lookups = new ArrayList<>();
    private final List<Scheduled> scheduled = new ArrayList<>();
    private OxDeviceDiscoveryRuntime runtime;
    private long now;

    private record Lookup(NsdServiceInfo info, NsdManager.ResolveListener listener) {}
    private record Scheduled(long time, Runnable action) {}

    @Before public void setUp() {
        doAnswer(call -> {
            scans.add(call.getArgument(2));
            queryTypes.add(call.getArgument(0));
            return null;
        }).when(nsd).discoverServices(anyString(), eq(NsdManager.PROTOCOL_DNS_SD), any());
        doAnswer(call -> {
            lookups.add(new Lookup(call.getArgument(0), call.getArgument(1)));
            return null;
        }).when(nsd).resolveService(any(), any());
        when(main.post(any())).thenAnswer(call ->
                scheduled.add(new Scheduled(now, call.getArgument(0))));
        when(main.postDelayed(any(), anyLong())).thenAnswer(call ->
                scheduled.add(new Scheduled(now + call.<Long>getArgument(1), call.getArgument(0))));
        doAnswer(call -> {
            Runnable action = call.getArgument(0);
            scheduled.removeIf(task -> task.action == action);
            return null;
        }).when(main).removeCallbacks(any());
        runtime = new OxDeviceDiscoveryRuntime(nsd, main, 34);
    }

    private void advance(long elapsed) {
        long end = now + elapsed;
        while (true) {
            Scheduled next = scheduled.stream()
                    .min(Comparator.comparingLong(Scheduled::time)).orElse(null);
            if (next == null || next.time > end) break;
            scheduled.remove(next);
            now = next.time;
            next.action.run();
        }
        now = end;
    }

    private MethodChannel.Result discover() {
        MethodChannel.Result result = mock(MethodChannel.Result.class);
        runtime.handle(new MethodCall("discover", null), result);
        return result;
    }

    private static NsdServiceInfo service(String name, String type) {
        NsdServiceInfo info = mock(NsdServiceInfo.class);
        when(info.getServiceName()).thenReturn(name);
        when(info.getServiceType()).thenReturn(type);
        return info;
    }

    private void found(NsdManager.DiscoveryListener scan, NsdServiceInfo info) {
        scan.onServiceFound(info);
        advance(0);
    }

    private void resolved(int index, int port, InetAddress... hosts) {
        Lookup lookup = lookups.get(index);
        // Android 的旧解析回调在服务类型前加点。
        NsdServiceInfo info = service(lookup.info.getServiceName(), "." + TYPE);
        when(info.getHostAddresses()).thenReturn(List.of(hosts));
        when(info.getHost()).thenReturn(hosts.length == 0 ? null : hosts[0]);
        when(info.getPort()).thenReturn(port);
        lookup.listener.onServiceResolved(info);
        advance(0);
    }

    private static Map<String, Object> device(String name, InetAddress host, int port) {
        return Map.of("name", name, "host", host.getHostAddress(), "port", port);
    }

    private static void reply(MethodChannel.Result result, List<?> expected) {
        verify(result).success(expected);
        verifyNoMoreInteractions(result);
    }

    @Test public void filtersFoundAndLostByHarnessTypeWithEitherTrailingDot() throws Exception {
        MethodChannel.Result result = discover();
        NsdManager.DiscoveryListener scan = scans.get(0);
        assertTrue(List.of(TYPE, TYPE + ".").contains(queryTypes.get(0)));
        for (String other : List.of("_http._tcp.", "_ox-harness._udp.", "_ox-harness-old._tcp.",
                "_orionekox-harness._tcp.")) {
            found(scan, service("Alpha", other));
        }
        assertTrue(lookups.isEmpty());
        InetAddress address = InetAddress.getByName("192.0.2.23");
        found(scan, service("Zulu", "_OX-HARNESS._TCP"));
        resolved(0, 9010, address);
        found(scan, service("Alpha", TYPE + "."));
        resolved(1, 9011, address);
        scan.onServiceLost(service("Alpha", "_http._tcp."));
        advance(TIMEOUT);
        reply(result, List.of(device("Alpha", address, 9011), device("Zulu", address, 9010)));
        verify(nsd).stopServiceDiscovery(scan);
    }

    @Test public void replacedScanReturnsItsSnapshotAndItsCallbacksCannotStopTheNewScan() throws Exception {
        MethodChannel.Result first = discover();
        NsdManager.DiscoveryListener old = scans.get(0);
        Runnable oldDeadline = scheduled.get(0).action;
        InetAddress address = InetAddress.getByName("192.0.2.8");
        found(old, service("First", TYPE + "."));
        resolved(0, 4001, address);
        found(old, service("Late", TYPE + "."));
        advance(1000);
        old.onServiceFound(service("Queued", TYPE + "."));
        MethodChannel.Result second = discover();
        NsdManager.DiscoveryListener current = scans.get(1);
        reply(first, List.of(device("First", address, 4001)));
        verify(nsd).stopServiceDiscovery(old);
        verify(nsd).stopServiceResolution(lookups.get(1).listener);

        found(current, service("Current", TYPE + "."));
        resolved(2, 4002, address);
        resolved(1, 4003, address);
        old.onServiceFound(service("Delayed", TYPE));
        old.onServiceLost(service("Current", TYPE));
        old.onStartDiscoveryFailed(TYPE, NsdManager.FAILURE_INTERNAL_ERROR);
        old.onStopDiscoveryFailed(TYPE, NsdManager.FAILURE_INTERNAL_ERROR);
        old.onDiscoveryStopped(TYPE);
        oldDeadline.run();
        advance(TIMEOUT - 1000);
        assertEquals(3, lookups.size());
        verifyNoInteractions(second);
        verify(nsd, never()).stopServiceDiscovery(current);
        advance(1000);
        reply(second, List.of(device("Current", address, 4002)));
    }

    @Test public void lostAndFoundAgainIgnoresPreviousResolutionOfTheSameName() throws Exception {
        MethodChannel.Result result = discover();
        NsdManager.DiscoveryListener scan = scans.get(0);
        InetAddress address = InetAddress.getByName("192.0.2.15");
        found(scan, service("Desk", TYPE + "."));
        scan.onServiceLost(service("Desk", TYPE + "."));
        found(scan, service("Desk", TYPE + "."));
        assertEquals(1, lookups.size());
        resolved(0, 7001, address);
        resolved(1, 7002, address);
        found(scan, service("Removed", TYPE));
        resolved(2, 7003, address);
        scan.onServiceLost(service("Removed", TYPE));
        advance(TIMEOUT);
        reply(result, List.of(device("Desk", address, 7002)));
    }

    @Test public void firstDeadlineCannotStopARescanInProgress() {
        discover();
        advance(1000);
        MethodChannel.Result second = discover();
        NsdManager.DiscoveryListener current = scans.get(1);
        advance(TIMEOUT - 1000);
        verify(nsd, never()).stopServiceDiscovery(current);
        verifyNoInteractions(second);
        advance(1000);
        verify(nsd).stopServiceDiscovery(current);
        reply(second, List.of());
    }

    @Test public void departedServiceCannotReturnThroughAnOutstandingResolution() throws Exception {
        MethodChannel.Result result = discover();
        NsdManager.DiscoveryListener scan = scans.get(0);
        NsdServiceInfo service = service("Departed", TYPE + ".");
        found(scan, service);
        scan.onServiceLost(service);
        resolved(0, 8765, InetAddress.getByName("192.0.2.22"));
        advance(TIMEOUT);
        reply(result, List.of());
    }

    @Test public void queuedServicesContinueAfterAResolveFailure() throws Exception {
        MethodChannel.Result result = discover();
        NsdManager.DiscoveryListener scan = scans.get(0);
        NsdServiceInfo first = service("First", TYPE + ".");
        found(scan, first);
        found(scan, service("Second", TYPE + "."));
        assertEquals(1, lookups.size());
        lookups.get(0).listener.onResolveFailed(first, NsdManager.FAILURE_INTERNAL_ERROR);
        advance(0);
        InetAddress address = InetAddress.getByName("192.0.2.11");
        resolved(1, 8100, address);
        found(scan, first);
        resolved(2, 8101, address);
        advance(TIMEOUT);
        reply(result, List.of(device("First", address, 8101), device("Second", address, 8100)));
    }

    @Test public void timeoutCompletesOnceEvenWhileAnotherResolutionIsBusy() {
        MethodChannel.Result result = discover();
        NsdServiceInfo info = service("Busy", TYPE + ".");
        found(scans.get(0), info);
        advance(TIMEOUT - 1);
        lookups.get(0).listener.onResolveFailed(info, NsdManager.FAILURE_ALREADY_ACTIVE);
        advance(1);
        reply(result, List.of());
        advance(TIMEOUT);
        assertEquals(1, lookups.size());
        assertTrue(scheduled.isEmpty());
    }

    @Test public void legacyResolverQueuesHostsAndRetriesWhenPreviousScanIsStillResolving() throws Exception {
        runtime = new OxDeviceDiscoveryRuntime(nsd, main, 29);
        MethodChannel.Result old = discover();
        found(scans.get(0), service("Old", TYPE));
        MethodChannel.Result result = discover();
        reply(old, List.of());
        NsdManager.DiscoveryListener scan = scans.get(1);
        NsdServiceInfo first = service("Bravo", TYPE);
        found(scan, first);
        found(scan, first);
        found(scan, service("Alpha", TYPE + "."));
        assertEquals(2, lookups.size());
        Lookup busy = lookups.get(1);
        busy.listener.onResolveFailed(busy.info, NsdManager.FAILURE_ALREADY_ACTIVE);
        InetAddress address = InetAddress.getByName("2001:db8::12");
        resolved(0, 8000, address);
        advance(1000);
        assertEquals(3, lookups.size());
        assertSame(first, lookups.get(2).info);
        resolved(2, 8001, address);
        resolved(3, 8002, address);
        advance(TIMEOUT);
        reply(result, List.of(device("Alpha", address, 8002), device("Bravo", address, 8001)));
        verify(nsd, never()).stopServiceResolution(any());
    }

    @Test public void scopedIpv6AndOtherUsableAddressesSurviveInvalidRecords() throws Exception {
        MethodChannel.Result result = discover();
        NsdManager.DiscoveryListener scan = scans.get(0);
        InetAddress unspecified = InetAddress.getByName("::");
        InetAddress multicast = InetAddress.getByName("ff02::1");
        InetAddress unscoped = InetAddress.getByName("fe80::100");
        InetAddress scoped = Inet6Address.getByAddress(null, unscoped.getAddress(), 7);
        InetAddress global = InetAddress.getByName("2001:db8::14");

        found(scan, service("Link", TYPE + "."));
        resolved(0, 8443, unspecified, multicast, unscoped, scoped);
        found(scan, service("Global", TYPE + "."));
        resolved(1, 8444, global);
        found(scan, service("Invalid", TYPE + "."));
        resolved(2, 8445, unscoped);
        found(scan, service("Port", TYPE + "."));
        resolved(3, 65536, global);
        advance(TIMEOUT);
        reply(result, List.of(device("Global", global, 8444), device("Link", scoped, 8443)));
    }

    @Test public void losingOneNetworkKeepsTheSameServiceNameOnAnother() throws Exception {
        MethodChannel.Result result = discover();
        NsdManager.DiscoveryListener scan = scans.get(0);
        NsdServiceInfo wifi = service("Desk", TYPE + ".");
        NsdServiceInfo ethernet = service("Desk", TYPE + ".");
        when(wifi.getNetwork()).thenReturn(mock(Network.class));
        when(ethernet.getNetwork()).thenReturn(mock(Network.class));
        InetAddress address = InetAddress.getByName("192.0.2.18");
        found(scan, wifi);
        resolved(0, 8000, address);
        found(scan, ethernet);
        resolved(1, 8001, address);
        scan.onServiceLost(wifi);
        advance(TIMEOUT);
        reply(result, List.of(device("Desk", address, 8001)));
    }

    @Test public void startFailureCompletesOnlyOnceWithoutStoppingAnUnregisteredListener() {
        MethodChannel.Result result = discover();
        NsdManager.DiscoveryListener scan = scans.get(0);
        scan.onStartDiscoveryFailed(TYPE, NsdManager.FAILURE_INTERNAL_ERROR);
        advance(0);
        verify(result).success(List.of());
        scan.onStartDiscoveryFailed(TYPE, NsdManager.FAILURE_INTERNAL_ERROR);
        advance(TIMEOUT);
        verifyNoMoreInteractions(result);
        verify(nsd, never()).stopServiceDiscovery(scan);
    }

    @Test public void unsupportedAndSynchronousStartFailureCompleteImmediately() {
        runtime = new OxDeviceDiscoveryRuntime(null, main, 34);
        reply(discover(), List.of());
        runtime = new OxDeviceDiscoveryRuntime(nsd, main, 34);
        doThrow(new SecurityException()).when(nsd).discoverServices(anyString(), anyInt(), any());
        MethodChannel.Result result = discover();
        advance(TIMEOUT);
        reply(result, List.of());
        assertTrue(scheduled.isEmpty());
    }
}
