plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.jetbrains.kotlin.plugin.serialization")
}

android {
    namespace = "com.addvalue.crewclock"
    compileSdk = 35
    defaultConfig {
        applicationId = "com.addvalue.crewclock"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "1.0.11"
    }
    buildFeatures { compose = true }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    kotlinOptions { jvmTarget = "17" }
    // Airport tables and Korean strings are read straight from the iOS app, so both platforms share one source.
    sourceSets["main"].assets.srcDirs("../../ios-native/CrewClockNative/Resources")
}

dependencies {
    val bom = platform("androidx.compose:compose-bom:2024.12.01")
    implementation(bom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.15.0")
    implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3")
    // On-device text recognition for roster images and PDFs (the model is bundled; images never leave the device).
    implementation("com.google.mlkit:text-recognition:16.0.1")
    // Injects the sign-in token hook before the portal's own scripts run.
    implementation("androidx.webkit:webkit:1.12.1")
}
