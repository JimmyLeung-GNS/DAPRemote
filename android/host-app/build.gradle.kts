plugins { id("com.android.application"); kotlin("android") }
// Public Ed25519 verification key only. No issuer means no account enrollment.
val accountIssuer = providers.gradleProperty("dapAccountIssuer").orNull.orEmpty()
require(accountIssuer.isEmpty() || Regex("[A-Za-z0-9+/]{43}=").matches(accountIssuer))
android {
    buildFeatures { buildConfig = true }
    defaultConfig { buildConfigField("String", "ACCOUNT_ISSUER", "\"$accountIssuer\"") }
    namespace = "org.dx340.remote.host"; compileSdk = 36
    defaultConfig { applicationId = "org.dx340.remote.host"; minSdk = 31; targetSdk = 36; versionCode = 1; versionName = "0.1.0"; testInstrumentationRunner = "org.dx340.remote.host.SourceProbeInstrumentation" }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_21; targetCompatibility = JavaVersion.VERSION_21 }
    sourceSets["test"].resources.srcDir("../../protocol/fixtures/certificates")
    sourceSets["debug"].assets.srcDir("../../protocol/fixtures/certificates")
}
dependencies { implementation(project(":core-protocol")); implementation(project(":core-ble")); implementation(project(":source-adapters")); implementation(project(":library-cache")) }
dependencies { androidTestImplementation("androidx.media3:media3-session:1.8.0") }
dependencies { implementation("androidx.core:core:1.13.1") }
// Read the Android KeyDescription ASN.1 extension. Trust paths and signatures use JCA.
dependencies { implementation("org.bouncycastle:bcprov-jdk18on:1.87") }
dependencies { testImplementation("org.bouncycastle:bcpkix-jdk18on:1.87") }
// Exercise the real phone protocol against the player in local tests only.
dependencies { testImplementation(project(":controller-core")) }
dependencies { testImplementation("junit:junit:4.13.2"); testImplementation("org.json:json:20180813") }

apply(from = rootProject.file("development-signing.gradle"))
