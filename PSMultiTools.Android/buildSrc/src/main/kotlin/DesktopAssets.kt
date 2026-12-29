import org.gradle.api.DefaultTask
import org.gradle.api.file.ConfigurableFileCollection
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.file.RegularFileProperty
import org.gradle.api.provider.MapProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.InputFile
import org.gradle.api.tasks.InputFiles
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.PathSensitive
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.TaskAction

/** Copies files of the repository into a folder of the assets, so the desktop program and the app use the same ones. */
abstract class CopyData : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val files: ConfigurableFileCollection

    @get:Input
    abstract val folder: Property<String>

    /** Names that differ in the app. */
    @get:Input
    abstract val names: MapProperty<String, String>

    @get:OutputDirectory
    abstract val output: DirectoryProperty

    @TaskAction
    fun copy() {
        val target = output.get().asFile.resolve(folder.get())
        target.deleteRecursively()
        target.mkdirs()
        val newNames = names.get()
        files.files.filter { it.exists() }.forEach { it.copyTo(target.resolve(newNames[it.name] ?: it.name)) }
    }
}

/** Takes the pictures of the consoles from the desktop program. */
abstract class CopyPictures : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val files: ConfigurableFileCollection

    @get:OutputDirectory
    abstract val output: DirectoryProperty

    @TaskAction
    fun copy() {
        val folder = output.get().asFile.resolve("drawable-nodpi")
        folder.deleteRecursively()
        folder.mkdirs()
        files.files.forEach { it.copyTo(folder.resolve("console_${it.name}")) }
    }
}

/** Writes the icons of the desktop program (PSMultiTools/Theme/Icons.axaml) as Kotlin code. The compiler leaves out the ones that the app does not use. */
abstract class GenerateIcons : DefaultTask() {
    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val source: RegularFileProperty

    @get:OutputDirectory
    abstract val output: DirectoryProperty

    @TaskAction
    fun write() {
        val icons = Regex("<StreamGeometry x:Key=\"Icon\\.(\\w+)\">([^<]+)</StreamGeometry>").findAll(source.get().asFile.readText()).map { it.groupValues[1] to it.groupValues[2].trim() }.toList()
        check(icons.size > 100) { "The icons were not found." }
        val folder = output.get().asFile
        folder.deleteRecursively()
        val code = StringBuilder(
            """
            |package com.psmultitools.app.theme
            |
            |import androidx.compose.ui.graphics.vector.ImageVector
            |
            |// Lucide (https://lucide.dev), ISC License. The build creates this file from PSMultiTools/Theme/Icons.axaml.
            |
            """.trimMargin(),
        )
        icons.forEach { (name, path) -> code.append("\nval AppIcons.$name: ImageVector get() = draw(\"$name\", \"$path\")\n") }
        folder.resolve("com/psmultitools/app/theme").apply { mkdirs() }.resolve("Icons.kt").writeText(code.toString())
    }
}

/** Writes the themes of the desktop program (PSMultiTools/Theme/Palettes.axaml) as Kotlin code, so a color is changed in one place for both programs. */
abstract class GeneratePalettes : DefaultTask() {
    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val source: RegularFileProperty

    @get:OutputDirectory
    abstract val output: DirectoryProperty

    @TaskAction
    fun write() {
        val themes = source.get().asFile.readText().split("<ResourceDictionary x:Key=\"").drop(1)
        check(themes.size == 4) { "Four themes were expected, not ${themes.size}." }
        val folder = output.get().asFile
        folder.deleteRecursively()
        val code = StringBuilder("package com.psmultitools.app.theme\n\nimport androidx.compose.ui.graphics.Color\n\n// The build creates this file from PSMultiTools/Theme/Palettes.axaml.\nobject Palettes {\n")
        themes.forEach { theme ->
            val name = theme.substringBefore('"').substringAfterLast('.').trimEnd('}')
            code.append("    val $name = Palette(\n        isDark = ${name != "Light"},\n")
            Regex("<SolidColorBrush x:Key=\"([\\w.]+)\" Color=\"#(\\w+)\"/>").findAll(theme).forEach { match ->
                val key = nameOf(match.groupValues[1])
                code.append("        $key = ${color(match.groupValues[2])},\n")
                // The page has one color in most themes and a gradient in one.
                if (key == "bgApp") code.append("        bgAppEnd = ${color(match.groupValues[2])},\n")
            }
            Regex("<LinearGradientBrush x:Key=\"([\\w.]+)\".*?Color=\"#(\\w+)\" Offset=\"0\".*?Color=\"#(\\w+)\" Offset=\"1\"").findAll(theme).forEach { match ->
                val key = nameOf(match.groupValues[1])
                code.append("        $key = ${color(match.groupValues[2])},\n        ${key}End = ${color(match.groupValues[3])},\n")
            }
            code.append("    )\n\n")
        }
        folder.resolve("com/psmultitools/app/theme").apply { mkdirs() }.resolve("Palettes.kt").writeText(code.toString().trimEnd() + "\n}\n")
    }

    private fun nameOf(key: String): String = key.split('.').joinToString("").replaceFirstChar { it.lowercase() }

    private fun color(hex: String): String = "Color(0x${if (hex.length == 6) "FF$hex" else hex})"
}
