plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

dependencies {
    api(libs.kotlinx.coroutines.core)
    api(libs.kotlinx.serialization.json)
    implementation(libs.commons.compress)
    // Commons Compress needs it for 7z and XZ.
    implementation(libs.xz)
    testImplementation(libs.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    // On the phone the app uses the database of Android.
    testImplementation(libs.sqlite.jdbc)
}

tasks.test {
    // The test classes do not share anything.
    maxParallelForks = (Runtime.getRuntime().availableProcessors() / 2).coerceIn(1, 4)
}

// Programs and tables that the desktop program uses, too. They are in the repository only once.
tasks.processResources {
    from(rootDir.resolve("../PSMultiTools.Core/Data/Install")) { into("com/psmultitools/core/install") }
    from(rootDir.resolve("../PSMultiTools.Core/Data/Ps2")) { into("com/psmultitools/core/discs") }
}
