import java.net.URI
import java.security.MessageDigest
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing credentials, kept out of the repository.
//
// android/key.properties and the keystore it points at are gitignored. When
// they are absent — a fresh clone, or CI without the secret — the release
// build falls back to the debug key so the project still builds, but that
// output must never be published: the Android debug key ships inside every
// SDK, so anyone could sign an update over an app distributed with it.
val keystoreProperties = Properties().apply {
    val f = rootProject.file("key.properties")
    if (f.exists()) f.inputStream().use { load(it) }
}
val hasReleaseSigning = keystoreProperties.getProperty("storeFile") != null &&
        file(keystoreProperties.getProperty("storeFile")).exists()

android {
    namespace = "com.projecthellhound.jarvis_mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.projecthellhound.jarvis"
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
        release {
            if (providers.gradleProperty("jarvisDeviceTest").orNull == "true") {
                isMinifyEnabled = false
                isShrinkResources = false
            }
            proguardFiles("voice-rules.pro")
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                // Buildable without the secret, but not publishable. build_apk.sh
                // checks the signer and refuses to produce a shareable artefact.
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

// Verified upstream Android runtime. Voice models are downloaded separately.
val runtimeVersion = "1.12.20"
val voiceRuntime = rootProject.file(".gradle/sherpa-$runtimeVersion.aar")
val fetchRuntime = tasks.register("fetchVoiceRuntime") {
    outputs.file(voiceRuntime)
    doLast {
        val source = "https://github.com/k2-fsa/sherpa-onnx/releases/download/v$runtimeVersion/sherpa-onnx-$runtimeVersion.aar"
        val bytes = if (voiceRuntime.exists()) voiceRuntime.readBytes() else URI(source).toURL().readBytes()
        val sha = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
        check(sha == "e3905b1258b577d8d374db798618602ceaaff5805cbf9b356ab25267cd98144d")
        if (!voiceRuntime.exists()) voiceRuntime.writeBytes(bytes)
    }
}
tasks.named("preBuild") { dependsOn(fetchRuntime) }

dependencies {
    implementation(files(voiceRuntime).builtBy(fetchRuntime))
    implementation("org.apache.commons:commons-compress:1.27.1")
    implementation("com.google.android.gms:play-services-auth:22.0.0")
}
