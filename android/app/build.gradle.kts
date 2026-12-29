
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.hds.app.hds"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.hds.app.hds"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    signingConfigs {
        if (System.getenv("HDS_BETA_KEYSTORE") != null) {
            create("beta") {
                storeFile = file(System.getenv("HDS_BETA_KEYSTORE"))
                storePassword = System.getenv("HDS_BETA_STORE_PASSWORD")
                keyAlias = "hds"
                keyPassword = System.getenv("HDS_BETA_STORE_PASSWORD")
            }
        }
    }
    buildTypes {
        release {
            proguardFiles("hds-handwriting.pro")
            proguardFiles("hds-voice.pro")
            proguardFiles("hds-workmanager.pro")
            signingConfig = signingConfigs.findByName("beta") ?: signingConfigs.getByName("debug")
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

// HDS dictation. Resolve only the pinned Android runtime from the upstream release.
repositories {
    ivy {
        url = uri("https://github.com/k2-fsa/sherpa-onnx/releases/download")
        patternLayout { artifact("v[revision]/[artifact]-[revision].[ext]") }
        metadataSources { artifact() }
        content { includeModule("com.k2fsa", "sherpa-onnx") }
    }
}

dependencies {
    implementation("com.k2fsa:sherpa-onnx:1.13.2@aar")
    implementation("com.google.mlkit:digital-ink-recognition:19.0.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

