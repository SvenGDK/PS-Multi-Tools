import Foundation

/// The keys of manifest.json, which belongs to the apps of the system that are written with React Native.
enum JsonManifestKeys {
    static func create() -> JsonFileType {
        JsonFileType(
            "manifest.json",
            folder: "",
            groups: [
                JsonKeyGroup(mark("General"), [
                    JsonKey("applicationName", mark("Name"), .text),
                    JsonKey("titleId", mark("Title ID"), .text, firstValue: { "\"NPXS00000\"" }, check: JsonRules.titleId),
                    JsonKey("applicationVersion", mark("Version"), .text, mark("For example 4.0.0+12005."), firstValue: { "\"0.0.0+000\"" }),
                    JsonKey("reactNativePlaystationVersion", mark("React Native version"), .text, mark("For example 0.59.6-683.1."), firstValue: { "\"0.00.0-000.0\"" }),
                    JsonKey("bootAnimation", mark("Startup animation"), .text, firstValue: { "\"default\"" }),
                ]),
                JsonKeyGroup(mark("Source code"), [
                    JsonKey("repositoryUrl", mark("Repository"), .text),
                    JsonKey("commitHash", mark("Commit"), .text),
                    JsonKey("applicationData.branchType", mark("Branch"), .text, firstValue: { "\"release\"" }),
                ]),
                JsonKeyGroup(mark("Options"), [
                    JsonKey("twinTurbo", mark("Twin Turbo"), .switch, firstValue: { "true" }),
                    JsonKey("enableHttpCache", mark("HTTP cache"), .switch),
                    JsonKey("enableAccessibility", mark("Accessibility"), .list),
                ]),
            ],
            templates: [JsonTemplate(mark("System app"), mark("Default values for a new manifest.json.")) { text }]
        ) { _ in [] }
    }

    private static let text = """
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

        """
}
