import java.util.Properties
import java.util.zip.ZipFile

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

val resolvedKeystoreFile = rootProject.file("orioneko.keystore").takeIf { it.isFile }

val resolvedStorePassword = resolveSigningValue("RELEASE_STORE_PASSWORD", "storePassword")
val resolvedKeyAlias = resolveSigningValue("RELEASE_KEY_ALIAS", "keyAlias")
val resolvedKeyPassword = resolveSigningValue("RELEASE_KEY_PASSWORD", "keyPassword")

val xiaomiIslandAppId = providers.gradleProperty("oxXiaomiIslandAppId").orElse("")
val xiaomiIslandDebugAppId = providers.gradleProperty("oxXiaomiIslandDebugAppId").orElse("")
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

val wakeEngineAar = providers.gradleProperty("oxWakeEngineAar").orNull
    ?.let { rootProject.file(it).canonicalFile }
val wakeModelDir = providers.gradleProperty("oxWakeModelDir").orNull?.let(rootProject::file)
val offlineSpeechEngineAar = providers.gradleProperty("oxOfflineSpeechEngineAar").orNull
    ?.let { rootProject.file(it).canonicalFile }
if ((wakeEngineAar == null) != (wakeModelDir == null)) {
    throw GradleException("Set both oxWakeEngineAar and oxWakeModelDir for the local wake experiment.")
}
if (wakeEngineAar != null && offlineSpeechEngineAar != null && wakeEngineAar != offlineSpeechEngineAar) {
    throw GradleException("Use the same Sherpa AAR for oxWakeEngineAar and oxOfflineSpeechEngineAar.")
}
val sherpaEngineAar = wakeEngineAar ?: offlineSpeechEngineAar
if (sherpaEngineAar != null) {
    val property = if (wakeEngineAar != null) "oxWakeEngineAar" else "oxOfflineSpeechEngineAar"
    if (!sherpaEngineAar.isFile) throw GradleException("$property must point to a local Sherpa AAR.")
    val selectedAbiPrefixes = requestedAbis.map { "jni/$it/" }
    val expected = selectedAbiPrefixes.map { "${it}libsherpa-onnx-jni.so" }.toSet()
    val nativeEntries = ZipFile(sherpaEngineAar).use { archive ->
        archive.entries().asSequence().map { it.name }
            .filter { entry -> entry.endsWith(".so") && selectedAbiPrefixes.any { entry.startsWith(it) } }
            .toSet()
    }
    if (nativeEntries != expected) {
        throw GradleException("$property must contain only the Sherpa JNI library for each selected ABI.")
    }
}

abstract class StageWakeModel : DefaultTask() {
    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val modelDir: DirectoryProperty

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @TaskAction
    fun stage() {
        val model = modelDir.get().asFile
        val destination = outputDirectory.get().asFile.resolve("ox_wake")
        destination.mkdirs()
        for (part in listOf("encoder", "decoder", "joiner")) {
            val source = model.resolve("$part-epoch-12-avg-2-chunk-16-left-64.int8.onnx")
            source.copyTo(destination.resolve("$part.onnx"), overwrite = true)
        }
        val tokens = model.resolve("tokens.txt")
        tokens.copyTo(destination.resolve("tokens.txt"), overwrite = true)
        val keyword = model.resolve("test_wavs/test_keywords.txt").readLines()
            .firstOrNull { it.trimEnd().endsWith("@文森特卡索") }
            ?: throw GradleException("The official test keyword 文森特卡索 is missing.")
        destination.resolve("keywords.txt").writeText(keyword + "\n")
        model.resolve("test_wavs/3.wav").copyTo(destination.resolve("probe.wav"), overwrite = true)
        val alternate = model.resolve("test_wavs/5.wav")
        val alternateProbe = destination.resolve("probe-alternate.wav")
        if (alternate.isFile) alternate.copyTo(alternateProbe, overwrite = true) else alternateProbe.delete()
    }
}

androidComponents.onVariants { variant ->
    val stageBridge = tasks.register<StageHarnessBridge>("stage${variant.name.replaceFirstChar { it.uppercaseChar() }}HarnessBridge") {
        script.set(rootProject.file("../../tools/ox-harness-bridge.py"))
        outputDirectory.set(layout.buildDirectory.dir("generated/oxHarnessAssets/${variant.name}"))
    }
    variant.sources.assets?.addGeneratedSourceDirectory(stageBridge, StageHarnessBridge::outputDirectory)
    if (variant.buildType == "debug" && wakeModelDir != null) {
        val stageWakeModel = tasks.register<StageWakeModel>("stageDebugWakeModel") {
            modelDir.set(wakeModelDir)
            outputDirectory.set(layout.buildDirectory.dir("generated/oxWakeAssets/debug"))
        }
        variant.sources.assets?.addGeneratedSourceDirectory(stageWakeModel, StageWakeModel::outputDirectory)
    }
}

android {
    namespace = "io.github.blancatora.orionekox"
    compileSdk = maxOf(37, flutter.compileSdkVersion)
    ndkVersion = flutter.ndkVersion

    buildFeatures {
        aidl = true
        resValues = true
    }

    externalNativeBuild {
        cmake {
            path = file("../../native/workspace_archive/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.blancatora.orionekox"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        if (wakeEngineAar != null) {
            testInstrumentationRunner = "io.github.blancatora.orionekox.runtime.wake.OxWakeInstrumentation"
        }
        // 基础版本号由 pubspec.yaml 提供，末位按构建目标 ABI 派生：双架构=9，arm64=8，x86_64=6。
        versionCode = flutter.versionCode * 10 + abiVersionSuffix
        versionName = flutter.versionName
        resValue("string", "ox_xiaomi_island_app_id", xiaomiIslandAppId.get())
        manifestPlaceholders["oxXiaomiIslandDebug"] = false
        ndk {
            abiFilters.clear()
            abiFilters.addAll(requestedAbis)
        }
        externalNativeBuild {
            cmake {
                arguments += "-DANDROID_STL=none"
                targets += "oxworkspacearchive"
            }
        }
    }

    sourceSets {
        getByName("main") {
            assets.srcDir(rootProject.file("../operit_compiler_assets"))
            assets.srcDir(rootProject.file("../native/workspace_archive/attribution"))
            java.srcDir(rootProject.file("../../shared/android/src/main/java"))
            val oxNetJniLibs = file("build/oxNetJniLibs")
            if (oxNetJniLibs.isDirectory) {
                jniLibs.srcDir(oxNetJniLibs)
            }
        }
        if (wakeEngineAar != null) {
            getByName("debug") {
                java.srcDir("src/wake/kotlin")
                manifest.srcFile("src/wake/AndroidManifest.xml")
            }
        }
        if (offlineSpeechEngineAar != null) {
            getByName("debug").java.srcDir("src/localSpeech/kotlin")
        }
    }

    // 开启传统打包，使安装时将 .so 解压到 nativeLibraryDir，供 proot 可执行启动。
    packaging {
        jniLibs {
            excludes += "**/libonnxruntime4j_jni.so"
            if (sherpaEngineAar != null) {
                // 原版 AAR 的 32 位库会在 ABI 过滤之前进入合并任务。
                excludes += setOf("lib/armeabi-v7a/**", "lib/x86/**")
            }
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
            resValue("string", "ox_xiaomi_island_app_id", xiaomiIslandDebugAppId.get())
            manifestPlaceholders["oxXiaomiIslandDebug"] = true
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
    implementation("dev.rikka.shizuku:api:13.1.5")
    implementation("dev.rikka.shizuku:provider:13.1.5")
    implementation("com.github.MuntashirAkon:libadb-android:3.1.1")
    implementation("org.conscrypt:conscrypt-android:2.5.3")
    implementation("org.hjson:hjson:3.1.0")
    implementation("io.github.dokar3:quickjs-kt-android:1.0.18")
    implementation("com.google.android.gms:play-services-auth:22.0.0")
    implementation("androidx.exifinterface:exifinterface:1.4.1")
    implementation("cz.adaptech.tesseract4android:tesseract4android:4.9.0")
    if (sherpaEngineAar != null) debugImplementation(files(sherpaEngineAar))
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.mockito:mockito-core:5.20.0")
    testImplementation("org.json:json:20240303")
}

flutter {
    source = "../.."
}
