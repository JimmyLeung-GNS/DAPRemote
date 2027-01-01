import java.util.Base64

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// An offline build has no browser callback. Decode only the names of
// nonempty public configuration inputs. Never print the build arguments.
val recoveryInputs = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(',').mapNotNull { item ->
        val value = runCatching { String(Base64.getDecoder().decode(item), Charsets.UTF_8) }
            .getOrNull() ?: return@mapNotNull null
        if (value.substringAfter('=', "").isEmpty()) null else value.substringBefore('=')
    }.toSet()
val accountCallback = recoveryInputs.containsAll(listOf(
    "DAP_ISSUER", "DAP_CLIENT", "DAP_AUDIENCE", "DAP_ACCOUNT_ISSUER"
))

android {
    namespace = "org.dx340.remote.dx340_phone"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_21.toString()
    }

    defaultConfig {
        applicationId = "org.dx340.remote.controller"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 31
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // Development beta only. Keep this existing identity outside Git.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

// An offline build must not register a browser link, even on a disabled
// activity. Only a fully configured build needs the callback manifest.
androidComponents {
    onVariants { variant ->
        if (accountCallback) {
            variant.sources.manifests.addStaticManifestFile("src/account/AndroidManifest.xml")
        }
    }
}

dependencies { implementation(project(":controller-core")) }

flutter {
    source = "../.."
}

apply(from = rootProject.file("../../android/development-signing.gradle"))
