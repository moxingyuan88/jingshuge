plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.jingshuge.app"
    compileSdk = flutter.compileSdkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.jingshuge.app"
        // Shared Rust engine libraries are built for Android API 24+.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Release signing is not configured yet; local release builds use debug keys.
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    // Dependency AARs (jni_flutter) still carry an armeabi-v7a helper library,
    // but the shared engine only ships arm64-v8a and x86_64. Drop the leftover
    // so 32-bit devices are rejected at install time instead of crashing.
    packaging {
        jniLibs {
            excludes += "lib/armeabi-v7a/**"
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
