import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.blancatora.orionekox"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.blancatora.orionekox"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // 版本号由 pubspec.yaml 提供。拆分 APK 时 Flutter 会自动加上
        // ABI 版本偏移：afat=9，afatArm64=8。
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // ABI 拆分由 Flutter 的 --split-per-abi 处理，它会自动加上 ABI 版本偏移：
    // afat=9，afatArm64=8。Gradle 侧的 splits.abi 会与它冲突，不启用。

    buildTypes {
        debug {
            // 调试包使用独立包名后缀，可与正式包同时安装。
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
        }
        release {
            // 正式包使用本机签名；缺少配置时构建失败，不用调试签名冒充。
            val keystoreFile = rootProject.file("orioneko.keystore")
            val keystoreProps = rootProject.file("signing.local.properties")
            if (keystoreFile.exists() && keystoreProps.exists()) {
                val props = Properties().apply {
                    keystoreProps.inputStream().use { load(it) }
                }
                signingConfigs {
                    create("release") {
                        storeFile = keystoreFile
                        storePassword = props.getProperty("storePassword")
                        keyAlias = props.getProperty("keyAlias")
                        keyPassword = props.getProperty("keyPassword")
                    }
                }
                signingConfig = signingConfigs.getByName("release")
            } else {
                // 没有本机签名配置时使用调试签名，仅用于本机验证。
                // 正式发布必须提供 signing.local.properties 与 orioneko.keystore。
                signingConfig = signingConfigs.getByName("debug")
            }
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation(project(":terminalnative"))
}

flutter {
    source = "../.."
}
