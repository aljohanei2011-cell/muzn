import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "app.muzn"
    compileSdk = 35

    defaultConfig {
        applicationId = "app.muzn"
        minSdk = 26
        targetSdk = 35
        versionCode = 15
        versionName = "2.5.1"
        // Arabic only: drop other languages from libraries to keep the app small.
        resourceConfigurations += listOf("ar")
    }

    // Same personal key as Shaqran (from CI secrets), so updates install over each other.
    val signing = Properties().apply {
        val file = rootProject.file("signing.properties")
        if (file.exists()) file.inputStream().use { load(it) }
    }
    fun signingValue(key: String, env: String): String? = System.getenv(env) ?: signing.getProperty(key)
    val keyStorePath = signingValue("storeFile", "SHAQRAN_KEYSTORE")
    val storePass = signingValue("storePassword", "SHAQRAN_STORE_PASSWORD")
    val keyPass = signingValue("keyPassword", "SHAQRAN_KEY_PASSWORD")
    val signedBuild = !keyStorePath.isNullOrBlank() && !storePass.isNullOrBlank() && !keyPass.isNullOrBlank()
    if (signedBuild) signingConfigs.create("personal") {
        storeFile = rootProject.file(keyStorePath!!)
        storePassword = storePass
        keyAlias = signingValue("keyAlias", "SHAQRAN_KEY_ALIAS") ?: "shaqran"
        keyPassword = keyPass
        enableV1Signing = true
        enableV2Signing = true
        enableV3Signing = true
    }
    buildTypes {
        release {
            // Small and fast: shrink code and resources.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            if (signedBuild) signingConfig = signingConfigs.getByName("personal")
        }
        debug { if (signedBuild) signingConfig = signingConfigs.getByName("personal") }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    buildFeatures { compose = true }
    packaging { resources { excludes += listOf("/META-INF/{AL2.0,LGPL2.1}", "/META-INF/*.version", "DebugProbesKt.bin", "kotlin-tooling-metadata.json") } }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
    val bom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(bom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("androidx.work:work-runtime-ktx:2.10.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0")
    implementation("org.osmdroid:osmdroid-android:6.1.20")
}
