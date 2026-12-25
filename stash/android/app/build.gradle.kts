plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.stash.stash"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.stash.stash"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    packaging {
        jniLibs {
            // Compressed, so an APK sent by hand is about half the size.
            useLegacyPackaging = true
            // Libraries bring every kind of phone along, also when Flutter
            // builds for one.
            if (project.findProperty("target-platform") == "android-arm64") {
                excludes += listOf("lib/armeabi-v7a/**", "lib/x86_64/**", "lib/x86/**")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Already in the app through geolocator; the same version adds nothing.
    implementation("com.google.android.gms:play-services-location:21.2.0")
    // Reads the words in screenshots, on the phone and offline.
    implementation("com.google.mlkit:text-recognition:16.0.1")
}

flutter {
    source = "../.."
}
