namespace PSMultiTools.Core.Ps5;

/// <summary>The keys of manifest.json, which belongs to the apps of the system that are written with React Native.</summary>
internal static class JsonManifestKeys
{
    public static JsonFileType Create() => new("manifest.json",
    [
        new(Mark("General"),
        [
            new("applicationName", Mark("Name"), JsonKeyType.Text),
            new("titleId", Mark("Title ID"), JsonKeyType.Text) { Check = JsonRules.TitleId, Start = "\"NPXS00000\"" },
            new("applicationVersion", Mark("Version"), JsonKeyType.Text) { Start = "\"0.0.0+000\"", Help = Mark("For example 4.0.0+12005.") },
            new("reactNativePlaystationVersion", Mark("React Native version"), JsonKeyType.Text) { Start = "\"0.00.0-000.0\"", Help = Mark("For example 0.59.6-683.1.") },
            new("bootAnimation", Mark("Startup animation"), JsonKeyType.Text) { Start = "\"default\"" },
        ]),
        new(Mark("Source code"),
        [
            new("repositoryUrl", Mark("Repository"), JsonKeyType.Text),
            new("commitHash", Mark("Commit"), JsonKeyType.Text),
            new("applicationData.branchType", Mark("Branch"), JsonKeyType.Text) { Start = "\"release\"" },
        ]),
        new(Mark("Options"),
        [
            new("twinTurbo", Mark("Twin Turbo"), JsonKeyType.Switch) { Start = "true" },
            new("enableHttpCache", Mark("HTTP cache"), JsonKeyType.Switch),
            new("enableAccessibility", Mark("Accessibility"), JsonKeyType.List),
        ]),
    ],
    [
        new(Mark("System app"), Mark("Default values for a new manifest.json."), () => """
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

            """.Replace("\r\n", "\n", StringComparison.Ordinal)),
    ], _ => []);
}
