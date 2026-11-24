# 发布检查与发版流程

## 版本约定

- `main` 为唯一主干分支，不创建开发分支或开发 tag。
- 正式版本采用语义化版本号（如 `4.5.0`），同时更新 `flutter/pubspec.yaml` 中的 `version: <major>.<minor>.<patch>+<baseVersionCode>` 与 `flutter/lib/core/services/settings/ox_app_version.dart`。
- `versionCode` 必须严格单调递增，正式包与调试包由构建脚本按架构后缀生成。

## 发布前检查

1. 确认工作区干净且已推送至 `main`。
2. 运行静态分析与测试套件：

```sh
cd flutter
flutter analyze packages/ox_motion packages/ox_glass packages/ox_chat lib test
(cd packages/ox_motion && flutter test)
(cd packages/ox_glass && flutter test)
(cd packages/ox_chat && flutter test)
flutter test
```

```sh
./gradlew :TMessagesProj:testDebugUnitTest
bash tools/sanitize-scan.sh
```

3. 编写脱敏后的发布说明 `dist/release-<version>/notes.md`：
   - 首行为版本标题（以 `OrionekoX <version>` 开头）。
   - 正文按「新增」「调整」「修复」逐项说明用户可见改动，不包含测试统计与内部协作信息。

## 构建、校验与发布

先执行干跑构建与全量校验（不写入远端）：

```sh
export JAVA_HOME=/path/to/jdk17
export ANDROID_HOME=/path/to/android-sdk
export OX_RELEASE_CERT_SHA256=<64-hex-sha256>
bash tools/release.sh <version>
```

校验脚本会依次核对四个产物（arm64 与双架构的正式包/调试包）的包名、版本号、单调递增 `versionCode`、ABI 列表、`debuggable` 标记、正式签名证书指纹、脱敏扫描结果与 `SHA256SUMS.txt`。

确认干跑全部通过后，追加 `--publish` 创建正式 GitHub Release 并逐项校验远端资产 digest：

```sh
bash tools/release.sh <version> --publish
```

若需同时安装到指定设备验证，附加 `--install-serial <adb_serial>`。
