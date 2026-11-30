allprojects {
    repositories {
        google()
        mavenCentral()
        exclusiveContent {
            forRepository {
                maven {
                    name = "PinnedJitPackLibraries"
                    url = uri("https://jitpack.io")
                }
            }
            filter {
                includeModule("cz.adaptech.tesseract4android", "tesseract4android")
                includeModule("com.github.MuntashirAkon", "libadb-android")
                includeModule("com.github.MuntashirAkon.spake2-java", "spake2-android")
            }
        }
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
