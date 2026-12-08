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
            // Provide ALL FOUR via environment variables in CI or local
            // release builds (B-27: no silent alias/password fallbacks).
            // The debug keystore must never sign a production APK.
            val keystorePath = System.getenv("TALAKO_RELEASE_KEYSTORE")
            val keystorePassword = System.getenv("TALAKO_RELEASE_KEYSTORE_PASSWORD")
            val keyAlias = System.getenv("TALAKO_RELEASE_KEY_ALIAS")
            val keyPassword = System.getenv("TALAKO_RELEASE_KEY_PASSWORD")
            if (!keystorePath.isNullOrBlank() && !keystorePassword.isNullOrBlank()) {
                storeFile = file(keystorePath)
                storePassword = keystorePassword
                if (!keyAlias.isNullOrBlank()) this.keyAlias = keyAlias
                if (!keyPassword.isNullOrBlank()) this.keyPassword = keyPassword
            }
        }
    }

    buildTypes {
        release {
            val releaseConfig = signingConfigs.getByName("release")
            // B-01: fail closed ONLY for release tasks. Gradle also evaluates
            // this block for debug/demo builds, so gating on the requested
            // task graph keeps credential-free debug builds working while a
            // release build without the full keystore env still aborts
            // before packaging (never unsigned/debug-signed).
            // NOTE: minify/shrink intentionally stay off until a device-validated
            // keep-rules pass exists (unobfuscated APK is a known tradeoff).
            val requestedTasks = gradle.startParameter.taskNames.joinToString(" ")
            if (requestedTasks.contains("Release")) {
                val missing = mutableListOf<String>()
                if (System.getenv("TALAKO_RELEASE_KEYSTORE").isNullOrBlank()) {
                    missing.add("TALAKO_RELEASE_KEYSTORE")
                }
                if (System.getenv("TALAKO_RELEASE_KEYSTORE_PASSWORD").isNullOrBlank()) {
                    missing.add("TALAKO_RELEASE_KEYSTORE_PASSWORD")
                }
                if (System.getenv("TALAKO_RELEASE_KEY_ALIAS").isNullOrBlank()) {
                    missing.add("TALAKO_RELEASE_KEY_ALIAS")
                }
                if (System.getenv("TALAKO_RELEASE_KEY_PASSWORD").isNullOrBlank()) {
                    missing.add("TALAKO_RELEASE_KEY_PASSWORD")
                }
                if (missing.isNotEmpty() || releaseConfig.storeFile == null) {
                    throw GradleException(
                        "Release builds require TALAKO_RELEASE_KEYSTORE, " +
                            "TALAKO_RELEASE_KEYSTORE_PASSWORD, TALAKO_RELEASE_KEY_ALIAS " +
                            "and TALAKO_RELEASE_KEY_PASSWORD. Missing: " +
                            missing.joinToString(", ") +
                            ". Refusing to build an unsigned or debug-signed production APK."
                    )
                }
                signingConfig = releaseConfig
            }
            isDebuggable = false
        }
    }
}

flutter {
    source = "../.."
}
