plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// Credentials come from the environment (CI secrets); never from the source tree.
val apiId: String = System.getenv("CLOUDORA_API_ID") ?: ""
val apiHash: String = System.getenv("CLOUDORA_API_HASH") ?: ""
val obf: String = System.getenv("CLOUDORA_OBF") ?: ""

android {
    namespace = "com.cloudora.lite"
    compileSdk = 35
    ndkVersion = System.getenv("ANDROID_NDK_VERSION")

    defaultConfig {
        applicationId = "com.cloudora.lite"
        minSdk = 24
        targetSdk = 35
        versionCode = 2
        versionName = "0.2.0"
        // One ABI keeps the APK small; same as the Flutter build.
        ndk { abiFilters += "arm64-v8a" }
        buildConfigField("long", "API_ID", "${apiId.ifEmpty { "0" }}L")
        buildConfigField("String", "API_HASH", "\"$apiHash\"")
        buildConfigField("String", "OBF", "\"$obf\"")
        externalNativeBuild { cmake { cppFlags += "-Os" } }
    }

    buildFeatures { buildConfig = true }

    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
            version = "3.22.1"
        }
    }

    // Owner keystore for real releases, passed through the environment (never committed).
    val keystore = System.getenv("CLOUDORA_KEYSTORE").orEmpty()
    if (keystore.isNotEmpty()) {
        signingConfigs {
            create("owner") {
                storeFile = file(keystore)
                storePassword = System.getenv("CLOUDORA_KEYSTORE_PASSWORD").orEmpty()
                keyAlias = System.getenv("CLOUDORA_KEY_ALIAS").orEmpty()
                keyPassword = System.getenv("CLOUDORA_KEY_PASSWORD").orEmpty()
            }
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Test builds are signed with the debug key so the APK installs.
            // A real release must use the owner's keystore (see docs/RELEASE.md).
            signingConfig = signingConfigs.getByName(if (keystore.isNotEmpty()) "owner" else "debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }

    packaging {
        // libtdjson.so is already stripped; keep it uncompressed-friendly and small.
        jniLibs { useLegacyPackaging = false }
        resources.excludes += setOf("/META-INF/*.version", "/kotlin/**", "DebugProbesKt.bin")
    }
}

dependencies {
    // The only library: a virtualised list. Everything else is the Android framework.
    implementation("androidx.recyclerview:recyclerview:1.3.2")
}
