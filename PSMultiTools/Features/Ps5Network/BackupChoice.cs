using PSMultiTools.Core.Ps5;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Network;

/// <summary>A list with the saved originals of a tool.</summary>
internal sealed class BackupChoice : ChoiceField
{
    private readonly string tool;

    public BackupChoice(string tool) : base(T("Backup"), [])
    {
        this.tool = tool;
        Refresh();
    }

    public ConsoleBackup? Backup => Selected?.Value as ConsoleBackup;

    public bool HasBackups => Choices.Count > 0;

    /// <summary>Reads the list again. The newest backup is selected.</summary>
    public void Refresh()
    {
        Choices.Clear();
        foreach (var backup in ConsoleBackup.List(tool)) Choices.Add(new Choice($"{backup.Title} ({backup.Host})", backup));
        Selected = Choices.FirstOrDefault();
        Help = HasBackups ? T("The original files from before the change.") : T("There is no backup yet. One is made before every change.");
    }

    public override string? Check() => Selected is null ? T("There is no backup to restore.") : null;
}
