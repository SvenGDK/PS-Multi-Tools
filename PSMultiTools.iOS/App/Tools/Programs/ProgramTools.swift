/// Tools for programs of the PS5.
@MainActor
func programTools() -> [ToolInfo] {
    [
        ToolInfo(
            "ps5.payload-builder", mark("Payload builder"), mark("Builds \"SELF decrypter\" and \"App titles\" with your settings on GitHub and restores changed icons."),
            .hammer, .connection, [.ps5], keywords: "github actions elf app title icon restore"
        ) { PayloadBuilderTool($0) },
    ]
}
