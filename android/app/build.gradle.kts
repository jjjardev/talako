plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.talako.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.talako.app"
        // Pinned for verifiability (D-R47): API 24 = Android 7.0.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    flavorDimensions += "app"
    productFlavors {
        create("prod") {
            dimension = "app"
        }
        create("demo") {
            dimension = "app"
            applicationIdSuffix = ".demo"
            resValue("string", "app_name", "TalaKo Demo")
            versionNameSuffix = "-demo"
        }
    }

    signingConfigs {
        create("release") {
            // Provide these via environment variables in CI or local release
            // builds. The debug keystore must never sign a production APK.
            val keystorePath = System.getenv("TALAKO_RELEASE_KEYSTORE")
            val keystorePassword = System.getenv("TALAKO_RELEASE_KEYSTORE_PASSWORD")
            val keyAlias = System.getenv("TALAKO_RELEASE_KEY_ALIAS")
            val keyPassword = System.getenv("TALAKO_RELEASE_KEY_PASSWORD")
            if (!keystorePath.isNullOrBlank() && !keystorePassword.isNullOrBlank()) {
                storeFile = file(keystorePath)
                storePassword = keystorePassword
                this.keyAlias = keyAlias ?: "talako"
                this.keyPassword = keyPassword ?: keystorePassword
            }
        }
    }

    buildTypes {
        release {
            val releaseConfig = signingConfigs.getByName("release")
            // Fail closed: a release build without a supplied keystore must
            // never produce an unsigned or debug-signed APK. Gradle evaluates
            // this configuration for every assembleRelease invocation, so the
            // build aborts before packaging rather than shipping an unverifiable
            // artifact.
            if (releaseConfig.storeFile == null) {
                throw GradleException(
                    "Release builds require TALAKO_RELEASE_KEYSTORE and " +
                        "TALAKO_RELEASE_KEYSTORE_PASSWORD. Refusing to build " +
                        "an unsigned or debug-signed production APK."
                )
            }
            signingConfig = releaseConfig
            isDebuggable = false
        }
    }
}

flutter {
    source = "../.."
}
