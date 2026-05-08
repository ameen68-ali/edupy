plugins {
    id("com.android.application")
    id("kotlin-android")
    id("com.chaquo.python")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val buildPythonPath = System.getenv("CHAQUOPY_BUILD_PYTHON")
val localAppData = System.getenv("LOCALAPPDATA") ?: "C:/Users/Eng. Al-Melhany/AppData/Local"
val defaultSystemPython = file("$localAppData/Programs/Python/Python310/python.exe")
val buildPythonExe = when {
    !buildPythonPath.isNullOrBlank() -> file(buildPythonPath)
    defaultSystemPython.exists() -> defaultSystemPython
    else -> error(
        "Chaquopy buildPython must be Python 3.10+ (3.10/3.11 recommended). " +
            "Install Python 3.10 and set CHAQUOPY_BUILD_PYTHON to its python.exe."
    )
}
val buildPythonHome = buildPythonExe.parentFile

android {
    namespace = "com.example.edupy"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = "27.0.12077973"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.edupy"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        // Chaquopy requires ndk.abiFilters. Use arm64-only for production device APKs.
        // Note: Gradle `splits.abi` + abiFilters cannot both be used (AGP conflicts).
        ndk {
            abiFilters.clear()
            abiFilters += listOf("arm64-v8a")
        }
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
        }
    }

    // Play / bundletool: ABI split modules inside the AAB (device API / ABI matching at install).
    bundle {
        abi {
            enableSplit = true
        }
        language {
            enableSplit = false
        }
        density {
            enableSplit = false
        }
    }

}

chaquopy {
    defaultConfig {
        version = "3.10"
        buildPython = listOf(buildPythonExe.absolutePath)
        pip {
            options(
                "--only-binary",
                ":all:",
                "--index-url",
                "https://pypi.tuna.tsinghua.edu.cn/simple",
                "--extra-index-url",
                "https://mirrors.tuna.tsinghua.edu.cn/pypi/web",
                "--extra-index-url",
                "https://chaquo.com/pypi-13.1",
                "--trusted-host",
                "pypi.tuna.tsinghua.edu.cn",
                "--trusted-host",
                "mirrors.tuna.tsinghua.edu.cn",
                "--trusted-host",
                "chaquo.com",
            )
            install("numpy==1.23.3")
            install("pandas==2.1.3")
            install("matplotlib==3.6.0")
            install("seaborn==0.13.2")
            install("scipy==1.8.1")
            install("scikit-learn==1.3.2")
            install("opencv-python-headless==4.5.1.48")
        }
    }
    sourceSets {
        getByName("main").srcDir("src/main/python")
    }
}

flutter {
    source = "../.."
}

tasks.matching { it.name.startsWith("extract") && it.name.endsWith("PythonBuildPackages") }.configureEach {
    doLast {
        val variant = name.removePrefix("extract").removeSuffix("PythonBuildPackages").lowercase()
        val scriptsDir = layout.buildDirectory.dir("python/env/$variant/Scripts").get().asFile
        ensureBuildPythonShim(scriptsDir)
    }
}

tasks.matching { it.name.startsWith("generate") && it.name.endsWith("PythonRequirements") }.configureEach {
    doFirst {
        val variant = name.removePrefix("generate").removeSuffix("PythonRequirements").lowercase()
        val scriptsDir = layout.buildDirectory.dir("python/env/$variant/Scripts").get().asFile
        ensureBuildPythonShim(scriptsDir)
    }
}

fun ensureBuildPythonShim(scriptsDir: File) {
    val gpython = File(scriptsDir, "gpython.exe")
    val python = File(scriptsDir, "python.exe")
    if (gpython.exists() && !python.exists()) {
        gpython.copyTo(python, overwrite = true)
    }
    val dlls = buildPythonHome.listFiles { file ->
        file.isFile && file.name.startsWith("python") && file.name.endsWith(".dll")
    } ?: emptyArray()
    for (src in dlls) {
        val dst = File(scriptsDir, src.name)
        if (!dst.exists()) {
            src.copyTo(dst, overwrite = false)
        }
    }
}
