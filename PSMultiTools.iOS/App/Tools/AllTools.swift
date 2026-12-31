/// Every tool of the app, in the order of the lists. IDs, names and descriptions are the ones of the desktop program where it has the same tool.
@MainActor
func allTools() -> [ToolInfo] {
    senderTools() + connectionTools() + packageTools() + builderTools() + editorTools() + discTools() + libraryTools() + programTools() + consoleTools() + ps3Tools() + mediaTools()
}
