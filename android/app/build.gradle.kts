import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Plain flutter run does not pass --dart-define-from-file. Stage only the
// validated public settings for Android debug builds, including hot restarts.
abstract class PrepareCardioConfig : Exec() {
    @get:OutputDirectory abstract val assetsDir: DirectoryProperty
}

androidComponents {
    onVariants(selector().withBuildType("debug")) { variant ->
        val prepare = tasks.register<PrepareCardioConfig>("prepareCardioConfig${variant.name}") {
            val root = rootProject.projectDir.parentFile
            val properties = Properties()
            rootProject.file("local.properties").inputStream().use { properties.load(it) }
            val sdk = File(properties.getProperty("flutter.sdk"))
            val dart = if (File.separatorChar == '\\') "dart.exe" else "dart"
            val config = "config/env.test.json"
            val check = "tool/check_test_config.dart"
            val output = assetsDir.file("flutter_assets/$config")
            workingDir(root)
            inputs.files(root.resolve(config), root.resolve(check), root.resolve("lib/core/app_config.dart"))
            commandLine(sdk.resolve("bin/cache/dart-sdk/bin/$dart"), check, config)
            doFirst { args(output.get().asFile) }
        }
        variant.sources.assets?.addGeneratedSourceDirectory(prepare, PrepareCardioConfig::assetsDir)
    }
}

android {
    namespace = "com.example.cardio"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.cardio"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }


    flavorDimensions += "environment"

    productFlavors {
        create("production") {
            dimension = "environment"
            manifestPlaceholders["cardioLabel"] = "cardio"
            manifestPlaceholders["cardioScheme"] = "cardiocare"
        }

    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}


kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_11)
    }
}
