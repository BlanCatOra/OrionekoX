# 从源码构建

## 环境

使用 Flutter 3.50.0（Dart 3.14.0）、JDK 17 和 Android SDK 37。Flutter 应用使用自己的 Gradle Wrapper，根目录的 Android 模块使用另一套 Wrapper。

Android 应用使用 Flutter SDK 指定的 NDK，本项目的终端模块另行固定 NDK 27.2.12479018 和 CMake 3.22.1。安装相应版本后，用 `flutter doctor -v` 核对 SDK 路径。

Linux 桌面构建还需要 GTK 3、libsecret-1 和 OpenSSL libcrypto（1.1.1 或以上版本）的开发文件。在 `flutter/` 运行 `flutter build linux` 可生成桌面应用。文件、文件夹、图片和归档使用 GTK 系统窗口。在缺少原生选择器的旧版桌面构建中，模型和旧版记忆的导入可使用 Zenity。保存凭据时，桌面会话需要提供 Secret Service，并在系统钥匙环中设置已解锁的持久化默认集合。

Linux 桌面的「终端」使用当前系统用户的交互式 shell。普通标签从用户主目录开始。「更多操作 → 在本机文件夹中新建」会在所选目录启动 shell。切回聊天再返回可以继续原会话，在页内可保存终端画面和查看历史。关闭应用窗口会结束该窗口的终端。

在 Linux 上，OrionekoX 仍在运行且窗口位于后台时，聊天回复完成后可通过系统桌面通知提醒。可在「设置 → 通知与语言」中关闭「长任务完成提醒」或启用「安静时段」。通知只显示完成状态。支持通知动作的桌面可以点击返回对应回复，其他桌面可从同一设置页的「最近任务」打开。

## 构建与安装

在仓库根目录运行：

```sh
cd flutter
flutter pub get
flutter build apk --debug --target-platform android-arm64
```

产物是 `flutter/build/app/outputs/flutter-apk/app-debug.apk`。架构、包名和安装命令见[调试包](debug-build.md)。用于分发的 APK 按[发布流程](RELEASING.md)构建。

应用图标使用原有双耳矢量。安装 `rsvg-convert` 后，可在仓库根目录运行 `python3 tools/generate-ox-brand-icons.py --flutter`，为 Android 桌面、通知、Flutter 界面和 Linux 桌面重新导出资源。

### Linux 桌面安装

在 `flutter/` 运行 `flutter build linux --release`，然后在生成的 `build/linux/<架构>/release/bundle/` 中运行 `./install-desktop.sh`。应用菜单中会出现 OrionekoX。升级前退出应用，再运行新版安装脚本。

在文件管理器中选中本机文本、Markdown 或 PNG、JPEG、GIF、WebP 图片，选择“用 OrionekoX 打开”。可一次选择多个文件，确认后会一起加入目标聊天的草稿。草稿引用原文件，发送前请保留文件位置。

安装脚本将桌面入口 `orionekox`、命令行入口 `orionekox-host`、Flutter 资源 `data/`、运行库 `lib/`、工具 `libexec/`、桌面资源 `share/` 和安装脚本复制到 `$XDG_DATA_HOME/orionekox-desktop/bundle/`。菜单入口与图标分别安装至同一数据目录的 `applications/` 和 `icons/hicolor/scalable/apps/`。未设置 `XDG_DATA_HOME` 时使用 `~/.local/share/`。也可归档完整的 `bundle/` 目录并保留文件权限。解压后可直接运行 `./orionekox` 或 `./orionekox-host --help`。Host 入口使用 `python3` 执行包内的 `libexec/ox-harness-bridge.py`。工作目录和参数沿用命令行传入的值。[运行 Host](HARNESS.md#linux-桌面包的-host-命令)

## 测试

在 Linux 上先用同一份源码运行 `flutter build linux --release`，工具包测试会使用该构建中的 `libexec/ox-operit-worker`。如已构建 Debug 版，可将 `OX_TEST_OPERIT_WORKER` 设为对应可执行文件的绝对路径。

在 `flutter/` 运行：

```sh
flutter analyze packages/ox_motion packages/ox_glass packages/ox_chat lib test
flutter test
(cd packages/ox_motion && flutter test)
(cd packages/ox_glass && flutter test)
(cd packages/ox_chat && flutter test)
```

在仓库根目录验证 Android 服务、原生终端和待提交内容：

```sh
./gradlew :TMessagesProj:testDebugUnitTest
bash tools/run-terminal-tests.sh
bash tools/sanitize-scan.sh
```

## 模块

| 目录 | 职责 |
| --- | --- |
| `flutter/` | Android 应用界面、对话、Agent、记忆、工具与状态管理 |
| `flutter/packages/` | 动效、玻璃材质和聊天组件 |
| `TMessagesProj_Terminal/` | PTY、libvterm 与原生终端桥接 |
| `TMessagesProj/` | Android 服务、容器、导入与相应测试 |
| `TMessagesProj_AppStandalone/` | 旧 Android 壳模块 |

[Flutter 架构](../flutter/docs/FRONTEND.md) · [原生组件许可](LICENSING.md)
