import java.util.Properties

plugins {
    id("com.android.application")
    // START: FlutterFire Configuration
    id("com.google.gms.google-services")
    // END: FlutterFire Configuration
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: reads android/key.properties (gitignored) if it exists, so
// `flutter build appbundle --release` produces a properly signed .aab. The
// upload keystore is created by the user, never by Claude Code: see
// docs/play-store/RELEASE_GUIDE.md. Until key.properties exists, release
// builds fall back to the debug key so `flutter run --release` keeps working.
// Play Console rejects debug-signed bundles.
//   storeFile=<path to the .jks, absolute or relative to android/app/>
//   storePassword=...
//   keyAlias=...
//   keyPassword=...
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseSigning = keystorePropertiesFile.exists()
val keystoreProperties = Properties().apply {
    if (hasReleaseSigning) keystorePropertiesFile.inputStream().use { load(it) }
}

// AdMob App ID (not a secret: it ships inside the APK). Required by the
// google_mobile_ads plugin or the app crashes at launch. This app's real ID
// (admob.google.com -> Apps). Debug builds still show test ads, because the
// ad *unit* IDs in shared/ssd_ads are test IDs outside release mode.
val admobAppId = "ca-app-pub-8836193211558393~1227527466"

android {
    namespace = "com.ssdfarm.delivery_boy_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Play Store application ID: permanent once the app is published.
        // (namespace above stays as the original Kotlin package; it's internal only.)
        applicationId = "com.ssdfarm.delivery"
        manifestPlaceholders["appLabel"] = "SSD Farm Delivery"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        manifestPlaceholders["ADMOB_APP_ID"] = admobAppId
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            // Test builds against the local emulators (firebase/emulator/README.md):
            // `--android-project-arg ssdTest=true` installs as a separate
            // "SSD Delivery TEST" app next to the real one, never replacing it.
            if (project.hasProperty("ssdTest")) {
                applicationIdSuffix = ".test"
                manifestPlaceholders["appLabel"] = "SSD Delivery TEST"
            }
        }
        release {
            // Keep rules for reflection-created classes (see proguard-rules.pro).
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                // No android/key.properties yet: see the comment above.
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
