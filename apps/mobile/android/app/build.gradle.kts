import java.util.Properties

val releaseKeystoreProperties = Properties()
val releaseKeystoreFile = rootProject.file("key.properties")
val hasReleaseKeystoreProperties = releaseKeystoreFile.exists()
val allowDebugReleaseSigning =
    providers.environmentVariable("VOICEINPUTBRIDGE_ALLOW_DEBUG_RELEASE_SIGNING").orNull == "1"
val isReleaseBuildRequested =
    gradle.startParameter.taskNames.any { taskName ->
        taskName.contains("release", ignoreCase = true)
    }

if (hasReleaseKeystoreProperties) {
    releaseKeystoreFile.inputStream().use(releaseKeystoreProperties::load)
}

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.jiang.voiceinputbridge"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    signingConfigs {
        if (hasReleaseKeystoreProperties) {
            create("release") {
                val storeFilePath = releaseKeystoreProperties.getProperty("storeFile")
                    ?: throw GradleException("key.properties is missing storeFile")
                storeFile = rootProject.file(storeFilePath)
                storePassword = releaseKeystoreProperties.getProperty("storePassword")
                    ?: throw GradleException("key.properties is missing storePassword")
                keyAlias = releaseKeystoreProperties.getProperty("keyAlias")
                    ?: throw GradleException("key.properties is missing keyAlias")
                keyPassword = releaseKeystoreProperties.getProperty("keyPassword")
                    ?: throw GradleException("key.properties is missing keyPassword")
            }
        }
    }

    defaultConfig {
        applicationId = "com.jiang.voiceinputbridge"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Public tester builds must use explicit release signing material.
            // A debug-signing override is available only for local smoke builds.
            signingConfig = if (hasReleaseKeystoreProperties) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}

if (isReleaseBuildRequested && !hasReleaseKeystoreProperties && !allowDebugReleaseSigning) {
    throw GradleException(
        "Release builds require apps/mobile/android/key.properties. Copy key.properties.example " +
            "and supply real signing material, or set VOICEINPUTBRIDGE_ALLOW_DEBUG_RELEASE_SIGNING=1 " +
            "for local smoke builds only."
    )
}
