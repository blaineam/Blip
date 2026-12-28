plugins {
    id("com.android.application")
    jacoco
    id("org.jetbrains.kotlin.plugin.compose")
}

// No Google Play Billing anywhere. The Play bundle (`-PblipStore=play`) is the free features only:
// no purchase, no licence key, no payment link, and no mention that a paid version exists. Paid
// features live in the direct build (F-Droid-style repo / GitHub), which unlocks with a licence key.
val playStore = providers.gradleProperty("blipStore").orNull == "play"
// Leaves the paid features' wording out of the native core's string table.
val coreFeatures = if (playStore) listOf("--features", "free-only") else emptyList()

// The native core (../../desktop/crates/android): BenchKit, speed/disk tests, ping/traceroute,
// GeoIP and the export, shared with Windows and Linux. Built with cargo-ndk before every build.
// `-PblipAbis=arm64-v8a` builds one ABI for a quick device run; `-PskipRust` reuses the
// libraries from the last build.
val abis = providers.gradleProperty("blipAbis").orNull?.split(',')
    ?: listOf("arm64-v8a", "armeabi-v7a", "x86_64")
val rustLibs = layout.buildDirectory.dir("rustJniLibs").get().asFile
val cargoNdk = tasks.register<Exec>("cargoNdk") {
    group = "build"
    description = "Builds libblip_android.so for ${abis.joinToString()}."
    val desktop = rootProject.layout.projectDirectory.dir("../desktop").asFile
    workingDir = desktop
    commandLine(
        listOf("cargo", "ndk") + abis.flatMap { listOf("-t", it) } +
            listOf("-P", "29", "-o", rustLibs.absolutePath, "build", "--release", "--locked", "-p", "blip-android") + coreFeatures,
    )
    inputs.dir(File(desktop, "crates"))
    inputs.file(File(desktop, "Cargo.lock"))
    outputs.dir(rustLibs)
}
if (!providers.gradleProperty("skipRust").isPresent) {
    tasks.named("preBuild") { dependsOn(cargoNdk) }
}

// The unit tests run the app on the JVM (Robolectric) against the real native core, built for
// the machine running them. `-PskipHostRust` reuses the last build.
val desktopDir = rootProject.layout.projectDirectory.dir("../desktop").asFile
val hostTarget = System.getenv("CARGO_TARGET_DIR")?.takeIf { it.isNotBlank() }?.let(::File)
    ?: File(desktopDir, "target")
val cargoHost = tasks.register<Exec>("cargoHost") {
    group = "build"
    description = "Builds the native core for the unit tests' JVM."
    workingDir = desktopDir
    commandLine(listOf("cargo", "build", "--locked", "-p", "blip-android") + coreFeatures)
}
// Robolectric's Android runtime, fetched by Gradle (cached, retried) and handed over as a file:
// left alone, Robolectric downloads it while the tests run, which failed on CI.
// As Robolectric 4.14.1 names them: the SDK in src/test/resources/robolectric.properties (34),
// and 35, which it uses to load the app's package. Resolved separately: they are two versions of
// one module, and a shared configuration would keep only the newer.
val robolectricRuntimes = listOf("14-robolectric-10818077-i7", "15-robolectric-12650502-i7").map {
    configurations.detachedConfiguration(dependencies.create("org.robolectric:android-all-instrumented:$it"))
        .apply { isTransitive = false }
}
val robolectricDir = layout.buildDirectory.dir("robolectric")
val fetchRobolectric = tasks.register<Sync>("fetchRobolectric") {
    from(robolectricRuntimes)
    into(robolectricDir)
}
tasks.withType<Test>().configureEach {
    dependsOn(fetchRobolectric)
    systemProperty("robolectric.offline", "true")
    systemProperty("robolectric.dependency.dir", robolectricDir.get().asFile.absolutePath)
    if (!providers.gradleProperty("skipHostRust").isPresent) dependsOn(cargoHost)
    systemProperty("java.library.path", File(hostTarget, "debug").absolutePath)
    // Robolectric loads classes itself; without this JaCoCo records nothing it runs.
    configure<JacocoTaskExtension> {
        isIncludeNoLocationClasses = true
        excludes = listOf("jdk.internal.*")
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
        allWarningsAsErrors.set(true)
    }
}

android {
    namespace = "com.blainemiller.blip"
    // Compose 1.13 needs the 37.1 minor API level.
    compileSdk {
        version = release(37) { minorApiLevel = 1 }
    }

    sourceSets.getByName("main").jniLibs.directories.add(rustLibs.absolutePath)
    // The licensing client (licence verification, purchase, refresh), the Pro sheet and every locked
    // or donation surface exist only in the direct build. The Play build compiles src/play instead:
    // stand-ins that draw nothing, with no unlock path and no Google Play Billing.
    sourceSets.getByName("main").kotlin.directories.add(if (playStore) "src/play/java" else "src/direct/java")
    sourceSets.getByName("test").kotlin.directories.add(if (playStore) "src/testPlay/java" else "src/testDirect/java")
    // A build type's files replace src/main's of the same name: the Play edition's string catalog
    // has no paid wording (tools/gen_strings.py writes both), and it has no launcher shortcuts.
    if (playStore) {
        for (type in listOf("debug", "release")) {
            sourceSets.getByName(type).assets.directories.add("src/play/assets")
            sourceSets.getByName(type).res.directories.add("src/play/res")
        }
    }

    defaultConfig {
        applicationId = "com.blainemiller.blip"
        minSdk = 29
        targetSdk = 36
        // CI passes -PblipVersionCode / -PblipVersionName from the android-v* tag.
        versionCode = providers.gradleProperty("blipVersionCode").orNull?.toInt() ?: 1
        versionName = providers.gradleProperty("blipVersionName").orNull ?: "2.1.0"
        ndk { abiFilters += abis }
        // The Play bundle is free-only and says nothing of a paid version; the direct build unlocks
        // Blip Pro with a licence key.
        buildConfigField("boolean", "FREE_ONLY", playStore.toString())
        // OpenSpeedTest's public page carries ads and Google's tags. The Play build never loads it
        // out of sight inside the app: it opens in the user's browser instead.
        buildConfigField("boolean", "PUBLIC_SPEED_IN_APP", (!playStore).toString())
    }

    // Release signing comes from the environment (CI secrets) — never from the repository. Without
    // it, `-PdebugSignedRelease` signs with the debug key for local installs.
    val ks = System.getenv("BLIP_ANDROID_KEYSTORE")
    if (!ks.isNullOrEmpty() && File(ks).exists()) {
        signingConfigs.create("release") {
            storeFile = File(ks)
            storePassword = System.getenv("BLIP_ANDROID_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("BLIP_ANDROID_KEY_ALIAS")
            keyPassword = System.getenv("BLIP_ANDROID_KEY_PASSWORD")
        }
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("release")
    } else if (providers.gradleProperty("debugSignedRelease").isPresent) {
        buildTypes.getByName("release").signingConfig = signingConfigs.getByName("debug")
    }

    buildTypes {
        // JaCoCo line coverage for the JVM unit tests: :app:createDebugUnitTestCoverageReport,
        // checked by tools/coverage.py.
        debug {
            enableUnitTestCoverage = true
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
        jniLibs.useLegacyPackaging = false
    }
    testOptions {
        unitTests.isReturnDefaultValues = true
        unitTests.isIncludeAndroidResources = true
    }
    lint {
        warningsAsErrors = true
        // Library versions are pinned on purpose, to match the other Android apps.
        disable += setOf("GradleDependency", "NewerVersionAvailable", "AndroidGradlePluginVersion")
        // Checks added by AGP 9's lint that don't fit this app: it formats numbers for display with
        // the device locale on purpose (a locale change recreates the activity), the plain
        // SharedPreferences/Uri calls are kept as they are, and the target API moves only after the
        // new behaviour changes are tested.
        disable += setOf("NonObservableLocale", "UseKtx", "OldTargetApi")
        // Lint can't read the computed ABI list; CI checks that the APK has x86_64 (and the rest).
        disable += "ChromeOsAbiSupport"
        abortOnError = true
        checkReleaseBuilds = false
    }
}

dependencies {
    val composeBom = platform("androidx.compose:compose-bom:2026.12.00")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.8.7")
    implementation("androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7")
    implementation("androidx.navigation:navigation-compose:2.10.2")
    implementation("androidx.glance:glance-appwidget:1.1.1")
    implementation("androidx.glance:glance-material3:1.1.1")
    implementation("androidx.core:core-ktx:1.20.0")
    debugImplementation("androidx.compose.ui:ui-tooling")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20261213")
    testImplementation("org.robolectric:robolectric:4.18.1")
    testImplementation("androidx.test:core:1.6.1")
    testImplementation(composeBom)
    testImplementation("androidx.compose.ui:ui-test-junit4")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}
