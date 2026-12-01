# 发布 OrionekoX

从准备发布的提交构建 APK。版本号和基础 versionCode 取自 `flutter/pubspec.yaml`，并同步更新 `flutter/lib/core/services/settings/ox_app_version.dart` 的显示版本。新发布的 versionCode 应高于对应的旧包。

## 准备

1. 完成[构建与测试](DEVELOPMENT.md)，核对 Android 上的升级安装和主要功能。
2. 将用于更新的 keystore 放到 `flutter/android/orioneko.keystore`。复制 `signing.local.properties.example` 到 `flutter/android/signing.local.properties` 并填写签名配置。也可使用仓库根目录的 `signing.local.properties`，或设置相同名称的环境变量。
3. 在 `dist/release-<version>/notes.md` 编写发布说明。首行以 `OrionekoX <version>` 开头，正文按使用场景列出用户能看到的变化。
4. 设置 `JAVA_HOME`、`ANDROID_HOME` 和 `OX_RELEASE_CERT_SHA256`，使用正式更新证书的 SHA-256 指纹。按已配置的证书核对正式包和调试包。

## 构建和发布

在仓库根目录运行，将 `OX_VERSION` 设为当前构建版本。

```sh
bash tools/release.sh "$OX_VERSION"
```

脚本在 `flutter/` 运行 Android JVM 测试和四次 APK 构建，生成 ARM64 和 ARM64 + x86_64 两种架构的正式及调试 APK，同时生成 `SHA256SUMS.txt`。

| APK 名称末尾 | 包名 | ABI | versionCode 末位 |
| --- | --- | --- | --- |
| `-arm64-v8a_x86_64.apk` | `io.github.blancatora.orionekox` | ARM64 + x86_64 | 9 |
| `-arm64-v8a.apk` | `io.github.blancatora.orionekox` | ARM64 | 8 |
| `-arm64-v8a_x86_64-debug.apk` | `io.github.blancatora.orionekox.debug` | ARM64 + x86_64 | 9 |
| `-arm64-v8a-debug.apk` | `io.github.blancatora.orionekox.debug` | ARM64 | 8 |

发版校验从 APK 读取包名、版本名、versionCode、ABI、调试标记和证书指纹，并核对 16 KiB 对齐、文件 SHA-256、发布说明、可达提交历史和远端版本。发布前确认远端 `main` 指向已验收的提交。

```sh
bash tools/release.sh "$OX_VERSION" --publish
```

发布脚本可从同一提交、发布说明和附件的现有草稿继续上传。校验远端四个 APK 和 `SHA256SUMS.txt` 的 SHA-256 后发布，并回读正式版本的附件与 tag。可加 `--install-serial "$ADB_SERIAL"` 向指定设备安装正式双 ABI 包，并回读已安装版本和 APK 的 SHA-256。

## 小米超级岛

在小米澎湃 OS 开发者平台登记对应包名后，构建正式包时通过 Gradle 属性 `oxXiaomiIslandAppId` 提供已登记的 APP_ID。独立登记的调试包使用 `oxXiaomiIslandDebugAppId`。接入及真机联调见[小米焦点通知接入流程](https://dev.mi.com/xiaomihyperos/documentation/detail?pId=2132)。

## 检查 APK 内容

每个 Android 发行包都要检查归档中的资源和编译产物。使用独立的构建目录，并让 Flutter SDK、Dart 包缓存、Android SDK 和 Gradle 缓存通过通用路径访问。发布检查会读取编译产物中的路径、凭据和个人标识。检查报出文件名和命中类型时，从干净的构建目录重新生成对应发行包。

## 发布桌面版

桌面版本号取自 `oxDesktopVersion`，使用 `desktop-v<version>` 标签。Android 使用 `v<version>` 标签。两份发布可指向同一源码提交，附件按平台分别发布。

在准备发布的 `main` 提交运行 [Desktop packages](../.github/workflows/desktop.yml)。构建包括 Linux x86_64、Linux ARM64、Windows x64 和 Windows ARM64。Linux 包使用 `.tar.gz`，Windows 包使用 `.zip`。下载各架构产物后，对照同包 JSON 回执核对提交、架构、版本和 SHA-256。核对四个附件后生成 `SHA256SUMS.txt`，与归档一起上传到桌面 Release。

Linux 任务验证应用启动与窗口共享。Windows 任务验证应用启动、PowerShell 7 PTY 和 UI Automation。发布说明提供该版本的下载、运行与使用入口。 [桌面安装和使用](desktop.md)
