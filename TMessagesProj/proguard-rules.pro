# R8 / ProGuard 规则（1.0.x）
#
# P9-2 的移除验证要求：产物里不能有 libtmessages / vpn / proxy / singbox / libbox。
# APK 里确实没有，但这份规则文件当时还留着 `-keep class libbox.**`、
# `-keep class org.telegram.messenger.vpn.**`、`org.webrtc.*`、
# `org.telegram.messenger.*`、`org.telegram.tgnet.**`、`jlatexmath` 这些
# 指向已删类/已删模块的 keep 项。它们不会让构建失败（R8 对不存在的类只是忽略），
# 但会让「这个项目还在用 VPN 库吗」这种问题在源码层面看起来答案是「是」。
#
# 下面只保留 P7 之后真实存在的依赖需要的规则。

# ── Google Play Services Vision（ui_ocr 工具用）─────────────────────
# 官方要求：gms 的 entry point 与带 @KeepName 的成员不能被裁。
-keep public class com.google.android.gms.* { public *; }
-keepnames @com.google.android.gms.common.annotation.KeepName class *
-keepclassmembernames class * {
    @com.google.android.gms.common.annotation.KeepName *;
}

# ── AndroidX 注解 ─────────────────────────────────────────────────
-keep @interface androidx.annotation.Keep
-keep @androidx.annotation.Keep class * { *; }
-keepclasseswithmembers class * { @androidx.annotation.Keep *; }

# ── OxUI 自有代码 ─────────────────────────────────────────────────
#
# OxUI 大量用反射读取 Agent 的 JSON 字段（OxAgent.fromJson）、
# 按名字拼资源（provider 图标、皮肤令牌），以及用 tag 找 View。
# 这些路径 R8 看不见，必须整体保留 org.telegram.ox 的字段名。
-keep class org.telegram.ox.** { *; }
-keepnames class org.telegram.ox.** { *; }

# 终端 native 绑定：JNI 方法名是 Java_org_telegram_ox_ui_terminal_TerminalPty_*
# 一端写死在 C++ 里，改名就对不上。
-keepclasseswithmembernames class org.telegram.ox.ui.terminal.** {
    native <methods>;
}

# ── JNI / WebView ────────────────────────────────────────────────
-keepclasseswithmembernames class * {
    native <methods>;
}
-keepclassmembers class ** {
    @android.webkit.JavascriptInterface <methods>;
}

# ── 不存在的可选依赖，别让 R8 报警 ────────────────────────────────
# 第三方库里有时引用这些坐标，但我们没打包它们。
-dontwarn org.checkerframework.**
-dontwarn javax.annotation.**
-dontwarn org.conscrypt.**
-dontwarn org.bouncycastle.**
-dontwarn org.openjsse.**
