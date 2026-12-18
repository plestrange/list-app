plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.plestrange.lists"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Permanent: changing it makes a different app, and the installed one's data is lost.
        applicationId = "com.plestrange.lists"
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
    }

    // Release builds are signed with the upload key in ~/.config/lists/ (CI fetches it from
    // Secret Manager into the same place; see infra/phone.tf). Without it, they fall back to
    // the debug key, so `flutter run --release` still works on another machine.
    val keyDir = file("${System.getProperty("user.home")}/.config/lists")
    val uploadKey = keyDir.resolve("android-upload.p12")
    val uploadPassword = keyDir.resolve("android-upload.password")
    signingConfigs {
        if (uploadKey.exists() && uploadPassword.exists()) {
            create("upload") {
                storeFile = uploadKey
                storeType = "PKCS12"
                storePassword = uploadPassword.readText().trim()
                keyAlias = "upload"
                keyPassword = storePassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("upload")
                ?: signingConfigs.getByName("debug")
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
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
