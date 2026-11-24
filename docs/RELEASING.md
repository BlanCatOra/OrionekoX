# 发布 APK

从准备发布的提交构建 APK。版本号和基础 versionCode 取自 `flutter/pubspec.yaml`，并同步更新 `flutter/lib/core/services/settings/ox_app_version.dart` 的显示版本。新发布的 versionCode 应高于对应的旧包。

## 准备

1. 完成[构建与测试](DEVELOPMENT.md)，核对 Android 上的升级安装和主要功能。
2. 配置用于应用更新的签名。Flutter 读取 `flutter/android/signing.local.properties` 和相应的 keystore，也可使用构建配置支持的环境变量。签名材料放在本机，文件路径和字段以 `flutter/android/app/build.gradle.kts` 为准。
3. 为 `dist/release-<version>/notes.md` 写发布说明。首行为版本标题，正文按使用场景列出用户能看到的变化。
4. 设置 `JAVA_HOME`、`ANDROID_HOME` 和 `OX_RELEASE_CERT_SHA256`，使用正式更新证书的 SHA-256 指纹。

## 构建和发布

在仓库根目录运行。将 `OX_VERSION` 设为当前构建版本：

```sh
bash tools/release.sh "$OX_VERSION"
```

脚本在本地生成 ARM64 和 ARM64 + x86_64 两种架构的正式及调试 APK，同时生成 `SHA256SUMS.txt`。核对包名、版本号、ABI、调试标记和证书指纹，下载和升级时使用对应包。

验收后确认远端 `main` 指向已验证的提交，再运行：

```sh
bash tools/release.sh "$OX_VERSION" --publish
```

发布后核对版本 tag、四个 APK 和校验文件。可加 `--install-serial "$ADB_SERIAL"` 在指定设备验证安装。

## 检查 APK 内容

检查正式包与调试包的 ZIP 条目、资源和编译产物。路径、构建参数、凭据与测试数据有可能由工具链写入二进制。仅检查 Git 文件不足以确认 APK 的内容。清理构建环境后重新构建并检查，再生成校验文件。
