plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release builds are signed with the upload key in ~/.config/lists/ (CI fetches it from
// Secret Manager into the same place; see infra/phone.tf). Without it, a release build
// fails (below) unless LISTS_DEBUG_SIGNED=1 says a debug-signed one is wanted, as for pull
// request checks: a debug-signed build sent to the phones can't install over the app, and
// the way out (uninstalling) wipes the phone's data. LISTS_KEY_DIR overrides the folder.
val keyDir = file(
    System.getenv("LISTS_KEY_DIR") ?: "${System.getProperty("user.home")}/.config/lists",
)
val uploadKey = keyDir.resolve("android-upload.p12")
val uploadPassword = keyDir.resolve("android-upload.password")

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

// Refuse to make a release build without the upload key, unless asked to (see above).
gradle.taskGraph.whenReady {
    val buildsRelease = allTasks.any { it.project == project && it.name.contains("Release") }
    val hasUploadKey = android.signingConfigs.findByName("upload") != null
    if (buildsRelease && !hasUploadKey && System.getenv("LISTS_DEBUG_SIGNED") != "1") {
        throw GradleException(
            "No upload key in ${keyDir}: a release build would be signed with the debug " +
                "key and couldn't install over the app on the phones. Set " +
                "LISTS_DEBUG_SIGNED=1 if a debug-signed release build is what you want.",
        )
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
