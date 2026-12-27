using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Ps3;

namespace PSMultiTools.Features.Ps3;

/// <summary>The most used commands and the state of the server on the Console tab.</summary>
public sealed partial class Ps3ConsolePanel : ObservableObject
{
    private static readonly string[] Commands = ["play", "exit", "refresh", "info", "restart", "shutdown"];

    public IReadOnlyList<WebManButton> Buttons { get; } = [.. Commands.Select(id => new WebManButton(WebManCommands.Find(id), Ps3WebManTool.IconOf(id)))];

    public Ps3Server Server => Ps3Server.Current;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanSend))]
    public partial bool IsSending { get; private set; }

    public bool CanSend => !IsSending;

    [RelayCommand]
    private async Task RunAsync(WebManButton button)
    {
        IsSending = true;
        try { await Ps3Console.RunAsync(button.Command); }
        catch (Exception ex) { AppHost.Toasts.Error(UserException.Describe(ex)); }
        finally { IsSending = false; }
    }

    [RelayCommand]
    private static void OpenServer() => AppHost.Navigator.OpenTool("ps3.netsrv");

    [RelayCommand]
    private void StopServer() => Server.Stop();
}
