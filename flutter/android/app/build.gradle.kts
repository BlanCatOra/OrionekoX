import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val targetPlatformProp = (project.findProperty("target-platform") as String?)
    ?.split(",")
    ?.map { it.trim() }
    ?.filter { it.isNotEmpty() }
    ?.toSet()
    ?: emptySet()

val requestedAbis: List<String> = when {
    targetPlatformProp == setOf("android-arm64") -> listOf("arm64-v8a")
    targetPlatformProp == setOf("android-x64") -> listOf("x86_64")
    targetPlatformProp.containsAll(setOf("android-arm64", "android-x64")) ->
        listOf("arm64-v8a", "x86_64")
    else -> listOf("arm64-v8a", "x86_64")
}

val abiVersionSuffix: Int = when (requestedAbis.toSet()) {
    setOf("arm64-v8a") -> 8
    setOf("x86_64") -> 6
    else -> 9
}

val signingProps = Properties().apply {
    val propsFile = listOf(
        rootProject.file("signing.local.properties"),
        rootProject.file("../../signing.local.properties"),
    ).firstOrNull { it.exists() }
    propsFile?.inputStream()?.use { load(it) }
}

fun resolveSigningValue(primaryKey: String, fallbackKey: String): String? {
    for (key in listOf(primaryKey, fallbackKey)) {
        val v = signingProps.getProperty(key)
            ?: (project.findProperty(key) as String?)
            ?: System.getenv(key)
        if (!v.isNullOrBlank()) return v.trim()
    }
    return null
}

val resolvedKeystoreFile = listOf(
    rootProject.file("orioneko.keystore"),
    rootProject.file("../../TMessagesProj/config/orioneko.keystore"),
).firstOrNull { it.exists() }

val resolvedStorePassword = resolveSigningValue("RELEASE_STORE_PASSWORD", "storePassword")
val resolvedKeyAlias = resolveSigningValue("RELEASE_KEY_ALIAS", "keyAlias")
val resolvedKeyPassword = resolveSigningValue("RELEASE_KEY_PASSWORD", "keyPassword")
val hasLocalSigning = resolvedKeystoreFile != null &&
    resolvedStorePassword != null &&
    resolvedKeyAlias != null &&
    resolvedKeyPassword != null

abstract class StageHarnessBridge : DefaultTask() {
    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val script: RegularFileProperty

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @TaskAction
    fun stage() {
        val source = script.get().asFile
        source.copyTo(outputDirectory.get().asFile.resolve(source.name), overwrite = true)
    }
}

androidComponents.onVariants { variant ->
    val stageBridge = tasks.register<StageHarnessBridge>("stage${variant.name.replaceFirstChar { it.uppercaseChar() }}HarnessBridge") {
        script.set(rootProject.file("../../tools/ox-harness-bridge.py"))
        outputDirectory.set(layout.buildDirectory.dir("generated/oxHarnessAssets/${variant.name}"))
    }
    variant.sources.assets?.addGeneratedSourceDirectory(stageBridge, StageHarnessBridge::outputDirectory)
}

android {
    namespace = "io.github.blancatora.orionekox"
    compileSdk = maxOf(37, flutter.compileSdkVersion)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.blancatora.orionekox"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // 基础版本号由 pubspec.yaml 提供，末位按构建目标 ABI 派生：双架构=9，arm64=8，x86_64=6。
        versionCode = flutter.versionCode * 10 + abiVersionSuffix
        versionName = flutter.versionName
        ndk {
            abiFilters.clear()
            abiFilters.addAll(requestedAbis)
        }
    }

    // 容器后端二进制：从产品仓库既有 jniLibs 打包进 APK。
    sourceSets {
        getByName("main") {
            java.srcDir(rootProject.file("../../shared/android/src/main/java"))
            jniLibs.srcDirs(
                rootProject.file("../../TMessagesProj/src/main/jniLibs"),
            )
        }
    }

    // 开启传统打包，使安装时将 .so 解压到 nativeLibraryDir，供 proot 可执行启动。
    packaging {
        jniLibs {
            excludes += "**/libonnxruntime4j_jni.so"
            useLegacyPackaging = true
        }
    }

    signingConfigs {
        getByName("debug") {
            if (hasLocalSigning) {
                storeFile = resolvedKeystoreFile
                storePassword = resolvedStorePassword
                keyAlias = resolvedKeyAlias
                keyPassword = resolvedKeyPassword
            }
        }
        if (hasLocalSigning) {
            create("release") {
                storeFile = resolvedKeystoreFile
                storePassword = resolvedStorePassword
                keyAlias = resolvedKeyAlias
                keyPassword = resolvedKeyPassword
            }
        }
    }

    buildTypes {
        debug {
            // 调试包使用独立包名后缀，可与正式包同时安装。
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
            signingConfig = signingConfigs.getByName("debug")
        }
        release {
            signingConfig = if (hasLocalSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

val requireReleaseSigning = (project.findProperty("requireReleaseSigning") as String?) == "true"
if (requireReleaseSigning) {
    tasks.configureEach {
        if (name == "preReleaseBuild") {
            doFirst {
                if (!hasLocalSigning) {
                    throw GradleException(
                        "Release signing requires a local keystore and signing.local.properties or environment variables.",
                    )
                }
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    runtimeOnly("com.microsoft.onnxruntime:onnxruntime-android:1.23.2")
    implementation(project(":terminalnative"))
    implementation("org.hjson:hjson:3.1.0")
    implementation("io.github.dokar3:quickjs-kt-android:1.0.18")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.mockito:mockito-core:5.20.0")
    testImplementation("org.json:json:20240303")
}

flutter {
    source = "../.."
}
