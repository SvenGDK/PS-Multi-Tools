package com.psmultitools.core.json

import com.psmultitools.core.text.mark

/** The keys of manifest.json, which belongs to the apps of the system that are written with React Native. */
internal object JsonManifestKeys {
    fun create() = JsonFileType(
        "manifest.json",
        "",
        listOf(
            JsonKeyGroup(mark("General"), listOf(
                JsonKey("applicationName", mark("Name"), JsonKeyType.Text),
                JsonKey("titleId", mark("Title ID"), JsonKeyType.Text, firstValue = { "\"NPXS00000\"" }, check = JsonRules::titleId),
                JsonKey("applicationVersion", mark("Version"), JsonKeyType.Text, mark("For example 4.0.0+12005."), firstValue = { "\"0.0.0+000\"" }),
                JsonKey("reactNativePlaystationVersion", mark("React Native version"), JsonKeyType.Text, mark("For example 0.59.6-683.1."), firstValue = { "\"0.00.0-000.0\"" }),
                JsonKey("bootAnimation", mark("Startup animation"), JsonKeyType.Text, firstValue = { "\"default\"" }),
            )),
            JsonKeyGroup(mark("Source code"), listOf(
                JsonKey("repositoryUrl", mark("Repository"), JsonKeyType.Text),
                JsonKey("commitHash", mark("Commit"), JsonKeyType.Text),
                JsonKey("applicationData.branchType", mark("Branch"), JsonKeyType.Text, firstValue = { "\"release\"" }),
            )),
            JsonKeyGroup(mark("Options"), listOf(
                JsonKey("twinTurbo", mark("Twin Turbo"), JsonKeyType.Switch, firstValue = { "true" }),
                JsonKey("enableHttpCache", mark("HTTP cache"), JsonKeyType.Switch),
                JsonKey("enableAccessibility", mark("Accessibility"), JsonKeyType.List),
            )),
        ),
        listOf(JsonTemplate(mark("System app"), mark("Default values for a new manifest.json.")) { TEXT }),
    ) { emptyList() }

    private val TEXT = """
        {
            "applicationName": "",
            "applicationVersion": "0.0.0+000",
            "commitHash": "",
            "bootAnimation": "default",
            "titleId": "NPXS00000",
            "repositoryUrl": "",
            "reactNativePlaystationVersion": "0.00.0-000.0",
            "applicationData": {
                "branchType": "release"
            },
            "twinTurbo": true,
            "enableHttpCache": false
        }
    """.trimIndent() + "\n"
}
