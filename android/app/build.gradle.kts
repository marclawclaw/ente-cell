plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Ente's build of ONNX Runtime, which the Rust side loads at run time.
repositories {
    exclusiveContent {
        forRepository {
            ivy {
                name = "enteOnnxRuntimePackaging"
                url = uri("https://github.com/ente/ort-packaging/releases/download")
                patternLayout {
                    artifact("ort-[revision]/[artifact]-[revision].[ext]")
                }
                metadataSources { artifact() }
            }
        }
        filter { includeGroup("io.ente.onnxruntime") }
    }
}

android {
    namespace = "io.github.marclawclaw.people_game"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "io.github.marclawclaw.people_game"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Libraries from Maven come for every processor, but the app only for those
    // it is built for. On any other it would install and then fail to start.
    val abis =
        mapOf("android-arm" to "armeabi-v7a", "android-arm64" to "arm64-v8a", "android-x64" to "x86_64")
    val targets = (findProperty("target-platform") as String?)?.split(",") ?: abis.keys
    val unused = (abis.filterKeys { it !in targets }.values + "x86")

    packaging {
        jniLibs {
            pickFirsts += "**/libc++_shared.so"
            useLegacyPackaging = false
            excludes += unused.map { "lib/$it/**" }
        }
    }

    buildTypes {
        release {
            // For trying out. The release workflow signs again with the real key, which
            // no build script gets to see.
            signingConfig = signingConfigs.getByName("debug")
        }
        debug {
            applicationIdSuffix = ".debug"
            versionNameSuffix = "-debug"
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
    implementation("io.ente.onnxruntime:onnxruntime-webgpu-android:1.31.0-r1@aar")
}
