using Avalonia.Controls;
using Avalonia.Platform.Storage;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Services;

/// <summary>A group of file extensions for the file dialogs.</summary>
public sealed record FileType(string Name, params string[] Patterns)
{
    public static FileType Any { get; } = new(Mark("All files"), "*.*");

    public bool Matches(string path) => Patterns.Any(p => p is "*.*" or "*" || (p.StartsWith("*.", StringComparison.Ordinal) ? path.EndsWith(p[1..], StringComparison.OrdinalIgnoreCase) : Path.GetFileName(path).Equals(p, StringComparison.OrdinalIgnoreCase)));

    internal FilePickerFileType ToPicker() => new(T(Name)) { Patterns = Patterns };
}

/// <summary>File and folder dialogs. Each dialog remembers its last folder under the given key.</summary>
public sealed class FilePicker
{
    /// <summary>Set by the main window.</summary>
    internal TopLevel? Owner { get; set; }

    /// <summary>Answers the dialogs in tests, where no window of the system can open. Gets the title and returns the chosen paths.</summary>
    internal Func<string, IReadOnlyList<string>>? Answers { get; set; }

    public async Task<string?> OpenFileAsync(string title, string key, params FileType[] types) => (await OpenAsync(title, key, false, types)).FirstOrDefault();

    public Task<IReadOnlyList<string>> OpenFilesAsync(string title, string key, params FileType[] types) => OpenAsync(title, key, true, types);

    public async Task<string?> OpenFolderAsync(string title, string key)
    {
        if (Answers is not null) return Answers(title).FirstOrDefault();
        var storage = Storage();
        var folders = await storage.OpenFolderPickerAsync(new FolderPickerOpenOptions { Title = title, SuggestedStartLocation = await StartFolderAsync(storage, key) });
        string? path = folders.Count > 0 ? folders[0].TryGetLocalPath() : null;
        if (path is not null) Remember(key, path);
        return path;
    }

    public async Task<string?> SaveFileAsync(string title, string key, string suggestedName, params FileType[] types)
    {
        if (Answers is not null) return Answers(title).FirstOrDefault();
        var storage = Storage();
        var file = await storage.SaveFilePickerAsync(new FilePickerSaveOptions
        {
            Title = title,
            SuggestedFileName = FileNames.Clean(suggestedName),
            FileTypeChoices = [.. types.Select(t => t.ToPicker())],
            DefaultExtension = types.FirstOrDefault()?.Patterns.FirstOrDefault(p => p.StartsWith("*.", StringComparison.Ordinal) && p != "*.*")?[2..],
            ShowOverwritePrompt = true,
            SuggestedStartLocation = await StartFolderAsync(storage, key),
        });
        string? path = file?.TryGetLocalPath();
        if (path is not null) Remember(key, Path.GetDirectoryName(path)!);
        return path;
    }

    private async Task<IReadOnlyList<string>> OpenAsync(string title, string key, bool several, FileType[] types)
    {
        if (Answers is not null) return Answers(title);
        var storage = Storage();
        var files = await storage.OpenFilePickerAsync(new FilePickerOpenOptions
        {
            Title = title,
            AllowMultiple = several,
            FileTypeFilter = [.. types.Append(FileType.Any).DistinctBy(t => t.Name).Select(t => t.ToPicker())],
            SuggestedStartLocation = await StartFolderAsync(storage, key),
        });
        var paths = files.Select(f => f.TryGetLocalPath()).OfType<string>().ToList();
        if (paths.Count > 0) Remember(key, Path.GetDirectoryName(paths[0])!);
        return paths;
    }

    private IStorageProvider Storage() => Owner?.StorageProvider ?? throw new InvalidOperationException("There is no window for the file dialog.");

    private static async Task<IStorageFolder?> StartFolderAsync(IStorageProvider storage, string key)
        => AppHost.Settings.LastFolders.TryGetValue(key, out string? folder) && Directory.Exists(folder) ? await storage.TryGetFolderFromPathAsync(folder) : null;

    private static void Remember(string key, string folder) => AppHost.SettingsStore.Update(s => s.LastFolders[key] = folder);
}
