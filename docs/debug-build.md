# 调试包

调试包的包名为 `io.github.blancatora.orionekox.debug`，桌面显示「OrionekoX Debug」。它与正式包 `io.github.blancatora.orionekox` 可以同时安装，各自保存数据。

## 构建与安装

从仓库根目录运行：

```sh
cd flutter
flutter build apk --debug --target-platform android-arm64
adb devices -l
adb -s "$ADB_SERIAL" install -r build/app/outputs/flutter-apk/app-debug.apk
```

将 `ADB_SERIAL` 设为目标设备的序列号。若目标是 x86_64 模拟器，将目标平台改为 `android-x64`；需要一个同时覆盖两种架构的 APK 时，使用 `android-arm64,android-x64`。重新构建会覆盖同名输出文件。

覆盖安装要求签名匹配。遇到安装失败时，先核对包名、架构、版本号和签名。全新安装测试可使用独立模拟器。环境配置见[构建文档](DEVELOPMENT.md)。
