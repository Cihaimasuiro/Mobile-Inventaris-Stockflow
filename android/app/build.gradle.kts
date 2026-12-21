import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseKeystore = keystorePropertiesFile.exists()
if (hasReleaseKeystore) {
    FileInputStream(keystorePropertiesFile).use { keystoreProperties.load(it) }
}
val requireReleaseSigning =
    (project.findProperty("requireReleaseSigning") as String?)?.toBoolean() == true ||
        System.getenv("REQUIRE_RELEASE_SIGNING")?.toBoolean() == true

android {
    namespace = "com.stokflow.stokflow"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.stokflow.stokflow"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                    ?: error("keyAlias wajib ada di android/key.properties")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                    ?: error("keyPassword wajib ada di android/key.properties")
                storeFile = file(
                    keystoreProperties.getProperty("storeFile")
                        ?: error("storeFile wajib ada di android/key.properties"),
                )
                storePassword = keystoreProperties.getProperty("storePassword")
                    ?: error("storePassword wajib ada di android/key.properties")
            }
        }
    }

    buildTypes {
        release {
            if (hasReleaseKeystore) {
                signingConfig = signingConfigs.getByName("release")
            } else if (requireReleaseSigning) {
                error("Release signing diwajibkan (-PrequireReleaseSigning=true) tetapi android/key.properties tidak ditemukan.")
            } else {
                // Fallback untuk build dev/beta lokal saat keystore rilis belum disuntikkan.
                signingConfig = signingConfigs.getByName("debug")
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
