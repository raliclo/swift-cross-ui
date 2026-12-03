plugins {
    kotlin("jvm") version "2.3.10"
}

repositories {
    mavenCentral()
}

kotlin {
    jvmToolchain(17)
    sourceSets.main {
        kotlin.srcDir("../../Sources/AndroidBackend/Kotlin")
        kotlin.include("StagedFileCopy.kt")
    }
}

dependencies {
    testImplementation("junit:junit:4.13.2")
}

tasks.test {
    useJUnit()
    testLogging {
        events("passed", "skipped", "failed")
    }
}
