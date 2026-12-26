plugins { id("com.android.application") version "9.5.3" }

android {
    namespace = "com.fabiosasso.lettrix"
    compileSdk = 36
    ndkVersion = "27.2.12479018"
    defaultConfig {
        applicationId = namespace
        minSdk = 30
        targetSdk = 36
        versionCode = 2
        versionName = "0.2"
        ndk { abiFilters += listOf("arm64-v8a", "x86_64") }
    }
    externalNativeBuild { ndkBuild { path = file("src/main/cpp/Android.mk") } }
    androidResources { noCompress += "wav" }
}

dependencies { testImplementation("junit:junit:4.13.2") }

val bundleGame = tasks.register<Sync>("bundleGame") {
    from("../../ios/Resources")
    from("../../assets") {
        include("guide.json", "cues/*.wav", "wordnet-LICENSE.txt", "glossary.gz", "plastic.png", "relief-grid.png")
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
