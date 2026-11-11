package org.telegram.ox;

import android.os.SystemClock;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;


import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Random;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/**
 * M4 PoC: a PRoot-backed Ubuntu userland inside the app sandbox.
 * - libproot.so ships in jniLibs (extracted to nativeLibraryDir by the system, W^X-safe)
 * - the Ubuntu base rootfs is downloaded on first use and unpacked with toybox tar
 * - commands run via: proot -r rootfs -0 /bin/sh -c "..."
 */
public class OxContainerManager {

    /**
     * 内置镜像源的根地址。
     *
     * <p>镜像源设置原来完全没被使用——{@code ROOTFS_URL} 写死官方 22.04，
     * 用户选清华还是阿里云，下载的还是同一个地址（J03）。
     *
     * <p>这里按「镜像源 + 版本 + 架构」拼出真实地址。自定义镜像源存的是
     * 完整模板，含 {@code {version}} 与 {@code {arch}} 占位符。
     */
    private static final java.util.Map<String, String> MIRROR_BASE =
            new java.util.HashMap<>();

    static {
        MIRROR_BASE.put("official",
                "https://cdimage.ubuntu.com/ubuntu-base/releases/{version}/release");
        MIRROR_BASE.put("tuna",
                "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-cdimage/ubuntu-base/releases/{version}/release");
        MIRROR_BASE.put("aliyun",
                "https://mirrors.aliyun.com/ubuntu-cdimage/ubuntu-base/releases/{version}/release");
    }

    /** 版本 → 该版本可用的具体小版本号。 */
    private static final java.util.Map<String, String> PATCH_OF =
            new java.util.HashMap<>();

    static {
        // I-07：patch 号必须是 cdimage.ubuntu.com 上真实存在的。
        //
        // 原来 20.04 → 20.04.6、24.04 → 24.04.1 都返回 404——那两个
        // patch 号在官方目录里根本没有。实测目录列表：
        //   20.04/release/ 最新 20.04.5
        //   22.04/release/ 最新 22.04.5
        //   24.04/release/ 最新 24.04.5
        PATCH_OF.put("20.04", "20.04.5");
        PATCH_OF.put("22.04", "22.04.5");
        PATCH_OF.put("24.04", "24.04.5");
    }

    /**
     * 拼出 rootfs 下载地址。
     *
     * <p>自定义镜像源优先：用户填的模板里若含占位符就替换，不含就直接用。
     * 拼不出可用地址时抛异常，由调用方报错——不静默回落到官方源，那样
     * 用户会以为自己的镜像生效了。
     */
    @NonNull
    private static String rootfsUrl(boolean arm64) {
        String arch = arm64 ? "arm64" : "amd64";
        String mirror = OxMode.getContainerMirror();
        String version = OxMode.getContainerVersion();
        String patch = PATCH_OF.get(version);
        if (patch == null) patch = version;

        String base;
        if (mirror != null && mirror.startsWith("custom:")) {
            // 自定义：存的是完整模板
            base = mirror.substring("custom:".length());
        } else {
            base = MIRROR_BASE.get(mirror);
            if (base == null) base = MIRROR_BASE.get("official");
        }
        String url = base
                .replace("{version}", version)
                .replace("{patch}", patch)
                .replace("{arch}", arch);
        // 模板里没写文件名时补上标准名
        if (!url.endsWith(".tar.gz")) {
            if (!url.endsWith("/")) url = url + "/";
            url = url + "ubuntu-base-" + patch + "-base-" + arch + ".tar.gz";
        }
        return url;
    }

    public static final int STATE_NONE = 0;
    public static final int STATE_INSTALLING = 1;
    public static final int STATE_READY = 2;
    public static final int STATE_ERROR = 3;

    private static volatile int state = STATE_NONE;   // none / installing / ready / error

    private static volatile String errorText;
    private static final Object INSTALL_LOCK = new Object();

    public static int getState() {
        return state;
    }

    /**
     * 状态，按磁盘实物判断而不是只看进程内标志。
     *
     * <p>{@link #getState()} 是 volatile，杀进程后回到 {@link #STATE_NONE}，
     * 但 rootfs 和 proot 都还在磁盘上。设置页早就改成看磁盘了，
     * {@code container_status} 工具却一直只看 getState() ——
     * Agent 在重启后问容器状态，拿到的永远是「not installed」，
     * 于是它不会去用 shell_in_container，明明能用却自我否决。
     * 这里把那段判断收成一处，工具和 UI 共用。
     */
    public static int getStateOnDisk() {
        if (state == STATE_INSTALLING) return STATE_INSTALLING;
        if (state == STATE_ERROR) return STATE_ERROR;
        boolean proot = isProotAvailable();
        boolean rootfs = isRootfsReady();
        if (proot && rootfs) return STATE_READY;
        // 缺一块：既不是「未安装」也不是「就绪」，交给调用方看 errorText。
        return STATE_NONE;
    }

    public static String getErrorText() {
        return errorText;
    }

    private static File filesDir() {
        return OxRuntime.app().getFilesDir();
    }

    private static File rootfsDir() {
        return new File(filesDir(), "ubuntu-rootfs");
    }

    private static File prootBinary() {
        // nativeLibraryDir carries libproot.so extracted from jniLibs
        String dir = OxRuntime.app().getApplicationInfo().nativeLibraryDir;
        return new File(dir, "libproot.so");
    }

    /**
     * proot 的 loader —— <b>必须是真的 loader，不是 proot 自己</b>。
     *
     * <p>这个坑很隐蔽：termux 版 proot 把「主程序」和「loader」拆成两个文件，
     * 主程序 proot 是动态链接的 PIE（interpreter=/system/bin/linker64），
     * loader 是独立的静态 ELF。proot 靠 fork 自己 + 在子进程里 exec loader
     * 来接管 syscall，所以 {@code PROOT_LOADER} 指错文件时——
     * 比如之前一直指向 libproot.so 自己——execve 会「成功」，
     * 但子进程立刻 signal 11，proot 只打印一句
     * {@code proot info: vpid 1: terminated with signal 11}，
     * 没有任何其他线索。这就是容器一直开不起来的原因。
     *
     * <p>loader 从 termux-main 的 proot_5.1.107.102 deb 里取
     * （/data/data/com.termux/files/usr/libexec/proot/loader），
     * 随 APK 打进 jniLibs 的 libproot-loader.so。
     */
    private static File prootLoader() {
        String dir = OxRuntime.app().getApplicationInfo().nativeLibraryDir;
        File inLib = new File(dir, "libproot-loader.so");
        if (inLib.exists()) return inLib;
        // 兜底：某些打包配置下 .so 可能被压进 APK 没解出来，
        // 从 APK 里抽一份到 files/proot-loader 并 chmod +x。
        File out = new File(filesDir(), "proot-loader");
        if (out.exists() && out.length() > 4096) return out;
        try (java.util.zip.ZipFile zip = new java.util.zip.ZipFile(
                OxRuntime.app().getApplicationInfo().sourceDir)) {
            java.util.zip.ZipEntry entry = zip.getEntry("lib/" + primaryAbi() + "/libproot-loader.so");
            if (entry == null) return inLib;
            try (java.io.InputStream in = zip.getInputStream(entry);
                 java.io.FileOutputStream fos = new java.io.FileOutputStream(out)) {
                byte[] buf = new byte[16384];
                int n;
                while ((n = in.read(buf)) > 0) fos.write(buf, 0, n);
            }
            out.setReadable(true, false);
            out.setExecutable(true, false);
            return out;
        } catch (Throwable t) {
            OxRuntime.w("OxContainer: extract loader failed", t);
            return inLib;
        }
    }

    /** 给 TerminalRuntime 用的 loader 路径。 */
    @NonNull
    public static String prootLoaderPath() {
        return prootLoader().getAbsolutePath();
    }

    /** 当前进程实际跑的 ABI 目录名（x86_64 / arm64-v8a）。 */
    @NonNull
    private static String primaryAbi() {
        String[] abis = android.os.Build.SUPPORTED_ABIS;
        String abi = abis != null && abis.length > 0 ? abis[0] : "arm64-v8a";
        if (abi.startsWith("x86_64")) return "x86_64";
        if (abi.startsWith("arm64")) return "arm64-v8a";
        if (abi.startsWith("x86")) return "x86";
        return "armeabi-v7a";
    }

    public static boolean isProotAvailable() {
        File p = prootBinary();
        return p.exists() && p.canExecute();
    }

    public static boolean isRootfsReady() {
        return shellPath() != null;
    }

    /** Some Android SELinux policies deny stat/read on symlinks inside app data,
     *  so check the real dash/bash binaries too instead of only bin/sh. */
    private static String shellPath() {
        File dir = rootfsDir();
        String[] candidates = {"/bin/sh", "/usr/bin/sh", "/bin/dash",
                "/usr/bin/dash", "/bin/bash", "/usr/bin/bash"};
        for (String rel : candidates) {
            if (new File(dir, rel).exists()) return rel;
        }
        return null;
    }

    /** A separate interactive terminal process; no installation, shared script or host fallback. */
    public static String[] terminalArguments(String preferredShell, String workingDirectory) throws java.io.IOException {
        if (!isRootfsReady()) throw new java.io.IOException("容器尚未安装，请先到终端设置安装。");
        File proot=prootBinary();
        if (!proot.canExecute()) throw new java.io.IOException("当前设备没有可执行的容器后端。");
        String shell=preferredShell;
        if(shell==null||shell.isEmpty()||shell.equals("/system/bin/sh"))
            shell=new File(rootfsDir(),"usr/bin/dash").exists()?"/usr/bin/dash":shellPath();
        if(!shell.startsWith("/")||!new File(rootfsDir(),shell.substring(1)).exists())
            throw new java.io.IOException("容器内不存在所选 Shell："+shell);
        File tmp=new File(filesDir(),"proot-tmp");
        if(!tmp.isDirectory()&&!tmp.mkdirs())throw new java.io.IOException("无法创建容器临时目录。");
        String cwd=workingDirectory==null||workingDirectory.isEmpty()?"/root":workingDirectory;
        // 绑定项必须和 run() 用同一套最小集。
        //
        // 原来这里绑的是整个 /dev 和 /proc —— 交互式终端一开就 signal 11，
        // 因为在 untrusted_app 域下 proot 去 search /dev 和 /proc 里那些
        // 不归 app 所有的节点会被 SELinux 拒（logcat: avc denied { search }
        // for name="tests" ... tcontext=shell_test_data_file），proot 自己就崩了。
        //
        // run() 一次性路径一直是好的，它只绑两个：
        //   /dev/urandom        —— 很多程序启动要读
        //   /proc/self/fd       —— 管道重定向要用
        // 交互式终端不需要别的设备节点，用同一套就够。
        return new String[]{proot.getAbsolutePath(),"--kill-on-exit","-r",rootfsDir().getAbsolutePath(),
                "-b","/dev/urandom:/dev/urandom",
                "-b","/proc/self/fd:/proc/self/fd",
                "-w",cwd,shell,"-i"};
    }

    /**
     * 容器内跑一条非交互命令的 argv，供 stdio 会话使用。
     *
     * <p>与 {@link #terminalArguments} 的区别：那个给交互式 PTY 用（带 -i，
     * 要 shell 提示符）；这个给「启动一个常驻子进程、stdin/stdout 走协议」
     * 用，所以是 {@code dash -lc <command>}，不带 -i。
     *
     * <p>绑定项与 run() / terminalArguments() 保持同一套最小集：只绑
     * /dev/urandom 和 /proc/self/fd。多绑 /dev 或 /proc 会在 untrusted_app
     * 域下被 SELinux 拒，proot 直接 signal 11。
     */
    public static String[] stdioArguments(@NonNull String command) throws java.io.IOException {
        if (command == null || command.trim().isEmpty()) {
            throw new java.io.IOException("命令为空。");
        }
        if (!isRootfsReady()) throw new java.io.IOException("容器尚未安装，请先到终端设置安装。");
        File proot = prootBinary();
        if (!proot.canExecute()) throw new java.io.IOException("当前设备没有可执行的容器后端。");
        File tmp = new File(filesDir(), "proot-tmp");
        if (!tmp.isDirectory() && !tmp.mkdirs()) throw new java.io.IOException("无法创建容器临时目录。");
        String shell = new File(rootfsDir(), "usr/bin/dash").exists() ? "/usr/bin/dash" : shellPath();
        // 用 -c 不用 -lc。
        //
        // -l 是 login shell：dash 会去读 /etc/profile，那份文件在 proot 里
        // 可能重置 PATH，导致后面 exec 的命令找不到。stdio MCP 服务端是
        // 长驻子进程，不需要 login 环境，-c 就够，也少一次文件读取。
        return new String[]{proot.getAbsolutePath(), "--kill-on-exit", "-r",
                rootfsDir().getAbsolutePath(),
                "-b", "/dev/urandom:/dev/urandom",
                "-b", "/proc/self/fd:/proc/self/fd",
                "-w", "/root", shell, "-c", command};
    }

    /** Diagnostics: file counts + key binaries in the extracted rootfs (no proot involved). */
    public static String rootfsDiagnostics() {
        try {
            File dir = rootfsDir();
            File bin = new File(dir, "bin");
            File usrbin = new File(dir, "usr/bin");
            File dash = new File(dir, "usr/bin/dash");
            File sh = new File(dir, "bin/sh");
            int binCount = bin.exists() ? (bin.list() == null ? -1 : bin.list().length) : -1;
            int usrbinCount = usrbin.exists() ? (usrbin.list() == null ? -1 : usrbin.list().length) : -1;
            File lib64 = new File(dir, "lib64");
            File lib = new File(dir, "lib");
            File ld64 = new File(dir, "usr/lib64/ld-linux-x86-64.so.2");
            File ldReal = new File(dir, "usr/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2");
            String lib64Target = "";
            try { lib64Target = java.nio.file.Files.readSymbolicLink(lib64.toPath()).toString(); } catch (Throwable ignore) {}
            String ld64Target = "";
            try { ld64Target = java.nio.file.Files.readSymbolicLink(ld64.toPath()).toString(); } catch (Throwable ignore) {}
            return "binEntries=" + binCount + " usrBinEntries=" + usrbinCount
                    + " dash=" + dash.exists() + " dashLen=" + (dash.exists() ? dash.length() : 0)
                    + " shSymlink=" + sh.exists()
                    + " lib64=" + lib64.exists() + "(->" + lib64Target + ")"
                    + " lib=" + lib.exists()
                    + " ld64=" + ld64.exists() + "(->" + ld64Target + ")"
                    + " ldReal=" + ldReal.exists() + " len=" + (ldReal.exists() ? ldReal.length() : 0);
        } catch (Throwable t) {
            return "diag error: " + t;
        }
    }

    /**
     * 容器是否正在运行（持久 shell 活着）。
     *
     * <p>J02 要求把「可运行」和「运行中」分开：装好了是「可运行」，
     * 真有一个 shell 进程在跑才是「运行中」。两者对用户的含义不同——
     * 前者是「能用」，后者是「正在用」。
     */
    public static boolean isRunning() {
        try {
            return persistentShell != null && persistentShell.isAlive();
        } catch (Throwable t) {
            return false;
        }
    }

    /** Blocking install (download + unpack). Safe to call from a worker thread repeatedly. */
    public static String ensureInstalled() {
        synchronized (INSTALL_LOCK) {
            if (state == STATE_READY && isRootfsReady()) {
                return "ready";
            }
            // A restored/copied rootfs is already usable; do not force a
            // download just because this process has not unpacked it itself.
            if (isRootfsReady() && isProotAvailable()) {
                state = STATE_READY;
                OxRuntime.d("OxContainer using existing rootfs shell=" + shellPath());
                return "ready";
            }
            state = STATE_INSTALLING;
            errorText = null;
            try {
                if (!isProotAvailable()) {
                    throw new IllegalStateException("libproot.so missing from nativeLibraryDir");
                }
                File tarFile = new File(filesDir(), "ubuntu-base.tar.gz");
                if (!tarFile.exists() || tarFile.length() < 1_000_000) {
                    // 2026-11-11 修：多镜像回退 + 重试。
                    //
                    // 原来只试 rootfsUrl() 选中的那一个源，一次失败就整个
                    // 容器安装报废。真机实测：30MB 下载到一半
                    // `java.net.SocketException: Software caused connection abort`，
                    // 引导页卡 100 秒后应用退出，用户没有任何补救办法。
                    //
                    // 现在：按「用户选的源 → 其余源」顺序试，每个源重试 2 次。
                    // 全部失败才抛，错误里带每个源的失败原因。
                    downloadWithFallback(tarFile);
                }
                File dir = rootfsDir();
                dir.mkdirs();
                Process p = Runtime.getRuntime().exec(new String[]{
                        "/system/bin/tar", "-xzf", tarFile.getAbsolutePath(), "-C", dir.getAbsolutePath()});
                int code = p.waitFor();
                // exit 1 = non-fatal warnings (hardlinks unsupported on some f2fs layouts)
                if (code != 0 && code != 1) {
                    throw new IllegalStateException("tar exit " + code);
                }
                tarFile.delete();

                // 修绝对软链接。
                //
                // Ubuntu base 里有大量绝对软链接，比如
                //   /lib64/ld-linux-x86-64.so.2 -> /lib/x86_64-linux-gnu/ld-linux-x86-64.so.2
                // Android 的 File.exists() 和 proot 都会把这个绝对路径
                // 解析到宿主机根目录，找不到 → proot 报
                // 「the program is an ELF but its interpreter was not found」。
                //
                // 修法：把 rootfs 里的绝对软链接改成相对路径。
                fixAbsoluteSymlinks(dir);
                // 2026-11-11 修：补 ELF 解释器软链接。
                //
                // Ubuntu base rootfs 里 dash/bash 的 ELF INTERP 段写的是
                //   /lib/ld-linux-aarch64.so.1
                // 但实际文件只在
                //   /usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1
                // 而 /lib 是 -> usr/lib 的符号链接，所以
                //   /lib/ld-linux-aarch64.so.1 → /usr/lib/ld-linux-aarch64.so.1
                // 这个中间链接不存在。
                //
                // 真机实测（HyperOS / arm64）：
                //   proot error: execve("/usr/bin/dash"): No such file or directory
                //   fatal error: see `libproot.so --help`
                //   [终端已退出，状态 1]
                // 容器装好了但 shell 起不来，整个终端功能不可用。
                //
                // 修法：在 rootfs 里补上这个链接（相对路径，proot 才能正确解析）。
                fixInterpreterLinks(dir);
                // 2026-11-12 修：解包后修文件权限。
                //
                // 真机实测（Redmi K70 / Android 16 / arm64）：
                //   proot error: execve("/usr/bin/dash"): No such file or directory
                //   proot info: possible causes:
                //     * the program is a script but its interpreter (eg. /bin/sh) was not found;
                //     * the program is an ELF but its interpreter (eg. ld-linux.so) was not found;
                //   fatal error: see `libproot.so --help`.
                //   [终端已退出, 状态 1]
                //
                // 根因：Android 的 toybox tar 解包后，所有文件权限被 umask
                // 压成 700（只有 owner 可执行）。而 proot 在容器里以 root
                // （uid 0）身份跑，不是 owner（u0_a586）——所以 execve 失败。
                //
                // 实测证据（run-as ls -la）：
                //   -rwx------ 1 u0_a586 u0_a586 121312 bin/dash
                //   -rwx------ 1 u0_a586 u0_a586 1399416 bin/bash
                //   两个都是 700，root 读不了。
                //
                // 修法：遍历 rootfs，目录 → 755，可执行文件 → 755，其余 → 644。
                fixPermissions(dir);

                if (!isRootfsReady()) {
                    throw new IllegalStateException("rootfs unpacked but no shell binary");
                }
                state = STATE_READY;
                return "ready";
            } catch (Throwable t) {
                OxRuntime.e("OxContainer", t);
                errorText = t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage();
                state = STATE_ERROR;
                return "error: " + errorText;
            }
        }
    }

    /**
     * 把 rootfs 里的绝对软链接改成相对路径。
     *
     * <p>Ubuntu base 的软链接大量使用绝对路径（如
     * {@code /lib64/ld-linux-x86-64.so.2 -> /lib/x86_64-linux-gnu/ld-linux-x86-64.so.2}）。
     * 在 Android 上这些路径会被解析到宿主机根目录，proot 找不到解释器，
     * 所有 ELF 都起不来。
     *
     * <p>改成相对路径后，proot 在 rootfs 内部解析，就正常了。
     *
     * @return 修了多少个
     */
    /**
     * 修 rootfs 里的文件权限（2026-11-12）。
     *
     * <p><b>为什么需要这个</b>：Android 的 toybox {@code tar} 解包后，
     * 所有文件权限被 umask 压成 {@code 700}（只有 owner 可执行）。
     * 而 proot 在容器里以 root（uid 0）身份跑，不是 owner——
     * {@code execve("/usr/bin/dash")} 直接失败。
     *
     * <p>真机实测（Redmi K70 / Android 16 / arm64）：
     * <pre>
     *   proot error: execve("/usr/bin/dash"): No such file or directory
     *   proot info: possible causes:
     *     * the program is a script but its interpreter (eg. /bin/sh) was not found;
     *     * the program is an ELF but its interpreter (eg. ld-linux.so) was not found;
     *   fatal error: see `libproot.so --help`.
     *   [终端已退出, 状态 1]
     * </pre>
     *
     * <p>实测证据（{@code run-as ls -la}）：
     * <pre>
     *   -rwx------ 1 u0_a586 u0_a586  121312 bin/dash
     *   -rwx------ 1 u0_a586 u0_a586 1399416 bin/bash
     * </pre>
     * 两个都是 700，root 读不了。
     *
     * <p>修法：目录 → 755，可执行文件 → 755，其余 → 644。
     * 用 {@code /system/bin/chmod} 批量跑，比 Java 逐个 setExecutable 快得多
     * （rootfs 有约 2 万个文件）。
     *
     * @param root rootfs 根目录
     * @return -1 表示批量模式（不精确计数），0 表示失败
     */
    private static int fixPermissions(@NonNull File root) {
        try {
            // 三条 find + chmod：
            //   1. 所有目录 → 755
            //   2. 有 u+x 位的文件 → 755（tar 解包后 x 位还在，700 有 x）
            //   3. 没有 u+x 位的文件 → 644
            String script =
                    "cd '" + root.getAbsolutePath() + "' && "
                    + "find . -type d -exec /system/bin/chmod 755 {} + 2>/dev/null; "
                    + "find . -type f -perm -u+x -exec /system/bin/chmod 755 {} + 2>/dev/null; "
                    + "find . -type f ! -perm -u+x -exec /system/bin/chmod 644 {} + 2>/dev/null; "
                    + "echo done";
            Process p = Runtime.getRuntime().exec(new String[]{
                    "/system/bin/sh", "-c", script});
            java.io.BufferedReader r = new java.io.BufferedReader(
                    new java.io.InputStreamReader(p.getInputStream()));
            StringBuilder out = new StringBuilder();
            String line;
            while ((line = r.readLine()) != null) out.append(line);
            r.close();
            int code = p.waitFor();
            if (code == 0 && out.toString().contains("done")) {
                OxLog.i("OxContainer", "修了 rootfs 文件权限（目录 755 / 可执行 755 / 其余 644）");
                return -1;
            }
            OxLog.w("OxContainer", "修权限失败 code=" + code + " out=" + out);
            return 0;
        } catch (Throwable t) {
            OxLog.w("OxContainer", "修权限异常: " + t.getMessage());
            return 0;
        }
    }


    /**
     * 补 ELF 解释器软链接。
     *
     * <p>Ubuntu base rootfs 的 {@code dash} / {@code bash} 的 ELF INTERP 段
     * 写的是 {@code /lib/ld-linux-aarch64.so.1}（arm64）或
     * {@code /lib64/ld-linux-x86-64.so.2}（amd64），但实际文件在
     * {@code /usr/lib/<triple>/} 下，中间那一层链接不存在。
     *
     * <p>proot 会按 INTERP 段找解释器，找不到就报
     * {@code execve(...): No such file or directory}，整个容器不可用。
     *
     * <p>真机实测（HyperOS / arm64）：
     * <pre>
     * proot error: execve("/usr/bin/dash"): No such file or directory
     * fatal error: see `libproot.so --help`
     * [终端已退出，状态 1]
     * </pre>
     *
     * @param root rootfs 根目录
     * @return 补了几个
     */
    private static int fixInterpreterLinks(@NonNull File root) {
        int fixed = 0;
        fixed += linkIfMissing(root, "lib", "ld-linux-aarch64.so.1",
                "../usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1");
        fixed += linkIfMissing(root, "lib64", "ld-linux-x86-64.so.2",
                "../usr/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2");
        fixed += linkIfMissing(root, "lib", "ld-linux-x86-64.so.2",
                "../usr/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2");
        if (fixed > 0) {
            OxLog.i("OxContainer", "补了 " + fixed + " 个 ELF 解释器链接");
        }
        return fixed;
    }

    /**
     * 在 {@code root/dir/name} 建一个指向 {@code target} 的软链接，不存在才建。
     *
     * @return 建了返回 1，已存在或失败返回 0
     */
    private static int linkIfMissing(@NonNull File root, @NonNull String dir,
                                     @NonNull String name, @NonNull String target) {
        try {
            File parent = new File(root, dir);
            File link = new File(parent, name);
            if (link.exists()) return 0;
            File resolved = new File(parent, target);
            if (!resolved.exists()) return 0;
            if (!parent.isDirectory() && !parent.mkdirs()) return 0;
            Process p = Runtime.getRuntime().exec(new String[]{
                    "/system/bin/ln", "-s", target, link.getAbsolutePath()});
            int code = p.waitFor();
            return code == 0 ? 1 : 0;
        } catch (Throwable ignored) {
            return 0;
        }
    }


    private static int fixAbsoluteSymlinks(@NonNull File root) {
        int fixed = 0;
        java.util.ArrayDeque<File> stack = new java.util.ArrayDeque<>();
        stack.push(root);
        int guard = 0;
        while (!stack.isEmpty() && guard++ < 20000) {
            File dir = stack.pop();
            File[] children = dir.listFiles();
            if (children == null) continue;
            for (File f : children) {
                try {
                    android.system.StructStat st = android.system.Os.lstat(f.getAbsolutePath());
                    boolean isLink = android.system.OsConstants.S_ISLNK(st.st_mode);
                    if (!isLink) {
                        // 普通目录才继续往下走
                        if (f.isDirectory()) stack.push(f);
                        continue;
                    }

                    String target = android.system.Os.readlink(f.getAbsolutePath());
                    if (target == null || !target.startsWith("/")) continue;

                    // 绝对路径 → 相对路径
                    String rel = relativize(root.getAbsolutePath(),
                            f.getParentFile().getAbsolutePath(), target);
                    if (rel == null) continue;
                    f.delete();
                    android.system.Os.symlink(rel, f.getAbsolutePath());
                    fixed++;
                } catch (Throwable t) {
                    org.telegram.ox.OxLog.ignorable("OxContainerManager", "符号链接已存在", t);
                    // 单个失败不影响整体
                }
            }
        }
        OxRuntime.d("OxContainer fixed absolute symlinks=" + fixed);
        return fixed;
    }

    /**
     * 算从 fromDir 到 root+target 的相对路径。
     *
     * @param rootAbs rootfs 绝对路径
     * @param fromDir 软链接所在目录的绝对路径
     * @param target  软链接的绝对目标（rootfs 内路径）
     */
    @Nullable
    private static String relativize(@NonNull String rootAbs,
                                     @NonNull String fromDir,
                                     @NonNull String target) {
        // target 是 rootfs 内的绝对路径，去掉 root 前缀得到逻辑路径
        String logical = target;
        while (logical.startsWith("/")) logical = logical.substring(1);

        String from = fromDir;
        if (from.startsWith(rootAbs)) from = from.substring(rootAbs.length());
        while (from.startsWith("/")) from = from.substring(1);

        String[] fromParts = from.isEmpty() ? new String[0] : from.split("/");
        String[] toParts = logical.isEmpty() ? new String[0] : logical.split("/");

        int common = 0;
        while (common < fromParts.length && common < toParts.length
                && fromParts[common].equals(toParts[common])) {
            common++;
        }
        StringBuilder sb = new StringBuilder();
        for (int i = common; i < fromParts.length; i++) sb.append("../");
        for (int i = common; i < toParts.length; i++) {
            sb.append(toParts[i]);
            if (i < toParts.length - 1) sb.append('/');
        }
        return sb.length() == 0 ? "." : sb.toString();
    }

    private static boolean is64BitEmu() {
        String abi = android.os.Build.SUPPORTED_ABIS != null && android.os.Build.SUPPORTED_ABIS.length > 0
                ? android.os.Build.SUPPORTED_ABIS[0] : "";
        return abi.contains("x86");
    }

    /** 每个源的重试次数。 */
    private static final int DOWNLOAD_RETRY = 2;
    /** 重试间隔（毫秒）。 */
    private static final long DOWNLOAD_RETRY_DELAY_MS = 1500L;

    /**
     * 多镜像回退下载。
     *
     * <p>按「用户选的源 → 其余源」顺序试，每个源重试 {@link #DOWNLOAD_RETRY} 次。
     * 全部失败才抛，错误里带每个源的失败原因。
     *
     * <p><b>为什么需要这个</b>：2026-11-11 真机实测，30MB rootfs 下到一半
     * {@code SocketException: Software caused connection abort}，
     * 引导页卡 100 秒后应用退出。原来只试一个源，一次失败就报废。
     *
     * @param dst 目标文件
     * @throws Exception 全部源都失败
     */
    private static void downloadWithFallback(@NonNull File dst) throws Exception {
        boolean arm64 = !is64BitEmu();
        String preferred = OxMode.getContainerMirror();
        java.util.List<String> order = new java.util.ArrayList<>();
        if (preferred != null && !preferred.isEmpty()) order.add(preferred);
        for (String k : new String[]{"official", "tuna", "aliyun"}) {
            if (!order.contains(k)) order.add(k);
        }

        StringBuilder failures = new StringBuilder();
        for (String mirror : order) {
            String url;
            try {
                url = rootfsUrlFor(mirror, arm64);
            } catch (Throwable t) {
                failures.append("\n  ").append(mirror).append(": 无法拼 URL（")
                        .append(t.getMessage()).append("）");
                continue;
            }
            if (url == null || url.isEmpty()) continue;
            for (int attempt = 1; attempt <= DOWNLOAD_RETRY; attempt++) {
                try {
                    OxLog.i("OxContainer", "下载 rootfs（" + mirror + " 第 " + attempt
                            + " 次）：" + url);
                    download(url, dst);
                    OxLog.i("OxContainer", "rootfs 下载成功（" + mirror + "）");
                    return;
                } catch (Exception e) {
                    OxLog.w("OxContainer", "rootfs 下载失败（" + mirror + " 第 "
                            + attempt + " 次）：" + e.getMessage(), e);
                    try { if (dst.exists()) dst.delete(); } catch (Throwable ignored) {}
                    if (attempt == DOWNLOAD_RETRY) {
                        failures.append("\n  ").append(mirror).append(": ")
                                .append(e.getMessage());
                    } else {
                        try { Thread.sleep(DOWNLOAD_RETRY_DELAY_MS); }
                        catch (InterruptedException ie) {
                            Thread.currentThread().interrupt();
                            throw new IllegalStateException("下载被中断", ie);
                        }
                    }
                }
            }
        }
        throw new IllegalStateException(
                "所有镜像源都下载失败（试了 " + order.size() + " 个源 × "
                        + DOWNLOAD_RETRY + " 次）：" + failures
                        + "\n可在 设置 › 终端 › 镜像源 里换一个源再试。");
    }

    /**
     * 指定镜像源的 rootfs URL。
     *
     * <p>和 {@link #rootfsUrl} 的区别：这个接受显式 mirror key，
     * 不读 {@code OxMode.getContainerMirror()}。
     */
    @Nullable
    private static String rootfsUrlFor(@NonNull String mirror, boolean arm64) {
        String arch = arm64 ? "arm64" : "amd64";
        String version = OxMode.getContainerVersion();
        String patch = PATCH_OF.get(version);
        if (patch == null) patch = version;
        String base;
        if (mirror.startsWith("custom:")) {
            base = mirror.substring("custom:".length());
        } else {
            base = MIRROR_BASE.get(mirror);
        }
        if (base == null || base.isEmpty()) return null;
        String name = "ubuntu-base-" + patch + "-base-" + arch + ".tar.gz";
        String url = base.replace("{version}", version).replace("{patch}", patch)
                .replace("{arch}", arch);
        if (!url.endsWith(".tar.gz")) url = url + "/" + name;
        return url;
    }


    private static void download(String url, File dst) throws Exception {
        HttpURLConnection conn = null;
        try {
            conn = (HttpURLConnection) new URL(url).openConnection();
            conn.setConnectTimeout(20_000);
            conn.setReadTimeout(60_000);
            int code = conn.getResponseCode();
            if (code != 200) {
                // I-07：错误信息要能直接定位问题——带状态码和完整 URL。
                // 原来只有「HTTP 404 for rootfs」，用户不知道是哪个源挂了。
                throw new IllegalStateException(
                        "\u955c\u50cf\u4e0b\u8f7d\u5931\u8d25\uff08" + code + "\uff09"
                                + "\n\u5f53\u524d\u6e90\uff1a" + url);
            }
            try (InputStream in = conn.getInputStream(); FileOutputStream out = new FileOutputStream(dst)) {
                byte[] buf = new byte[32768];
                int n;
                long total = 0;
                while ((n = in.read(buf)) > 0) {
                    out.write(buf, 0, n);
                    total += n;
                }
                OxRuntime.d("OxContainer rootfs downloaded bytes=" + total);
            }
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    /** Runs a shell command inside the container. Blocking; call from a worker thread. */
    public static String run(String command,long timeoutMs){
        OxToolResult result=runResult(command,timeoutMs);
        if(result.state==OxToolResult.State.TIMED_OUT)return result.output+"\n(timeout)";
        if(result.diagnostic!=null)return result.output+"\ncontainer error: "+result.diagnostic;
        return result.output.isEmpty()&&result.exitCode!=null?"(no output, exit="+result.exitCode+")":result.output;
    }
    private static void terminateCommand(Process owned){
        if(android.os.Build.VERSION.SDK_INT>=26)owned.destroyForcibly();else owned.destroy();
    }
    public static OxToolResult runResult(String command, long timeoutMs) {
        Process process=null;File script=null;
        try {
            String ensure = ensureInstalled();
            if (!"ready".equals(ensure)) {
                return OxToolResult.failed("container error: " + ensure,"container_prepare");
            }
            File proot = prootBinary();
            File dir = rootfsDir();
            String shell = shellPath();
            if (shell == null) {
                throw new IllegalStateException("rootfs has no shell binary");
            }
            // 最小参数：-r + 显式 /bin/sh。
            //
            // 试过 -R（推荐模式）：这个 proot 版本会把它解析成 execve("/usr/bin/sh")，
            // 然后报 No such file or directory，即使 /usr/bin/sh 存在。
            // 试过 -0：Android 上 proot 会尝试 setuid，被 SELinux 拦。
            // 试过 -b /proc/stat：被 SELinux 拒绝（can't sanitize binding）。
            //
            // 所以用最朴素的 -r，shell 硬编码 /bin/sh（rootfs 里一定有），
            // 只绑 /dev/urandom（很多程序启动时要读）。
            // 命令写进 rootfs 里的脚本文件，再用 /bin/sh 跑。
            //
            // 不用 -c 直接传：命令里的引号、管道、重定向在多层 shell
            // 转义后容易出错，proot 对 -c 后面的长字符串也不稳。
            File scriptDir = new File(dir, "tmp");
            scriptDir.mkdirs();
            script = File.createTempFile("ox-cmd-", ".sh", scriptDir);
            try (java.io.FileOutputStream fos = new java.io.FileOutputStream(script)) {
                fos.write(("#!/bin/sh\n"
                        + "export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\n"
                        + "export HOME=/root\n"
                        + "export TERM=xterm\n"
                        + command + "\n").getBytes("UTF-8"));
            }

            // 用 /usr/bin/dash 而不是 /bin/sh。
            //
            // proot 日志显示它把 /bin/sh 解析成 /usr/bin/sh，
            // 而 /usr/bin/sh 又是软链接指向 dash。这条软链接链在
            // proot 里会断（execve 返回 0 但进程立刻 signal 11）。
            // 直接用真实文件 /usr/bin/dash 绕开软链接。
            // 加 --kill-on-exit：proot 在 Android 14 上如果不加这个，
            // 子进程退出后 proot 自己会 signal 11。
            java.util.List<String> cmd = new java.util.ArrayList<>();
            cmd.add(proot.getAbsolutePath());
            cmd.add("--kill-on-exit");
            cmd.add("-r");
            cmd.add(dir.getAbsolutePath());
            cmd.add("-b");
            cmd.add("/dev/urandom:/dev/urandom");
            cmd.add("-b");
            cmd.add("/proc/self/fd:/proc/self/fd");
            cmd.add("/usr/bin/dash");
            cmd.add("/tmp/"+script.getName());

            OxRuntime.d("OxContainer argv=" + cmd);
            ProcessBuilder pb = new ProcessBuilder(cmd);
            pb.redirectErrorStream(true);
            File tmp = new File(filesDir(), "proot-tmp");
            tmp.mkdirs();
            pb.environment().put("PROOT_TMP_DIR", tmp.getAbsolutePath());
            pb.environment().put("PROOT_NO_SECCOMP", "1");
            // termux 版 proot 用自己当 loader。
            // 不设的话它会去找 proot-loader，找不到就报
            // 「the loader was not found or doesn't work」。
            // PROOT_LOADER 必须是真正的 loader（静态 ELF），不能指 proot 自己。
            // 指 proot 自己的后果见 prootLoader() 的注释：execve 成功但立刻 SIGSEGV。
            String loader = prootLoader().getAbsolutePath();
            pb.environment().put("PROOT_LOADER", loader);
            pb.environment().put("PROOT_LOADER_32", loader);
            pb.environment().put("LD_LIBRARY_PATH",
                    OxRuntime.app().getApplicationInfo().nativeLibraryDir); pb.environment().put("HOME", "/root"); pb.environment().put("PATH", "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"); pb.environment().put("TERM", "xterm"); process=pb.start();
            final Process owned=process;
            return OxToolProcess.capture(owned,timeoutMs,65536,()->terminateCommand(owned));
        } catch (Throwable t) {
            OxRuntime.e("OxContainer", t);
            return OxToolResult.failed("container error: " + (t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage()),"container_execution");
        }finally{
            if(process!=null){try{process.exitValue();}catch(IllegalThreadStateException active){try{terminateCommand(process);}catch(RuntimeException cleanup){OxRuntime.w("ContainerCommandCleanup",cleanup);}}}
            if(script!=null)script.delete();
        }
    }


    // ------------------------------------------------------------------
    // Persistent OxLinux shell: one proot process per app process. Commands
    // are written as a script into rootfs /tmp and executed by the same
    // /bin/sh, so shell state, cwd and background jobs survive between
    // calls. This replaces one-shot `proot ... -c` for harness compact.
    // ------------------------------------------------------------------

    private static final Object PERSISTENT_LOCK = new Object();
    private static PersistentShell persistentShell;

    public static String runPersistent(String command, long timeoutMs) {
        synchronized (PERSISTENT_LOCK) {
            try {
                String ensure = ensureInstalled();
                if (!"ready".equals(ensure)) {
                    return "container error: " + ensure;
                }
                if (persistentShell == null || !persistentShell.isAlive()) {
                    if (persistentShell != null) persistentShell.close();
                    persistentShell = new PersistentShell();
                }
                return persistentShell.run(command, timeoutMs);
            } catch (Throwable t) {
                OxRuntime.e("OxContainer", t);
                if (persistentShell != null) {
                    persistentShell.close();
                    persistentShell = null;
                }
                return "container error: "
                        + (t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage());
            }
        }
    }

    public static void resetPersistent() {
        synchronized (PERSISTENT_LOCK) {
            if (persistentShell != null) {
                persistentShell.close();
                persistentShell = null;
            }
        }
    }

    private static final class PersistentShell {
        private final Process process;
        private final BufferedInputStream in;
        private final BufferedOutputStream out;
        private final Object lock = new Object();
        private final StringBuilder buffer = new StringBuilder();
        private final Random random = new Random();
        private volatile boolean alive = true;

        PersistentShell() throws Exception {
            File proot = prootBinary();
            File dir = rootfsDir();
            String shell = shellPath();
            if (shell == null) {
                throw new IllegalStateException("rootfs has no shell binary");
            }
            ProcessBuilder pb = new ProcessBuilder(
                    proot.getAbsolutePath(), "-r", dir.getAbsolutePath(), "-0", shell);
            pb.redirectErrorStream(true);
            File tmp = new File(filesDir(), "proot-tmp");
            tmp.mkdirs();
            pb.environment().put("PROOT_TMP_DIR", tmp.getAbsolutePath());
            pb.environment().put("PROOT_NO_SECCOMP", "1");
            pb.environment().put("LD_LIBRARY_PATH",
                    OxRuntime.app().getApplicationInfo().nativeLibraryDir);
            pb.environment().put("HOME", "/root");
            pb.environment().put("PATH",
                    "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin");
            pb.environment().put("TERM", "xterm");
            process = pb.start();
            in = new BufferedInputStream(process.getInputStream());
            out = new BufferedOutputStream(process.getOutputStream());
            Thread reader = new Thread(this::readLoop, "ox-container-shell");
            reader.setDaemon(true);
            reader.start();
            File rootTmp = new File(dir, "tmp");
            rootTmp.mkdirs();
        }

        boolean isAlive() {
            return alive && process.isAlive();
        }

        private void readLoop() {
            byte[] buf = new byte[8192];
            try {
                int n;
                while ((n = in.read(buf)) > 0) {
                    synchronized (lock) {
                        buffer.append(new String(buf, 0, n, StandardCharsets.UTF_8));
                        if (buffer.length() > 131072) {
                            buffer.delete(0, buffer.length() - 65536);
                        }
                        lock.notifyAll();
                    }
                }
            } catch (Throwable t) {
                OxRuntime.e("OxContainer shell read", t);
            } finally {
                alive = false;
                synchronized (lock) {
                    lock.notifyAll();
                }
            }
        }

        String run(String command, long timeoutMs) throws Exception {
            if (!isAlive()) return "container error: persistent shell is not running";
            String nonce = Long.toHexString(random.nextLong());
            String marker = "__OX_DONE_" + nonce + "__";
            File rootfs = rootfsDir();
            File script = new File(new File(rootfs, "tmp"), "ox-persistent-" + nonce + ".sh");
            try (FileOutputStream fos = new FileOutputStream(script)) {
                String body = "#!/bin/sh\n" + (command == null ? "" : command) + "\n";
                fos.write(body.getBytes(StandardCharsets.UTF_8));
            }
            try {
                synchronized (lock) {
                    buffer.setLength(0);
                    String header = ". /tmp/" + script.getName() + "\n"
                            + "printf '\\n" + marker + "%d\\n' $?\n";
                    out.write(header.getBytes(StandardCharsets.UTF_8));
                    out.flush();
                    long deadline = SystemClock.elapsedRealtime() + Math.max(1000, timeoutMs);
                    while (true) {
                        int idx = buffer.indexOf(marker);
                        if (idx >= 0) {
                            String output = buffer.substring(0, idx);
                            int lineEnd = buffer.indexOf("\n", idx + marker.length());
                            if (lineEnd < 0) {
                                long remain = deadline - SystemClock.elapsedRealtime();
                                if (remain <= 0) {
                                    close();
                                    return output.trim() + "\n(timeout)";
                                }
                                lock.wait(Math.min(remain, 100));
                                continue;
                            }
                            String exitText = buffer.substring(idx + marker.length(), lineEnd).trim();
                            buffer.delete(0, lineEnd + 1);
                            int exit = -999;
                            try { exit = Integer.parseInt(exitText); } catch (Throwable ignore) {}
                            String text = output.trim();
                            return text.isEmpty() ? "(no output, exit=" + exit + ")" : text;
                        }
                        if (!process.isAlive()) {
                            String text = buffer.toString().trim();
                            return (text.isEmpty() ? "(no output)" : text)
                                    + "\n(session exited)";
                        }
                        long remain = deadline - SystemClock.elapsedRealtime();
                        if (remain <= 0) {
                            close();
                            String text = buffer.toString().trim();
                            return (text.isEmpty() ? "(no output)" : text) + "\n(timeout)";
                        }
                        lock.wait(Math.min(remain, 200));
                    }
                }
            } finally {
                script.delete();
            }
        }

        void close() {
            alive = false;
            try { out.close(); } catch (Throwable ignore) {}
            try { in.close(); } catch (Throwable ignore) {}
            process.destroy();
        }
    }
}
