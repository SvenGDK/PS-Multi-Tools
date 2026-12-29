using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Dialogs;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Shared;

/// <summary>Finds the consoles in the network and saves their addresses for all tools.</summary>
public sealed partial class FindConsolesTool : ToolViewModel
{
    public ConsoleSearch Search { get; } = new();

    public override void OnShown()
    {
        if (!Search.HasRun && !Search.IsRunning) _ = Search.ToggleAsync();
    }

    public override void OnHidden() => Search.Stop();

    [RelayCommand]
    private async Task UseAsync(FoundLine line)
    {
        if (line.Found.Console is not { } console)
        {
            string? chosen = await AppHost.Dialogs.ChooseAsync(T("Find consoles"), T($"Which console is {line.Found.Address}?"), [.. ConsoleSearch.Connected.Select(c => new DialogChoice(c.ToString(), ConsoleInfo.Of(c).Name))]);
            if (!Enum.TryParse(chosen, out console)) return;
        }
        AppHost.SettingsStore.Update(_ => ConsoleAddressPrompt.SettingsOf(console).Host = line.Found.Address);
        AppHost.Toasts.Success(T($"{line.Found.Address} is the address of your {ConsoleInfo.Of(console).Name} now."));
        foreach (var other in Search.Lines) other.Refresh();
    }
}
