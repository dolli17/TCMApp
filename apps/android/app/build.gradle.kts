import com.android.build.api.variant.HostTestBuilder
import com.sun.management.OperatingSystemMXBean
import java.lang.management.ManagementFactory
import java.util.Properties

// Die Compose-App. Varianten, Werte und Signieren: apps/android/README.md.
plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
    alias(libs.plugins.kotlin.serialization)
    alias(libs.plugins.roborazzi)
}

// ---- Werte je Umgebung -------------------------------------------------------

/** Dev-Projekt (Branch main), wie apps/ios/Konfiguration/Dev.xcconfig - oeffentlicher Publishable Key. */
object DevBackend {
    const val SUPABASE_URL = "https://xvjqqjiweogtfpfgeoqz.supabase.co"
    const val SUPABASE_KEY = "sb_publishable_Vrd1oT_d9KTwr9jfiT64Eg_LDW6IX1V"
    const val SITE_URL = "https://dev.tennisclub-muckensturm.de"
}

/** Lokal: Werte aus lokal.properties (gitignored, Vorlage lokal.properties.example). */
val lokal = Properties().apply {
    val datei = rootProject.file("lokal.properties")
    if (datei.exists()) datei.inputStream().use(::load)
}

/**
 * Prod-Paket gegen das Dev-Backend, wie apps/ios/Konfiguration/TestFlight.xcconfig:
 * `-Ptcm.prodBackend=dev`. Ohne die Property bleibt Prod leer (Hinweis "Konfiguration fehlt").
 */
val prodGegenDev = providers.gradleProperty("tcm.prodBackend").orNull == "dev"

fun String.alsBuildConfig() = "\"" + replace("\\", "\\\\").replace("\"", "\\\"") + "\""

/** Release-Signing nur ueber Properties oder Umgebung, nie aus dem Repo. */
fun wert(property: String, umgebung: String): String? =
    providers.gradleProperty(property).orNull ?: providers.environmentVariable(umgebung).orNull

val releaseKeystore = wert("tcm.keystore", "TCM_KEYSTORE")

/**
 * Firebase fuer Push (README, "Push"): Gradle-Property `tcm.firebase.<name>`,
 * Umgebung `FIREBASE_<NAME>` oder `firebase.<name>` in lokal.properties.
 * Leer heisst: kein Push, die App laeuft sonst normal. Die App-ID gilt je
 * Paket, deshalb je Variante (`appId.lokal`, `appId.dev`, `appId.prod`).
 */
fun firebase(name: String, umgebung: String): String =
    wert("tcm.firebase.$name", umgebung) ?: lokal.getProperty("firebase.$name") ?: ""

android {
    namespace = "de.tcmuckensturm.app"
    compileSdk = 37
    // Installiert (README); android.builder.sdkDownload=false laedt nichts nach.
    buildToolsVersion = "37.0.0"

    defaultConfig {
        applicationId = "de.tcmuckensturm.app"
        minSdk = 26
        // Google Play verlangt fuer neue Apps und Updates mindestens 36.
        targetSdk = 36
        versionCode = providers.gradleProperty("tcm.versionCode").orNull?.toInt() ?: 1
        versionName = "0.1.0"

        buildConfigField("String", "FIREBASE_PROJECT_ID", firebase("projectId", "FIREBASE_PROJECT_ID").alsBuildConfig())
        buildConfigField("String", "FIREBASE_API_KEY", firebase("apiKey", "FIREBASE_API_KEY").alsBuildConfig())
        buildConfigField("String", "FIREBASE_SENDER_ID", firebase("senderId", "FIREBASE_SENDER_ID").alsBuildConfig())
    }

    flavorDimensions += "umgebung"
    productFlavors {
        create("lokal") {
            dimension = "umgebung"
            buildConfigField("String", "FIREBASE_APP_ID", firebase("appId.lokal", "FIREBASE_APP_ID_LOKAL").alsBuildConfig())
            applicationIdSuffix = ".lokal"
            resValue("string", "app_name", "TCM Lokal")
            buildConfigField("String", "SUPABASE_URL", lokal.getProperty("supabase.url", "").alsBuildConfig())
            buildConfigField("String", "SUPABASE_KEY", lokal.getProperty("supabase.key", "").alsBuildConfig())
            // Optional: das lokale Web (pnpm dev, aus dem Emulator http://10.0.2.2:3000). Ohne fehlen
            // die Links ins Web, etwa die Rechtstexte im Onboarding (TCM-112).
            buildConfigField("String", "SITE_URL", lokal.getProperty("site.url", "").alsBuildConfig())
            // Nicht tcm: das ist die Prod-App, die im selben Emulator liegen kann.
            buildConfigField("String", "URL_SCHEMA", "tcmlokal".alsBuildConfig())
            manifestPlaceholders["urlSchema"] = "tcmlokal"
        }
        create("dev") {
            dimension = "umgebung"
            buildConfigField("String", "FIREBASE_APP_ID", firebase("appId.dev", "FIREBASE_APP_ID_DEV").alsBuildConfig())
            applicationIdSuffix = ".dev"
            resValue("string", "app_name", "TCM Dev")
            buildConfigField("String", "SUPABASE_URL", DevBackend.SUPABASE_URL.alsBuildConfig())
            buildConfigField("String", "SUPABASE_KEY", DevBackend.SUPABASE_KEY.alsBuildConfig())
            buildConfigField("String", "SITE_URL", DevBackend.SITE_URL.alsBuildConfig())
            buildConfigField("String", "URL_SCHEMA", "tcmdev".alsBuildConfig())
            manifestPlaceholders["urlSchema"] = "tcmdev"
        }
        create("prod") {
            dimension = "umgebung"
            buildConfigField("String", "FIREBASE_APP_ID", firebase("appId.prod", "FIREBASE_APP_ID_PROD").alsBuildConfig())
            resValue("string", "app_name", "TC Muckensturm")
            // TODO: Werte des Prod-Projekts eintragen, sobald es die native App gibt (wie Prod.xcconfig).
            buildConfigField("String", "SUPABASE_URL", (if (prodGegenDev) DevBackend.SUPABASE_URL else "").alsBuildConfig())
            buildConfigField("String", "SUPABASE_KEY", (if (prodGegenDev) DevBackend.SUPABASE_KEY else "").alsBuildConfig())
            buildConfigField(
                "String",
                "SITE_URL",
                (if (prodGegenDev) DevBackend.SITE_URL else "https://app.tennisclub-muckensturm.de").alsBuildConfig(),
            )
            buildConfigField("String", "URL_SCHEMA", "tcm".alsBuildConfig())
            manifestPlaceholders["urlSchema"] = "tcm"
        }
    }

    signingConfigs {
        if (releaseKeystore != null) {
            create("release") {
                storeFile = file(releaseKeystore)
                storePassword = wert("tcm.keystorePasswort", "TCM_KEYSTORE_PASSWORT")
                keyAlias = wert("tcm.keyAlias", "TCM_KEY_ALIAS")
                keyPassword = wert("tcm.keyPasswort", "TCM_KEY_PASSWORT")
            }
        }
    }

    buildTypes {
        // debug signiert mit dem Debug-Keystore des Rechners (~/.android/debug.keystore).
        release {
            // R8: verkleinert Code und Ressourcen; Regeln in proguard-rules.pro.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("release")
        }
    }

    bundle {
        // Die App ist deutsch; der Datumswaehler stellt auf Deutsch um, auch auf einem englischen
        // Telefon (OnboardingSchritte.kt). Dafuer muessen die deutschen Texte immer mitkommen.
        language { enableSplit = false }
    }

    buildFeatures {
        compose = true
        buildConfig = true
        resValues = true
    }

    sourceSets {
        getByName("main") {
            // Erzeugt aus packages/ui/src/tokens.ts (pnpm --filter @tcm/ui build:native) - eingebunden, nicht kopiert
            kotlin.directories.add("../../../packages/ui/generated")
            res.directories.add("../../../packages/ui/generated/res")
            res.directories.add("../../../packages/ui/assets/panoramen")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_21
        targetCompatibility = JavaVersion.VERSION_21
    }

    testOptions {
        unitTests {
            isIncludeAndroidResources = true
            // Der Vertrag der RPCs (docs/native/app-api.json); KopfTest prueft dagegen, welche RPC den Kopf nimmt.
            all {
                val vertrag = layout.projectDirectory.file("../../../docs/native/app-api.json")
                it.inputs.file(vertrag).withPropertyName("appApi")
                it.systemProperty("tcm.appApi", vertrag.asFile.absolutePath)
            }
        }
    }

    lint {
        abortOnError = true
        // Versionen pinnt libs.versions.toml bewusst (mindestens zwei Wochen alt), nicht Lint.
        disable += setOf("GradleDependency", "AndroidGradlePluginVersion", "NewerVersionAvailable")
        // targetSdk 36 ist der Mindestwert von Google Play; 37 erst nach einem Test auf Android 17.
        disable += "OldTargetApi"
    }
}

androidComponents {
    beforeVariants { variante ->
        val lokal = variante.productFlavors.any { it.second == "lokal" }
        // Lokal gibt es nur als Debug-Build (wie die Konfiguration Lokal in apps/ios).
        if (lokal && variante.buildType == "release") variante.enable = false
        // Die JVM-Tests (JUnit, Robolectric, Roborazzi) laufen einmal, mit lokalDebug -
        // sie haengen an keiner Umgebung, und die Screenshots entstehen so nur einmal.
        variante.hostTests[HostTestBuilder.UNIT_TEST_TYPE]?.enable = lokal && variante.buildType == "debug"
    }
}

// Robolectric lädt seine Android-Laufzeit (rund 200 MB) sonst erst im Test selbst von
// Maven Central, ohne Wiederholung und an Gradles Cache vorbei; eine Sperre (HTTP 429)
// lässt dann Dutzende Tests scheitern. So löst Gradle das Jar wie jede Abhängigkeit auf
// (Cache, Wiederholung), legt es unter build/robolectric ab, und Robolectric bleibt
// offline (https://robolectric.org/configuring/, robolectric.offline und
// robolectric.dependency.dir). Erwartet wird dort <artifactId>-<version>.jar.
val robolectricLaufzeit by configurations.creating {
    isCanBeConsumed = false
    isTransitive = false
}
dependencies {
    robolectricLaufzeit(libs.robolectric.android.all)
}
val robolectricVerzeichnis = layout.buildDirectory.dir("robolectric")
val robolectricLaden by tasks.registering(Sync::class) {
    description = "Legt die Android-Laufzeit für Robolectric nach build/robolectric."
    from(robolectricLaufzeit)
    into(robolectricVerzeichnis)
}
tasks.withType<Test>().configureEach {
    inputs.files(robolectricLaden).withPropertyName("robolectricLaufzeit").withNormalizer(ClasspathNormalizer::class.java)
    systemProperty("robolectric.offline", "true")
    systemProperty("robolectric.dependency.dir", robolectricVerzeichnis.get().asFile.absolutePath)

    // Ohne den C2-Compiler: Bei so kurzen Läufen kostet er mehr Rechenzeit, als er einspielt. Mit C1 allein
    // hätte die JVM nur 48 MB Code-Cache, und der läuft voll ("Out of space in CodeCache").
    jvmArgs("-XX:TieredStopAtLevel=1", "-XX:ReservedCodeCacheSize=256m")
    // Bis zu vier Test-JVMs nebeneinander, nie mehr als Kerne (darauf achtet Gradle selbst, max-workers).
    // Jede braucht knapp 1 GB. Deshalb höchstens eine je 4 GB Arbeitsspeicher (im Container zählt dessen Grenze)
    // und unter Linux nur so viele, wie gerade frei ist. Gemessen wird das erst beim Start der Tests, sonst würde
    // jeder neue Wert den Configuration Cache ungültig machen.
    maxParallelForks = 4
    doFirst {
        val speicher = (ManagementFactory.getOperatingSystemMXBean() as OperatingSystemMXBean).totalMemorySize
        val meminfo = File("/proc/meminfo")
        val freiKb = if (meminfo.exists()) {
            meminfo.readLines().first { it.startsWith("MemAvailable:") }.filter(Char::isDigit).toLong()
        } else {
            Long.MAX_VALUE
        }
        (this as Test).maxParallelForks = minOf(speicher / 4_000_000_000, freiKb / 1_000_000).coerceIn(1, 4).toInt()
    }
}

roborazzi {
    // captureRoboImage("<name>.png") legt die Bilder hier ab (README, Screenshots).
    outputDir.set(file("../docs"))
}

kotlin {
    jvmToolchain(21)
}

dependencies {
    implementation(project(":kern"))

    implementation(libs.androidx.core.ktx)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.runtime.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.navigation.compose)
    implementation(libs.androidx.datastore.preferences)
    implementation(libs.androidx.glance.appwidget)
    implementation(libs.androidx.work.runtime.ktx)

    implementation(platform(libs.compose.bom))
    implementation(libs.compose.ui)
    implementation(libs.compose.ui.graphics)
    implementation(libs.compose.ui.tooling.preview)
    implementation(libs.compose.material3)
    implementation(libs.compose.material.icons.core)
    debugImplementation(libs.compose.ui.tooling)

    implementation(platform(libs.supabase.bom))
    implementation(libs.supabase.auth)
    implementation(libs.supabase.postgrest)
    implementation(libs.supabase.realtime)
    implementation(libs.supabase.functions)
    implementation(libs.ktor.client.okhttp)
    implementation(libs.kotlinx.serialization.json)
    implementation(libs.kotlinx.coroutines.android)

    implementation(platform(libs.firebase.bom))
    implementation(libs.firebase.messaging)

    testImplementation(libs.junit4)
    testImplementation(libs.robolectric)
    testImplementation(libs.roborazzi)
    testImplementation(libs.roborazzi.compose)
    testImplementation(libs.androidx.test.core)
    testImplementation(libs.androidx.test.ext.junit)
    testImplementation(libs.kotlinx.coroutines.test)
    testImplementation(libs.androidx.glance.appwidget.testing)
    testImplementation(platform(libs.compose.bom))
    testImplementation(libs.compose.ui.test.junit4)
    debugImplementation(libs.compose.ui.test.manifest)
}
