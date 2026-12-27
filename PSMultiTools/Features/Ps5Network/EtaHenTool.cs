using System.Globalization;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps5;
using PSMultiTools.Features.Shared;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>One setting with its value in the file and the value on the page.</summary>
public sealed partial class EtaHenItem : ObservableObject
{
    private readonly EtaHenOption option;
    private string original;

    internal EtaHenItem(EtaHenOption option)
    {
        this.option = option;
        original = option.Fallback;
        Choices = option.Choices;
        Show(option.Fallback);
    }

    public string Key => option.Key;
    public string Label => option.Label;
    public string? Help => option.Help;
    public bool HasHelp => option.Help is not null;
    public bool IsSwitch => option.Kind == EtaHenOptionKind.Switch;
    public bool IsNumber => option.Kind == EtaHenOptionKind.Number;
    public bool IsChoice => option.Kind == EtaHenOptionKind.Choice;
    public decimal Minimum => option.Minimum;
    public decimal Maximum => option.Maximum;

    /// <summary>The names of the values. A value this version does not know gets an entry of its own, so it is kept.</summary>
    [ObservableProperty]
    public partial IReadOnlyList<string> Choices { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsChanged))]
    public partial bool IsOn { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsChanged))]
    public partial decimal? Number { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(IsChanged))]
    public partial int Index { get; set; } = -1;

    /// <summary>The text for the file. Unchanged settings keep the exact text, also when it has a meaning this version does not know.</summary>
    public string Value => option.Kind switch
    {
        EtaHenOptionKind.Switch => IsOn == (original != "0") ? original : IsOn ? "1" : "0",
        EtaHenOptionKind.Number => Number is { } n ? ((int)n).ToString(CultureInfo.InvariantCulture) : original,
        _ => Index >= 0 && Index < option.Choices.Count ? Index.ToString(CultureInfo.InvariantCulture) : original,
    };

    public bool IsChanged => Value != original;

    /// <summary>Takes over a value of the file.</summary>
    internal void Load(string? value)
    {
        original = string.IsNullOrEmpty(value) ? option.Fallback : value;
        Show(original);
        OnPropertyChanged(nameof(IsChanged));
    }

    [RelayCommand]
    internal void Undo() => Show(original);

    private void Show(string value)
    {
        switch (option.Kind)
        {
            case EtaHenOptionKind.Switch: IsOn = value != "0"; break;
            case EtaHenOptionKind.Number: Number = int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out int n) ? n : null; break;
            default:
                bool isKnown = int.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out int index) && index < option.Choices.Count;
                Choices = isKnown ? option.Choices : [.. option.Choices, T($"Other value ({value})")];
                Index = isKnown ? index : option.Choices.Count;
                break;
        }
    }
}

/// <summary>Settings with one heading.</summary>
public sealed record EtaHenGroup(string Name, IReadOnlyList<EtaHenItem> Items);

/// <summary>Edits the settings of etaHEN on a PS5.</summary>
public sealed partial class EtaHenTool : ToolViewModel
{
    private const string ToolId = "ps5.etahen";
    private readonly List<EtaHenItem> items;
    private readonly BackupChoice backups = new(ToolId);

    public EtaHenTool()
    {
        var all = EtaHenConfig.Options.Select(o => (o.Group, Item: new EtaHenItem(o))).ToList();
        items = [.. all.Select(a => a.Item)];
        // The order puts groups of similar height next to each other.
        string[] order = ["Startup", "Controller shortcuts", "Services", "Overlay", "For developers", "Rest mode", "kstuff", "Fan and games"];
        Groups = [.. all.GroupBy(a => a.Group).OrderBy(g => Array.IndexOf(order, g.Key)).Select(g => new EtaHenGroup(T(g.Key), [.. g.Select(a => a.Item)]))];
        foreach (var item in items) item.PropertyChanged += (_, e) => { if (e.PropertyName == nameof(EtaHenItem.IsChanged)) CountChanges(); };
        LoadCopy();
    }

    public ConsoleAddressField Address { get; } = ConsoleAddressField.Ftp(ConsoleId.PS5);

    public IReadOnlyList<EtaHenGroup> Groups { get; }

    public BackupChoiceView Backups => new(backups);

    /// <summary>True when a file was loaded, from the console or from the copy of the last visit.</summary>
    [ObservableProperty]
    public partial bool IsLoaded { get; private set; }

    [ObservableProperty]
    public partial string Source { get; private set; } = "";

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasChanges), nameof(ChangeText))]
    public partial int Changes { get; private set; }

    public bool HasChanges => Changes > 0;

    public override bool HasUnsavedChanges => HasChanges;

    public string ChangeText => Changes == 0 ? T("No changes") : T(Changes, $"{Changes} change", $"{Changes} changes");

    private static string CopyFolder => AppPaths.CacheFolder("etaHEN");

    private string CopyPath => Path.Combine(CopyFolder, FileNames.Clean(Address.Host.Trim(), "console") + ".ini");

    public override void OnShown()
    {
        Address.Refresh();
        if (!IsLoaded) LoadCopy();
    }

    [RelayCommand]
    private async Task LoadAsync()
    {
        if (!Address.IsComplete()) return;
        if (HasChanges && !await AppHost.Dialogs.ConfirmAsync(T("Load the settings again"), T(Changes, $"{Changes} change on this page will be lost.", $"{Changes} changes on this page will be lost."), T("Load"))) return;
        byte[]? data = null;
        await RunJobAsync(T("Load the etaHEN settings"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectAsync(Address.Address, operation.Token);
            data = await ftp.ReadAsync(EtaHenConfig.RemotePath, operation.Token) ?? throw new UserException(T($"The console has no {EtaHenConfig.RemotePath}. Start etaHEN once to create the file."));
            OutputFile.WriteAllBytes(CopyPath, data);
            return null;
        });
        if (data is not null) Show(EtaHenConfig.Parse(data), T($"Loaded from {Address.Host.Trim()} at {DateTime.Now:t}"));
    }

    [RelayCommand]
    private async Task SaveAsync()
    {
        if (!Address.IsComplete() || !HasChanges) return;
        var changes = items.Where(i => i.IsChanged).Select(i => (i.Key, i.Value)).ToList();
        foreach (var option in EtaHenConfig.Options)
            if (changes.FirstOrDefault(c => c.Key == option.Key).Value is { } value && EtaHenConfig.Check(option, value) is { } problem) { Result = new ToolResult(problem) { IsError = true }; return; }

        byte[]? written = null;
        var result = await RunJobAsync(T("Save the etaHEN settings"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectAsync(Address.Address, operation.Token);
            // The changes go into the current file, so nothing is lost that etaHEN has written since the file was loaded.
            byte[]? current = await ftp.ReadAsync(EtaHenConfig.RemotePath, operation.Token);
            if (current is null) operation.Log(T("The console has no settings file yet. It will be created."));
            else
            {
                var backup = ConsoleBackup.Create(ftp.Host, ToolId, T(changes.Count, $"{changes.Count} etaHEN setting changed", $"{changes.Count} etaHEN settings changed"));
                backup.Add("config.ini", EtaHenConfig.RemotePath, current);
            }
            var config = EtaHenConfig.Parse(current ?? []);
            foreach (var (key, value) in changes)
            {
                operation.Log($"{key}: {config[key] ?? T("not set")} -> {value}");
                config.Set(key, value);
            }
            byte[] data = config.ToBytes();
            await ftp.WriteAsync(EtaHenConfig.RemotePath, data, operation.Token);
            byte[]? check = await ftp.ReadAsync(EtaHenConfig.RemotePath, operation.Token);
            if (!check.AsSpan().SequenceEqual(data)) throw new UserException(T("The file on the console differs from the one that was sent. Save again."));
            OutputFile.WriteAllBytes(CopyPath, data);
            written = data;
            return new ToolResult(T("The settings were saved on the console. etaHEN uses them the next time it starts."));
        });
        if (result is null || written is null) return;
        Show(EtaHenConfig.Parse(written), T($"Saved on {Address.Host.Trim()} at {DateTime.Now:t}"));
        backups.Refresh();
        OnPropertyChanged(nameof(Backups));
    }

    [RelayCommand]
    private void UndoAll()
    {
        foreach (var item in items) item.Undo();
    }

    [RelayCommand]
    private async Task RestoreAsync()
    {
        if (backups.Backup is not { } backup || !Address.IsComplete()) return;
        if (!await AppHost.Dialogs.ConfirmAsync(T("Restore the settings"), T($"The settings from the backup \"{backup.Title}\" will be written to the PS5 at {Address.Host}."), T("Restore"))) return;
        var result = await RunJobAsync(T("Restore the etaHEN settings"), async operation =>
        {
            await using var ftp = await ConsoleFtp.ConnectAsync(Address.Address, operation.Token);
            await backup.RestoreAsync(ftp, operation);
            return new ToolResult(T("The old settings are back on the console. etaHEN uses them the next time it starts."));
        });
        if (result is null) return;
        byte[] data = await File.ReadAllBytesAsync(backup.PathOf(backup.Files[0].Name));
        OutputFile.WriteAllBytes(CopyPath, data);
        Show(EtaHenConfig.Parse(data), T($"Restored on {Address.Host.Trim()} at {DateTime.Now:t}"));
    }

    /// <summary>Shows the copy of the last visit, so the settings can be looked at and prepared while the console is off.</summary>
    private void LoadCopy()
    {
        try
        {
            if (!File.Exists(CopyPath)) return;
            Show(EtaHenConfig.Parse(File.ReadAllBytes(CopyPath)), T($"Safety copy from {File.GetLastWriteTime(CopyPath):g}"));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error("The copy of the etaHEN settings could not be read", ex); }
    }

    private void Show(EtaHenConfig config, string source)
    {
        foreach (var item in items) item.Load(config[item.Key]);
        (IsLoaded, Source) = (true, source);
        CountChanges();
    }

    private void CountChanges() => Changes = items.Count(i => i.IsChanged);
}

/// <summary>What a page shows of the backups.</summary>
public sealed class BackupChoiceView
{
    internal BackupChoiceView(BackupChoice choice) => Field = choice;

    public Tools.Fields.ChoiceField Field { get; }

    public bool HasBackups => Field.Choices.Count > 0;
}
