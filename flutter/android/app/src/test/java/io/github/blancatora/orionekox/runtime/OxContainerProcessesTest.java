package io.github.blancatora.orionekox.runtime;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.mockStatic;
import static org.mockito.Mockito.when;

import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.content.res.AssetManager;
import android.os.Handler;
import android.system.Os;

import org.junit.Assume;
import org.junit.Before;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import org.mockito.MockedStatic;

import java.io.BufferedReader;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.function.BooleanSupplier;

public class OxContainerProcessesTest {
    @Rule public final TemporaryFolder temp = new TemporaryFolder();
    private final File bin = new File(System.getenv().getOrDefault("OX_TEST_CONTAINER_SYSTEM_BIN", "/usr/bin"));
    private int parent;

    @Before public void requireLinuxProcessTools() throws IOException {
        Assume.assumeTrue(new File("/proc/self/stat").isFile());
        parent = Integer.parseInt(Files.readSymbolicLink(Path.of("/proc/self")).toString());
        for (String tool : List.of("setsid", "sh", "sleep")) Assume.assumeTrue(new File(bin, tool).canExecute());
    }

    private OxContainerProcesses processes(int sdk) {
        return new OxContainerProcesses(sdk, bin, parent);
    }

    private static String line(Process child) throws IOException {
        return new BufferedReader(new InputStreamReader(child.getInputStream(), StandardCharsets.UTF_8)).readLine();
    }

    private static ProcessBuilder script(String body, String... arguments) {
        var cmd = new ArrayList<>(List.of("/bin/sh", "-c", body, "child"));
        cmd.addAll(List.of(arguments));
        return new ProcessBuilder(cmd);
    }

    private static void until(BooleanSupplier condition) throws Exception {
        long start = System.nanoTime();
        while (!condition.getAsBoolean() && System.nanoTime() - start < TimeUnit.SECONDS.toNanos(5)) {
            Thread.sleep(10);
        }
        assertTrue(condition.getAsBoolean());
    }

    // 只读取测试进程自己回报的 PID。僵尸进程已停止执行，等待系统回收退出状态。
    private static boolean executing(long pid) {
        try {
            String stat = Files.readString(Path.of("/proc", Long.toString(pid), "stat"));
            return stat.charAt(stat.lastIndexOf(')') + 2) != 'Z';
        } catch (IOException gone) {
            return false;
        }
    }

    @Test public void timeoutDoesNotConsumeStdinOrLoseTheExitCode() throws Exception {
        for (int sdk : List.of(24, 25, 26)) {
            var ops = processes(sdk);
            Process child = ops.start(script("IFS= read -r line; printf '%s' \"$line\"; exit 7"), false);
            try {
                assertTrue(ops.isAlive(child));
                assertFalse(ops.waitFor(child, 0));
                assertFalse(ops.waitFor(child, 35));
                child.getOutputStream().write("bridge input\n".getBytes(StandardCharsets.UTF_8));
                child.getOutputStream().close();
                assertTrue(ops.waitFor(child, 3000));
                assertFalse(ops.isAlive(child));
                assertTrue(ops.waitFor(child, 0));
                assertEquals(7, child.exitValue());
                assertEquals("bridge input", new String(child.getInputStream().readAllBytes(), StandardCharsets.UTF_8));
            } finally {
                ops.terminate(child);
                ops.terminate(child);
            }
        }
    }

    @Test public void bridgeDiscardsFullStderrAndPreservesLiteralArguments() throws Exception {
        final String marker = "ready $value ' \" ; * spaces";
        for (int sdk : List.of(24, 25, 26)) {
            var ops = processes(sdk);
            Process child = ops.start(script("/usr/bin/head -c 262144 /dev/zero >&2; printf '%s' \"$1\"", marker), true);
            try {
                assertTrue(ops.waitFor(child, 4000));
                assertEquals(0, child.exitValue());
                assertEquals(marker, new String(child.getInputStream().readAllBytes(), StandardCharsets.UTF_8));
                assertEquals(0, child.getErrorStream().readAllBytes().length);
            } finally {
                ops.terminate(child);
            }
        }
    }

    @Test public void interruptionEndsOnlyTheWaiter() throws Exception {
        var ops = processes(24);
        Process child = ops.start(script("exec /bin/cat"), false);
        AtomicBoolean interrupted = new AtomicBoolean();
        Thread waiter = new Thread(() -> {
            try {
                ops.waitFor(child, Long.MAX_VALUE);
            } catch (InterruptedException expected) {
                interrupted.set(true);
            }
        });
        try {
            waiter.start();
            until(() -> waiter.getState() == Thread.State.TIMED_WAITING);
            waiter.interrupt();
            waiter.join(2000);
            assertFalse(waiter.isAlive());
            assertTrue(interrupted.get());
            assertTrue(ops.isAlive(child));
        } finally {
            waiter.interrupt();
            ops.terminate(child);
        }
    }

    @Test public void legacyTerminationKillsOnlyItsOwnStubbornGroup() throws Exception {
        for (int sdk : List.of(24, 25)) {
            var ops = processes(sdk);
            Process sibling = ops.start(script("exec /bin/cat"), false);
            Process owned = ops.start(script(
                    "trap '' TERM; /bin/sleep 30 & worker=$!; printf '%s %s %s\\n' \"$PPID\" \"$$\" \"$worker\"; wait \"$worker\""), false);
            try {
                String[] ids = line(owned).split(" ");
                long supervisor = Long.parseLong(ids[0]), command = Long.parseLong(ids[1]), worker = Long.parseLong(ids[2]);
                for (long pid : List.of(command, worker)) {
                    String stat = Files.readString(Path.of("/proc", Long.toString(pid), "stat"));
                    String[] fields = stat.substring(stat.lastIndexOf(')') + 2).split(" ");
                    assertEquals(supervisor, Long.parseLong(fields[2])); // pgrp
                    assertEquals(supervisor, Long.parseLong(fields[3])); // session
                }
                ops.terminate(owned);
                assertFalse(ops.isAlive(owned));
                until(() -> !executing(command) && !executing(worker));
                assertTrue(ops.isAlive(sibling));
                sibling.getOutputStream().write("sibling\n".getBytes(StandardCharsets.UTF_8));
                sibling.getOutputStream().close();
                assertTrue(ops.waitFor(sibling, 2000));
                assertEquals("sibling", line(sibling));
            } finally {
                ops.terminate(owned);
                ops.terminate(sibling);
            }
        }
    }

    @Test public void rejectedSupervisorCannotStartTheCommand() throws Exception {
        Path marker = temp.getRoot().toPath().resolve("ran");
        var ops = new OxContainerProcesses(25, bin, 0);
        Process child = ops.start(script("touch \"$1\"", marker.toString()), false);
        try {
            assertTrue(ops.waitFor(child, 2000));
            assertEquals(125, child.exitValue());
            assertFalse(Files.exists(marker));
        } finally {
            ops.terminate(child);
        }
    }

    @Test public void modernTerminationForcesACommandThatIgnoresTerm() throws Exception {
        var ops = processes(26);
        Process child = ops.start(script("trap '' TERM; printf 'ready\\n'; exec /bin/sleep 30"), false);
        try {
            assertEquals("ready", line(child));
            ops.terminate(child);
            assertFalse(ops.isAlive(child));
            assertEquals(137, child.exitValue());
        } finally {
            ops.terminate(child);
        }
    }

    @Test public void supervisorRequiresBothItsOwnSessionAndProcessGroup() throws Exception {
        Path tools = temp.newFolder("tools").toPath();
        Path setsid = tools.resolve("setsid");
        Files.writeString(setsid, "#!/bin/sh\nexec \"$@\"\n");
        assertTrue(setsid.toFile().setExecutable(true));
        Files.createSymbolicLink(tools.resolve("sh"), new File(bin, "sh").toPath());
        Files.createSymbolicLink(tools.resolve("sleep"), new File(bin, "sleep").toPath());
        Path marker = temp.getRoot().toPath().resolve("ran");
        var ops = new OxContainerProcesses(24, tools.toFile(), parent);
        Process child = ops.start(script("touch \"$1\"", marker.toString()), false);
        // 等待短命令自然退出后检查结果。
        assertTrue(ops.waitFor(child, 3000));
        assertEquals(125, child.exitValue());
        assertFalse(Files.exists(marker));
        ops.terminate(child);
    }

    @Test public void retryKeepsTheOriginalCommandWorkingDirectoryAndEnvironment() throws Exception {
        var ops = processes(25);
        var builder = script("printf '%s\\n' \"$OX_TEST_ARG\"; pwd");
        builder.directory(temp.getRoot());
        builder.environment().put("OX_TEST_ARG", "local value");
        var args = List.copyOf(builder.command());
        for (int i = 0; i < 2; i++) {
            Process child = ops.start(builder, false);
            try {
                assertTrue(ops.waitFor(child, 3000));
                assertEquals(0, child.exitValue());
                assertEquals("local value\n" + temp.getRoot().getCanonicalPath() + "\n",
                        new String(child.getInputStream().readAllBytes(), StandardCharsets.UTF_8));
                assertEquals(args, builder.command());
            } finally {
                ops.terminate(child);
            }
        }
    }

    private Context containerContext() throws Exception {
        File files = temp.newFolder("files"), libs = temp.newFolder("libs");
        var app = mock(ApplicationInfo.class);
        app.nativeLibraryDir = libs.getAbsolutePath();
        var context = mock(Context.class);
        when(context.getApplicationInfo()).thenReturn(app);
        when(context.getFilesDir()).thenReturn(files);
        Path root = files.toPath().resolve("ubuntu-rootfs/usr/bin");
        Files.createDirectories(root);
        Path dash = Files.writeString(root.resolve("dash"), "#!/bin/sh\nexec /bin/sh \"$@\"\n");
        assertTrue(dash.toFile().setExecutable(true));
        Files.createFile(libs.toPath().resolve("libproot-loader.so"));
        Path proot = libs.toPath().resolve("libproot.so");
        Files.writeString(proot, "#!/bin/sh\nwhile [ \"$#\" -gt 0 ]; do\n"
                + " case \"$1\" in -c) shift; exec /bin/sh -c \"$1\" ;; -i) exec /bin/cat ;; esac\n"
                + " shift\ndone\nexit 127\n");
        assertTrue(proot.toFile().setExecutable(true));
        return context;
    }

    private static boolean threadExists(String name) {
        return Thread.getAllStackTraces().keySet().stream().anyMatch(thread -> name.equals(thread.getName()));
    }

    private static MockedStatic<Os> hostRename() {
        MockedStatic<Os> os = mockStatic(Os.class);
        os.when(() -> Os.rename(anyString(), anyString())).thenAnswer(call -> {
            Files.move(Path.of(call.<String>getArgument(0)), Path.of(call.<String>getArgument(1)),
                    StandardCopyOption.REPLACE_EXISTING);
            return null;
        });
        return os;
    }

    private static void supplyBridgeAsset(Context ctx) throws IOException {
        var assets = mock(AssetManager.class);
        when(ctx.getAssets()).thenReturn(assets);
        when(assets.open(anyString())).thenAnswer(call -> new ByteArrayInputStream(new byte[] {1}));
    }

    @Test public void commandTimeoutAndConcurrentReleaseCleanUpOutputAndShell() throws Exception {
        var runtime = new OxContainerRuntime(containerContext(), processes(24), mock(Handler.class));
        try (MockedStatic<Os> os = mockStatic(Os.class)) {
            os.when(() -> Os.link(anyString(), anyString())).thenAnswer(call -> {
                Files.createLink(Path.of(call.<String>getArgument(1)), Path.of(call.<String>getArgument(0)));
                return null;
            });
            var tempDirectory = runtime.runCommand("printf '%s' \"$TMPDIR\"", 3000);
            assertEquals(tempDirectory.toString(), true, tempDirectory.get("ok"));
            assertEquals("/tmp", tempDirectory.get("output"));
            var normal = runtime.runCommand("printf 'complete'; exit 9", 3000);
            assertEquals(9, normal.get("exit"));
            assertEquals("complete", normal.get("output"));
            var timeout = runtime.runCommand("trap '' TERM; printf 'partial'; exec /bin/sleep 30", 300);
            assertEquals(false, timeout.get("ok"));
            assertEquals(-1, timeout.get("exit"));
            assertEquals("partial", timeout.get("output"));
            assertEquals("命令超时（300ms）", timeout.get("error"));
            assertTrue(runtime.start());
            assertTrue(runtime.isRunning());
            Path marker = temp.getRoot().toPath().resolve("command.pid");
            String quoted = "'" + marker.toString().replace("'", "'\"'\"'") + "'";
            FutureTask<Map<String, Object>> running = new FutureTask<>(() ->
                    runtime.runCommand("trap '' TERM; printf '%s' \"$$\" >" + quoted + "; exec /bin/sleep 30", 60000));
            new Thread(running).start();
            until(() -> marker.toFile().length() > 0);
            long pid = Long.parseLong(Files.readString(marker));
            runtime.release();
            assertEquals(false, running.get(5, TimeUnit.SECONDS).get("ok"));
            until(() -> !executing(pid) && !threadExists("ox-container-output") && !threadExists("ox-container-shell"));
            assertFalse(runtime.isRunning());
            assertFalse(runtime.start());
        } finally {
            runtime.release();
        }
    }

    @Test public void closingDuringBridgeStartupReturnsBeforeForcedCleanup() throws Exception {
        var ctx = containerContext();
        supplyBridgeAsset(ctx);
        var root = new File(ctx.getFilesDir(), "ubuntu-rootfs");
        Path marker = temp.getRoot().toPath().resolve("bridge.pid");
        var bridge = new OxContainerHarnessBridge(ctx, () -> root, command ->
                script("trap '' TERM; printf '%s' \"$$\" >\"$1\"; exec /bin/sleep 30", marker.toString()), processes(25));
        FutureTask<Map<String, String>> starting = new FutureTask<>(() -> {
            try (MockedStatic<Os> os = hostRename()) {
                return bridge.ensureStarted();
            }
        });
        try {
            new Thread(starting).start();
            until(() -> marker.toFile().length() > 0 && threadExists("ox-container-harness"));
            long pid = Long.parseLong(Files.readString(marker));
            bridge.close();
            bridge.close();
            assertTrue(executing(pid));
            assertTrue(starting.get(6, TimeUnit.SECONDS).containsKey("error"));
            until(() -> !executing(pid) && !threadExists("ox-container-harness") && !threadExists("ox-container-harness-stop"));
            assertTrue(bridge.ensureStarted().containsKey("error"));
        } finally {
            bridge.close();
        }
    }

    @Test public void bridgeFindsPythonInGuestPathAfterInstallation() throws Exception {
        var ctx = containerContext();
        supplyBridgeAsset(ctx);
        var root = new File(ctx.getFilesDir(), "ubuntu-rootfs");
        Path commands = temp.newFolder("guest-bin").toPath();
        Path token = root.toPath().resolve("root/.orionekox-harness/bridge-token");
        var bridge = new OxContainerHarnessBridge(ctx, () -> root, command -> {
            var builder = new ProcessBuilder(command);
            builder.environment().put("PATH", commands.toString());
            builder.environment().put("OX_TEST_TOKEN_FILE", token.toString());
            return builder;
        }, processes(26));
        try (MockedStatic<Os> os = hostRename()) {
            assertTrue(bridge.ensureStarted().get("error").contains("python3 --version"));
            Path python = Files.writeString(commands.resolve("python3"),
                    "#!/bin/sh\n[ \"$1\" = -c ] || exit 7\n"
                    + "[ \"$3\" = /root/.orionekox-harness/claude-site ] || exit 7\n"
                    + "[ \"$4\" = /root/.orionekox-harness/bridge.py ] || exit 7\n"
                    + "printf fixture >\"$OX_TEST_TOKEN_FILE\"\nprintf '{\"port\":8765}\\n'\n/bin/cat >/dev/null\n");
            assertTrue(python.toFile().setExecutable(true));
            assertEquals("http://127.0.0.1:8765", bridge.ensureStarted().get("endpoint"));
        } finally {
            bridge.close();
        }
    }

    @Test public void runningBridgeReusesItsReadyPortAndStopsOnStdinEof() throws Exception {
        var ctx = containerContext();
        supplyBridgeAsset(ctx);
        var root = new File(ctx.getFilesDir(), "ubuntu-rootfs");
        Path token = root.toPath().resolve("root/.orionekox-harness/bridge-token");
        for (int sdk : List.of(25, 26)) {
            AtomicInteger starts = new AtomicInteger();
            Path stopped = temp.getRoot().toPath().resolve("stopped-" + sdk);
            var bridge = new OxContainerHarnessBridge(ctx, () -> root, command -> {
                starts.incrementAndGet();
                return script("printf 'fixture' >\"$1\"; printf '{\"port\":8765}\\n'; "
                                      + "/bin/cat >/dev/null; printf 'stopped' >\"$2\"",
                        token.toString(), stopped.toString());
            }, processes(sdk));
            try (MockedStatic<Os> os = hostRename()) {
                var first = bridge.ensureStarted();
                assertEquals("http://127.0.0.1:8765", first.get("endpoint"));
                assertEquals("fixture", first.get("token"));
                assertEquals(first, bridge.ensureStarted());
                assertEquals(1, starts.get());
            } finally {
                bridge.close();
            }
            until(() -> stopped.toFile().length() > 0 && !threadExists("ox-container-harness-stop"));
            assertEquals("stopped", Files.readString(stopped));
        }
    }
}
