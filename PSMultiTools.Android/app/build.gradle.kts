import java.util.Properties

plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
}

val repository: File = rootDir.parentFile

// Both programs have one version number. It stands in Directory.Build.props.
val versionText = Regex("<Version>([0-9.]+)</Version>").find(repository.resolve("Directory.Build.props").readText())!!.groupValues[1]
val versionNumber = versionText.split('.').map { it.toInt() }.let { (major, minor, patch) -> major * 10_000 + minor * 100 + patch }

// The key for releases is only on the computer of the developer. See Docs/Building.md.
val keyFile = rootDir.resolve("keystore.properties")
val key = Properties().apply { if (keyFile.exists()) keyFile.inputStream().use { load(it) } }

android {
    namespace = "com.psmultitools.app"
    // Compose needs the interfaces of 37.1. The build tools load this platform when it is missing.
    compileSdk {
        version = release(37) { minorApiLevel = 1 }
    }

    defaultConfig {
        applicationId = "com.psmultitools"
        minSdk = 26
        targetSdk = 37
        versionCode = versionNumber
        versionName = versionText
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }

    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                storeFile = rootDir.resolve(key.getProperty("storeFile"))
                storePassword = key.getProperty("storePassword")
                keyAlias = key.getProperty("keyAlias")
                keyPassword = key.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Without the key of the developer, -PtestSigning gives a version for tests on the own phone.
            signingConfig = signingConfigs.findByName("release") ?: if (providers.gradleProperty("testSigning").isPresent) signingConfigs.getByName("debug") else null
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    packaging {
        resources.excludes += setOf("META-INF/{AL2.0,LGPL2.1}", "META-INF/*.version", "DebugProbesKt.bin", "kotlin-tooling-metadata.json")
    }

    bundle {
        // Users change the language in the app, so a bundle has to bring all of them.
        language { enableSplit = false }
    }

    lint {
        warningsAsErrors = true
        // Texts come from the folder Translations and not from the resources, so the checks for resources do not fit.
        disable += setOf("MissingTranslation", "SetTextI18n")
        // New versions of libraries are no fault of the code.
        disable += setOf("GradleDependency", "NewerVersionAvailable", "AndroidGradlePluginVersion")
        // This check of Compose crashes in lint 9.5.3: "AsyncExecutionService.getService must not return null".
        disable += "FrequentlyChangingValue"
        // In all buttons of this app, the icon stands behind the text and before the modifier.
        disable += "ModifierParameter"
    }
}

kotlin {
    compilerOptions {
        allWarningsAsErrors = true
    }
}

val data = repository.resolve("PSMultiTools.Core/Data")

val packTexts = tasks.register<PackTexts>("packTexts") {
    translations.from(fileTree(repository.resolve("Translations")) { include("*.po") })
    sources.from(fileTree("src/main/kotlin"), fileTree(rootDir.resolve("core/src/main/kotlin")))
    lists.from(data.resolve("downloads.json"), data.resolve("guides.json"))
}

val copyData = tasks.register<CopyData>("copyData") {
    folder = "data"
    // The address of the download server is in no source code, see Docs/Building.md. Without the file mirror.txt the app only has the official addresses.
    files.from(listOf("downloads.json", "guides.json", "mirror.txt").map { data.resolve(it) })
}

/** Lists of titles that belong to other developers. Only complete releases have them, see Docs/Building.md. */
val copyLists = tasks.register<CopyData>("copyLists") {
    folder = "lists"
    providers.gradleProperty("lists").orNull?.let { path -> files.from(listOf("ps1ids.txt", "ps2ids.txt", "dkeydb.html").map { File(path, it) }) }
}

val copyLicenses = tasks.register<CopyData>("copyLicenses") {
    folder = "licenses"
    names = mapOf("LICENSE" to "AGPL-3.0.txt")
    files.from(repository.resolve("LICENSE"), listOf("0BSD", "Apache-2.0", "BSD-2-Clause", "GPL-3.0", "ISC", "LGPL-3.0", "MIT").map { repository.resolve("Licenses/$it.txt") })
}

/** The FTP server of the tests in core. The tests of the pages use it on the device. */
val copyTestServer = tasks.register<CopyData>("copyTestServer") {
    folder = ""
    files.from(rootDir.resolve("core/src/test/kotlin/com/psmultitools/core/net/TestFtpServer.kt"))
}

val copyPictures = tasks.register<CopyPictures>("copyPictures") {
    files.from(fileTree(repository.resolve("PSMultiTools/Assets/Consoles")) { include("*.png") })
}

val generateIcons = tasks.register<GenerateIcons>("generateIcons") {
    source = repository.resolve("PSMultiTools/Theme/Icons.axaml")
}

val generatePalettes = tasks.register<GeneratePalettes>("generatePalettes") {
    source = repository.resolve("PSMultiTools/Theme/Palettes.axaml")
}

androidComponents {
    onVariants { variant ->
        variant.sources.assets?.addGeneratedSourceDirectory(packTexts, PackTexts::output)
        variant.sources.assets?.addGeneratedSourceDirectory(copyData, CopyData::output)
        variant.sources.assets?.addGeneratedSourceDirectory(copyLists, CopyData::output)
        variant.sources.assets?.addGeneratedSourceDirectory(copyLicenses, CopyData::output)
        variant.sources.res?.addGeneratedSourceDirectory(copyPictures, CopyPictures::output)
        variant.sources.kotlin?.addGeneratedSourceDirectory(generateIcons, GenerateIcons::output)
        variant.sources.kotlin?.addGeneratedSourceDirectory(generatePalettes, GeneratePalettes::output)
        variant.androidTest?.sources?.kotlin?.addGeneratedSourceDirectory(copyTestServer, CopyData::output)
    }
}

dependencies {
    implementation(project(":core"))
    implementation(platform(libs.androidx.compose.bom))
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.compose.foundation)
    implementation(libs.androidx.compose.material3)
    implementation(libs.androidx.compose.ui)
    implementation(libs.androidx.core)
    implementation(libs.androidx.core.splashscreen)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.navigation3.runtime)
    implementation(libs.androidx.navigation3.ui)
    implementation(libs.kotlinx.coroutines.android)

    androidTestImplementation(platform(libs.androidx.compose.bom))
    androidTestImplementation(libs.androidx.compose.ui.test.junit4)
    androidTestImplementation(libs.androidx.junit)
    androidTestImplementation(libs.androidx.test.runner)
    debugImplementation(libs.androidx.compose.ui.test.manifest)
}
