# 从源码构建

## 环境

将 `flutter/.fvmrc` 锁定的 Flutter 3.50.0（Dart 3.14.0）加入 `PATH`，将 `JAVA_HOME` 指向 JDK 21，并设置 `ANDROID_HOME`。运行 `flutter doctor -v` 核对 SDK 和 JDK 路径。

使用 Android SDK Manager 安装应用和终端模块所需的 SDK、NDK 和 CMake。

```sh
sdkmanager --licenses
sdkmanager "platforms;android-37.0" "platforms;android-36" \
  "build-tools;36.0.0" "platform-tools" \
  "ndk;28.2.13676358" "ndk;27.2.12479018" "cmake;3.22.1"
```

Linux 桌面构建需要 CMake 3.20 或以上版本，以及 GTK 3、libsecret-1、OpenSSL libcrypto（1.1.1 或以上版本）和 zlib 的开发文件。在 `flutter/` 运行 `flutter build linux` 可生成桌面应用。文件、文件夹、图片和归档使用 GTK 系统窗口。在缺少原生选择器的旧版桌面构建中，模型和旧版记忆的导入可使用 Zenity。保存凭据时，桌面会话需要提供 Secret Service，并在系统钥匙环中设置已解锁的持久化默认集合。

Windows 构建使用 Visual Studio 的「使用 C++ 的桌面开发」、Windows SDK 和对应的 x64 或 ARM64 C++ 工具链。在 Windows 终端用 `pwsh` 执行 `flutter build windows --release`。Android、Windows 与 Linux 使用同一 Flutter 入口，各平台凭据由系统密钥库保存。 [桌面安装和使用](desktop.md)

编译 Linux 工作区视频播放器需要可由 `pkg-config` 找到的 libmpv 开发文件。播放时加载系统的 `libmpv.so`。字幕和音轨索引使用 `ffmpeg` 与 `ffprobe`。

工作区归档读取库随 Android 和 Linux 应用从固定源码构建。CMake 校验并解包仓库中的源码归档，解码依赖在本地编译。Android 构建沿用应用选择的 arm64-v8a 或 x86_64，Linux 将库安装到桌面包的 `lib/`。 [源码版本与重建命令](../flutter/native/workspace_archive/vendor/SOURCES.md)

Linux 桌面的「终端」使用当前系统用户的交互式 shell。普通标签从用户主目录开始。「更多操作 → 在本机文件夹中新建」会在所选目录启动 shell。切回聊天再返回可以继续原会话，在页内可保存终端画面和查看历史。关闭应用窗口会结束该窗口的终端。

在 Linux 上，OrionekoX 仍在运行且窗口位于后台时，聊天回复完成后可通过系统桌面通知提醒。可在「设置 → 通知与语言」中关闭「长任务完成提醒」或启用「安静时段」。通知只显示完成状态。支持通知动作的桌面可以点击返回对应回复，其他桌面可从同一设置页的「最近任务」打开。

## 构建与安装

在仓库根目录运行：

```sh
cd flutter
flutter pub get --enforce-lockfile
flutter build apk --debug --no-pub --target-platform android-arm64
```

产物是 `flutter/build/app/outputs/flutter-apk/app-debug.apk`。从仓库根目录运行 `tools/push-latest-apk.sh "$ADB_SERIAL"`，可在指定设备安装、核对并启动调试包。可在序列号后传入指定 APK 路径。单独查看本地 APK 信息可运行 `tools/verify_apk.sh`，传入 APK 路径和设备序列号可核对已安装的版本和文件。架构和包名见[调试包](debug-build.md)。用于分发的 APK 按[发布流程](RELEASING.md)构建。

应用图标源文件位于 `flutter/assets/branding/ox_ears_white.xml`。安装 `rsvg-convert` 后，在仓库根目录运行 `python3 tools/generate-ox-brand-icons.py`，重新导出 Android 启动器、通知、Flutter 界面与 Linux 桌面图标。

### Docker 调试包

在 x86_64 Linux 上从仓库根目录运行。容器从当前提交读取源码，构建 ARM64 + x86_64 调试包，输出至 `build-artifacts/app-debug.apk`。

```sh
docker build -t orionekox-android - < Dockerfile
docker run --rm -v "$PWD:/home/source" orionekox-android
```

### Linux 桌面安装

在 `flutter/` 运行 `flutter build linux --release`，然后在生成的 `build/linux/<架构>/release/bundle/` 中运行 `./install-desktop.sh`。应用菜单中会出现 OrionekoX。升级前退出应用，再运行新版安装脚本。

在文件管理器中选中本机文本、Markdown 或 PNG、JPEG、GIF、WebP 图片，选择“用 OrionekoX 打开”。可一次选择多个文件，确认后会一起加入目标聊天的草稿。草稿引用原文件，发送前请保留文件位置。

安装脚本将桌面入口 `orionekox`、命令行入口 `orionekox-host`、Flutter 资源 `data/`、运行库 `lib/`、工具 `libexec/`、桌面资源 `share/` 和安装脚本复制到 `$XDG_DATA_HOME/orionekox-desktop/bundle/`。菜单入口与图标分别安装至同一数据目录的 `applications/` 和 `icons/hicolor/scalable/apps/`。未设置 `XDG_DATA_HOME` 时使用 `~/.local/share/`。也可归档完整的 `bundle/` 目录并保留文件权限。解压后可直接运行 `./orionekox` 或 `./orionekox-host --help`。Host 入口使用 `python3` 执行包内的 `libexec/ox-harness-bridge.py`。工作目录和参数沿用命令行传入的值。[运行 Host](HARNESS.md#linux-桌面包的-host-命令)

## 测试

在仓库根目录运行 `tools/run-ci-locally.sh`。脚本执行终端 C++ 测试、评测场景结构检查、Dart 分析、Flutter 应用和组件测试、Android JVM 测试、Android lint 与调试 APK 构建。加 `--quick` 可跳过最后的 APK 构建。终端 C++ 测试需要 Clang。

单独检查评测场景可运行 `python3 eval/tools/run.py`，重新生成场景可运行 `python3 eval/tools/generate.py`。

Linux 工具包测试可使用同一份源码生成的 `libexec/ox-operit-worker`。在 `flutter/` 运行 `flutter build linux --release` 后，可将 `OX_TEST_OPERIT_WORKER` 设为对应可执行文件的绝对路径。

单独执行 Android JVM 测试和 lint 时，先用 Flutter 生成 Android Gradle Wrapper 和本地构建配置。

```sh
cd flutter
flutter build apk --debug --config-only
cd android
./gradlew :app:testDebugUnitTest :app:lintDebug -Ptarget-platform=android-arm64,android-x64
```

在仓库根目录运行 `tools/sanitize-scan.sh` 检查工作区的待提交内容。

## 模块

| 目录 | 职责 |
| --- | --- |
| `flutter/` | 应用界面、对话、Agent、记忆、工具与状态管理 |
| `flutter/android/` | Android 应用壳、平台服务、容器运行资源及 JVM 测试 |
| `flutter/packages/` | 动效、玻璃材质和聊天组件 |
| `TMessagesProj_Terminal/` | PTY、libvterm 与原生终端桥接 |

早期 Java Android 版本的源码、构建入口及对应许可随发布 tag 保存。 [v2.8.0 源码](https://github.com/BlanCatOra/OrionekoX/tree/v2.8.0)

[Flutter 架构](../flutter/docs/FRONTEND.md) · [原生组件许可](LICENSING.md)
