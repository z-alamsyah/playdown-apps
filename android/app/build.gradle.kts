import java.io.File

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing = the Tauri app's key (CN=Playdown, alias "playdown"), so the
// release build installs over Tauri 1.0.x as an update and keeps its Android
// Keystore key: REL-1 then unseals the migrated tokens. The key and its
// password stay outside the project (PLAYDOWN_SIGNING_DIR, default
// ~/.playdown-signing: playdown-release.jks + pass). Without them the release
// build falls back to the debug key (a warning is logged; such an APK cannot
// update the Tauri app).
val signingDir = File(System.getenv("PLAYDOWN_SIGNING_DIR") ?: (System.getProperty("user.home") + "/.playdown-signing"))
val releaseKeystore = File(signingDir, "playdown-release.jks")
val releasePassFile = File(signingDir, "pass")
val hasReleaseKey = releaseKeystore.isFile && releasePassFile.isFile

// ABIs packed into a non-split APK = the ABIs Flutter builds for (BR-D7).
// Without --split-per-abi the Flutter Gradle plugin sets abiFilters to all three
// default ABIs whatever --target-platform says, but it copies libflutter.so and
// libapp.so only for the target platforms. A `--target-platform android-arm64`
// release APK then also carried armeabi-v7a and x86_64 plugin libraries
// (barhopper, dartjni, camera) without libflutter: a 32-bit ARM or x86_64 device
// would install it, pick that ABI and fail to start. Narrowing abiFilters to
// the target platforms keeps only ABIs that can run; such devices refuse the
// install, as with the old arm64 split. Null = leave Flutter's default (no
// target platform given, split per ABI, or -Pdisable-abi-filtering=true).
val flutterPlatformAbis = mapOf(
    "android-arm" to "armeabi-v7a",
    "android-arm64" to "arm64-v8a",
    "android-x64" to "x86_64",
)
val targetPlatformAbis: List<String>? = run {
    val platforms = project.findProperty("target-platform")?.toString()
    val splitPerAbi = project.findProperty("split-per-abi")?.toString()?.toBoolean() ?: false
    val noFiltering = project.findProperty("disable-abi-filtering")?.toString()?.toBoolean() ?: false
    if (platforms.isNullOrBlank() || splitPerAbi || noFiltering) {
        null
    } else {
        platforms.split(",").map { it.trim() }.filter { it.isNotEmpty() }.map {
            flutterPlatformAbis[it] ?: throw GradleException("playdown: unknown target platform $it")
        }
    }
}

android {
    namespace = "com.zico.playdown.mobile"
    // As on main; Flutter 3.32.8 (iOS 12) would take older ones.
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Same id as the Tauri app so the release build installs as an update.
        applicationId = "com.zico.playdown.mobile"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["appLabel"] = "Playdown"
        // Replaces the filter the Flutter plugin set when it was applied (above).
        targetPlatformAbis?.let { abis ->
            ndk {
                abiFilters.clear()
                abiFilters.addAll(abis)
            }
        }
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                val pass = releasePassFile.readText().trim()
                storeFile = releaseKeystore
                storePassword = pass
                keyAlias = "playdown"
                keyPassword = pass
            }
        }
    }

    buildTypes {
        debug {
            // Installs next to the Tauri app (com.zico.playdown.mobile).
            applicationIdSuffix = ".dev"
            manifestPlaceholders["appLabel"] = "Playdown dev"
        }
        release {
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                logger.warn("playdown: release key not found in $signingDir, signing the release build with the debug key")
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // The WebViews' proxy (PdBrowserChannel). The same version as
    // webview_flutter_android, which does not pass it on.
    implementation("androidx.webkit:webkit:1.15.0")
}
