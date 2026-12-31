plugins {
    `java-library`
}

version = "1.0.0"

repositories {
    mavenCentral()
    maven("https://jitpack.io")
    ivy("https://github.com/OpenBancho/rosu-pp-java/releases/download") {
        patternLayout { artifact("v[revision]/[module]-[revision].[ext]") }
        metadataSources { artifact() }
        content { includeModule("com.osuserverlist", "rosu-pp-java") }
    }
}

java {
    toolchain { languageVersion.set(JavaLanguageVersion.of(25)) }
}

// The servers bring these along, each in its own version. The website has no pp and loads none of those classes.
val libraries = listOf(
    "org.slf4j:slf4j-api:2.0.17",
    "com.fasterxml.jackson.core:jackson-databind:2.21.2",
    "org.pf4j:pf4j:3.13.0",
    "io.github.7mochi:osu-native-jar:0.0.9",
    "com.osuserverlist:rosu-pp-java:2026.7.3",
    "io.github.7mochi:rosu-pp-jar:0.2.0",
    "com.github.francesco149:koohii:2.1.0",
)

dependencies {
    libraries.forEach {
        compileOnly(it)
        testImplementation(it)
    }
    testImplementation(platform("org.junit:junit-bom:5.14.2"))
    testImplementation("org.junit.jupiter:junit-jupiter")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

tasks.test { useJUnitPlatform() }

// The same sources always give the same file, so that build.sh can tell whether the servers have the current one.
tasks.jar {
    isPreserveFileTimestamps = false
    isReproducibleFileOrder = true
}
