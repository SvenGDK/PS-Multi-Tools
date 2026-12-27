using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps3;

/// <summary>Shows the header of signed programs of the PS3.</summary>
public sealed partial class Ps3SelfTool : ToolViewModel
{
    private static readonly FileType Programs = new(Mark("Signed programs"), "*.self", "*.sprx", "EBOOT.BIN", "*.bin", "*.edat");
    private readonly List<string> read = [];

    /// <summary>Reports of all files that were read, the newest at the end.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasReport))]
    public partial string Report { get; private set; } = "";

    public bool HasReport => Report.Length > 0;

    /// <summary>What can be done to see the encrypted part of the header.</summary>
    [ObservableProperty]
    public partial string? Hint { get; private set; }

    public override void UseFiles(IReadOnlyList<string> files) => _ = ReadAsync(files);

    [RelayCommand]
    private async Task ChooseAsync() => await ReadAsync(await AppHost.Files.OpenFilesAsync(T("Signed programs"), "ps3.self", Programs));

    [RelayCommand]
    private async Task CopyAsync()
    {
        if (await SystemClipboard.SetTextAsync(Report)) AppHost.Toasts.Info(T("The report was copied."));
    }

    [RelayCommand]
    private void Clear()
    {
        (Report, Hint, Result) = ("", null, null);
        read.Clear();
    }

    [RelayCommand]
    private async Task SaveAsync()
    {
        if (await AppHost.Files.SaveFileAsync(T("Save report"), "ps3.self.report", Path.GetFileName(read.LastOrDefault() ?? "program") + ".txt",
            new FileType(T("Text"), "*.txt")) is not { } file)
            return;
        try
        {
            OutputFile.WriteAllText(file, Report);
            AppHost.Toasts.Success(T("The report was saved."), new ToastAction(T("Open folder"), () => SystemOpen.Reveal(file)));
        }
        catch (Exception ex) { ShowError(ex); }
    }

    internal async Task ReadAsync(IReadOnlyList<string> files)
    {
        Result = null;
        foreach (string path in files)
        {
            try
            {
                var (text, isComplete) = await Task.Run(async () =>
                {
                    var self = SelfFile.Load(path);
                    string? metadata = await SelfMetadata.ReadAsync(path, Operation.None);
                    return (SelfReport.Create(self, metadata), metadata is not null);
                });
                Report = $"{(HasReport ? Report + "\n\n\n" : "")}{path}\n\n{text}";
                Hint = isComplete ? null : T($"The encrypted part of the header needs the key files of readself in {SelfMetadata.KeyFolder}.");
                read.Add(path);
            }
            catch (Exception ex) { ShowError(ex is UserException ? new UserException(Titled(Path.GetFileName(path), ex.Message), ex) : ex); }
        }
    }
}
