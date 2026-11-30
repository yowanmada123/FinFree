import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Kunci rilis (android/key.properties + app/finfree-release.jks).
// Simpan salinan kedua file ini di tempat aman: tanpa kunci yang sama,
// update aplikasi tidak bisa dipasang di atas versi lama (data bisa hilang).
val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "id.finfree.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "id.finfree.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it as String) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    // Debug, profile & release memakai kunci yang SAMA. Kalau berbeda,
    // `flutter run` otomatis meng-uninstal versi lama saat berganti
    // debug <-> release, dan semua data di HP ikut terhapus.
    val appSigning = if (keystorePropertiesFile.exists())
        signingConfigs.getByName("release")
    else
        signingConfigs.getByName("debug")

    buildTypes {
        release {
            signingConfig = appSigning
        }
        debug {
            signingConfig = appSigning
        }
        getByName("profile") {
            signingConfig = appSigning
        }
    }
}

flutter {
    source = "../.."
}
