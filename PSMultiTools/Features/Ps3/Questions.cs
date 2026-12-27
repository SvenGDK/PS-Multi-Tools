using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>Questions before files are replaced, shared by the forms of the PS3.</summary>
internal static class Questions
{
    /// <summary>Asks when a folder contains files already. True when the job can start.</summary>
    public static async Task<bool> CanFillAsync(string folder, string action)
        => !Directory.Exists(folder) || !Directory.EnumerateFileSystemEntries(folder).Any()
            || await AppHost.Dialogs.ConfirmAsync(T("Folder is not empty"), T($"{folder} already contains files. Files with the same name are replaced."), action);

    /// <summary>Asks when the target exists and takes over a new name. True when the job can start.</summary>
    public static async Task<bool> CanSaveAsync(SaveField field)
    {
        if (await AppHost.Dialogs.ResolveTargetAsync(field.Value) is not { } target) return false;
        if (target != field.Value) field.Path = target;
        return true;
    }

    /// <summary>Asks when the parts of a split file exist already. True when the job can start.</summary>
    public static async Task<bool> CanSplitAsync(string firstPart)
    {
        string text = T($"{Path.GetFileName(firstPart)} is already in {Path.GetDirectoryName(firstPart)}. The parts will be written again.");
        return !File.Exists(firstPart) || await AppHost.Dialogs.ConfirmAsync(T("Replace parts"), text, T("Replace"));
    }
}
