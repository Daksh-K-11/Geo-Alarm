import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

// ---------------------------------------------------------------------------
// Secrets. Both files live in android/ and are git-ignored (see .gitignore).
//
//   local.properties : MAPS_API_KEY=AIza...        (Google Maps + Places key)
//   key.properties   : storeFile / storePassword / keyAlias / keyPassword
//
// CI can supply MAPS_API_KEY as an environment variable instead.
// ---------------------------------------------------------------------------
fun loadProperties(name: String): Properties = Properties().apply {
    val file = rootProject.file(name)
    if (file.exists()) file.inputStream().use { load(it) }
}

val localProperties = loadProperties("local.properties")
val keystoreProperties = loadProperties("key.properties")

val mapsApiKey: String =
    (localProperties.getProperty("MAPS_API_KEY") ?: System.getenv("MAPS_API_KEY") ?: "").trim()
if (mapsApiKey.isEmpty()) {
    logger.warn(
        "WARNING: MAPS_API_KEY is not set in android/local.properties. " +
            "The map will be blank and place search disabled until you add it.",
    )
}

val hasReleaseKeystore: Boolean =
    listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
        .all { !keystoreProperties.getProperty(it).isNullOrBlank() } &&
        rootProject.file(keystoreProperties.getProperty("storeFile")).exists()

// "Vigil Test": installs next to the version from Play, whose signature a local
// build cannot match. Never upload one.
//   flutter build apk --release --android-project-arg=testCopy=true
val testCopy: Boolean = providers.gradleProperty("testCopy").orNull == "true"

android {
    namespace = "com.geoalarm.app"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // Required by flutter_local_notifications (java.time backport).
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // Permanent once uploaded to Play. The namespace above is only internal.
        applicationId = "com.vigilalarm.app"
        // 24 is required by google_maps_flutter_android.
        minSdk = maxOf(24, flutter.minSdkVersion)
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
        manifestPlaceholders["MAPS_API_KEY"] = mapsApiKey
    }

    signingConfigs {
        if (hasReleaseKeystore) {
            create("release") {
                storeFile = rootProject.file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    // 16 KB page size: uncompressed, page-aligned .so packaging.
    packaging {
        jniLibs {
            useLegacyPackaging = false
        }
    }

    // AGP 9.3.1's lint crashes (NoSuchMethodError in JavaDocParser) while
    // analysing Java sources of the google_maps_flutter_android plugin, in- or
    // out-of-process. That is a toolchain bug, not an app defect, and it would
    // block every release build. Re-enable once AGP ships a fixed lint.
    lint {
        checkReleaseBuilds = false
    }

    if (testCopy) sourceSets.getByName("release").res.srcDir("src/testCopy/res")

    buildTypes {
        release {
            if (testCopy) applicationIdSuffix = ".test"
            signingConfig = if (hasReleaseKeystore) {
                signingConfigs.getByName("release")
            } else {
                logger.warn(
                    "WARNING: android/key.properties not found - release build is " +
                        "signed with the DEBUG key and cannot be uploaded to Play.",
                )
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
