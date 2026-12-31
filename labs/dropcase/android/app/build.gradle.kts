import java.util.zip.ZipFile

plugins { id("com.android.application") version "9.5.3" }

android {
    namespace = "co.steale.dropcase"
    compileSdk = 37
    ndkVersion = "27.2.12479018"
    buildFeatures { resValues = true }
    defaultConfig {
        resValue("string","games_project_id",providers.gradleProperty("dropcaseGamesId").getOrElse("616032010197"))
        resValue("string","games_web_client",providers.gradleProperty("dropcaseWebClient").getOrElse("616032010197-7cvc4u61g1vomjn3b4rvemfghota3tdj.apps.googleusercontent.com"))
        applicationId = namespace
        minSdk = 30
        targetSdk = 37
        versionCode = 7
        versionName = "0.3.1"
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
    }
    externalNativeBuild { ndkBuild { path = file("src/main/cpp/Android.mk") } }
    androidResources { noCompress += "wav" }
}

dependencies { implementation("com.google.android.gms:play-services-games-v2:21.0.0")
    testImplementation("junit:junit:4.13.2") }

val bundleGame = tasks.register<Sync>("bundleGame") {
    from("../../ios/Resources") { exclude("**/*.xcprivacy") }
    from("../../assets") {
        include("menu-*.png", "ranking.json", "guide.json", "cues/*.wav", "wordnet-LICENSE.txt", "glossary.gz", "plastic.png", "relief-grid.png")
    }
    from("../../vendor") { include("three-LICENSE.txt") }
    into(layout.buildDirectory.dir("generated/game"))
}
val host = when {
    System.getProperty("os.name").startsWith("Mac") -> "darwin-x86_64"
    System.getProperty("os.name").startsWith("Windows") -> "windows-x86_64"
    else -> "linux-x86_64"
}
val shaderCompiler = androidComponents.sdkComponents.sdkDirectory.map {
    it.file("ndk/27.2.12479018/shader-tools/$host/" + if (host.startsWith("windows")) "glslc.exe" else "glslc")
}
val shaders = listOf("vert", "frag").map { stage ->
    tasks.register<Exec>("compileLetter" + stage.replaceFirstChar { it.uppercase() }) {
        val src = file("src/main/cpp/letter.$stage")
        val dst = layout.buildDirectory.file("generated/spirv/letter.$stage.spv").get().asFile
        inputs.files(src, shaderCompiler)
        outputs.file(dst)
        commandLine(shaderCompiler.get().asFile, "-O", src, "-o", dst)
    }
}
android.sourceSets["main"].assets.directories.addAll(listOf("build/generated/game", "build/generated/spirv"))
tasks.named("preBuild") { dependsOn(bundleGame, shaders) }

// Keep runtime notices in sync with the actual AARs, including transitive Play services.
val runtimeArtifacts = providers.provider { configurations.getByName("releaseRuntimeClasspath").files }
val ndkNotice = androidComponents.sdkComponents.sdkDirectory.map {
    it.file("ndk/${android.ndkVersion}/NOTICE")
}
val noticeDir = layout.buildDirectory.dir("generated/notices")
val runtimeNotices = tasks.register("runtimeNotices") {
    inputs.files(runtimeArtifacts, ndkNotice)
    outputs.dir(noticeDir)
    doLast {
        val output = noticeDir.get().asFile.apply { mkdirs() }
        val libraries = runtimeArtifacts.get().sortedBy { it.name }
        val notices = linkedMapOf<String,MutableList<String>>()
        libraries.filter { it.extension == "aar" }.forEach { library ->
            ZipFile(library).use { zip ->
                zip.getEntry("third_party_licenses.txt")?.let { entry ->
                    val text = zip.getInputStream(entry).bufferedReader().use { it.readText() }
                    notices.getOrPut(text) { mutableListOf() }.add(library.name)
                }
            }
        }
        check(notices.isNotEmpty()) { "Missing Play services notices" }
        output.resolve("runtime-notices.txt").printWriter().use { writer ->
            writer.println("Android runtime libraries")
            libraries.forEach { writer.println(it.name) }
            notices.forEach { (text, files) ->
                writer.println(files.joinToString("\n"))
                writer.println(text)
            }
            writer.println("Android NDK notices")
            writer.println(ndkNotice.get().asFile.readText())
        }
    }
}
android.sourceSets["main"].assets.directories.add("build/generated/notices")
tasks.named("preBuild") { dependsOn(runtimeNotices) }
