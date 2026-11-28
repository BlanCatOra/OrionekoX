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

## 本地呼名唤醒实验包

在 `flutter/` 构建时，可通过两个 Gradle 项目属性提供本地资源。

```sh
ORG_GRADLE_PROJECT_oxWakeEngineAar="$WAKE_ENGINE_AAR" \
  ORG_GRADLE_PROJECT_oxWakeModelDir="$WAKE_MODEL_DIRECTORY" \
  flutter build apk --debug --target-platform android-arm64,android-x64
```

引擎需要 Sherpa ONNX 2.0.3 的静态 ONNX Runtime JNI AAR，仅保留 arm64-v8a、x86_64 两份 `libsherpa-onnx-jni.so`。模型目录提供 `sherpa-onnx-kws-zipformer-wenetspeech-3.3M-2024-01-01` 的 INT8 文件、`tokens.txt` 和 `test_wavs/`。默认调试构建和正式构建不包含模型资源。[Sherpa ONNX 关键词识别模型](https://k2-fsa.github.io/sherpa/onnx/kws/pretrained_models/index.html)

进入「设置 → Android 助手 → 呼名唤醒」。可先用默认词「文森特卡索」试用，也可编辑中文称呼与带声调的拼音。保存或恢复默认后，点「开启监听」让新词生效。授权麦克风与通知后，前台服务在本机识别当前词，可在通知上暂停或关闭。

## 本机转写调试包

在 `flutter/` 构建时，传入 `sherpa-onnx-static-link-onnxruntime-2.0.3.aar`。构建会按所选的 arm64-v8a 和 x86_64 架构打包。与呼名唤醒一起构建时，两项属性可指向同一份 AAR。[Sherpa ONNX 发布页](https://github.com/k2-fsa/sherpa-onnx/releases/tag/v2.0.3)

```sh
ORG_GRADLE_PROJECT_oxOfflineSpeechEngineAar="$SPEECH_ENGINE_AAR" \
  flutter build apk --debug --target-platform android-arm64,android-x64
```

安装 APK 后，在[语音档案](VOICE.md#android-本机转写)导入 SenseVoiceSmall 模型。模型文件约 229 MiB，由用户选择时安装到应用私有目录。
