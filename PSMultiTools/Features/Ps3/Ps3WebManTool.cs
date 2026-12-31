using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>A command as button.</summary>
public sealed record WebManButton(WebManCommand Command, string Icon)
{
    public string Label => Command.Label;

    public string Description => Command.Description;
}

/// <summary>Buttons that belong together.</summary>
public sealed record WebManGroup(string Title, IReadOnlyList<WebManButton> Buttons);

/// <summary>A page of the web interface.</summary>
public sealed record WebManPage(string Title, string Path)
{
    public override string ToString() => Title;
}

/// <summary>All commands of webMAN MOD and its web interface.</summary>
public sealed partial class Ps3WebManTool : ToolViewModel
{
    private readonly ChoiceField action;
    private readonly Dictionary<string, TextField[]> inputs = [];

    public Ps3WebManTool()
    {
        Address.Changed += () => { Temperatures = ""; ShowPage(SelectedPage); };
        Groups =
        [
            Group(T("Game and disc"), WebManTopic.Game), Group(T("Console"), WebManTopic.Console), Group(T("Power"), WebManTopic.Power),
        ];
        var forms = WebManCommands.All.Where(c => c.Inputs.Count > 0).OrderBy(c => c.Topic != WebManTopic.Install).ToList();
        action = new ChoiceField(T("What to do"), forms.Select(c => new Choice(c.Label, c, c.Description))) { Help = forms[0].Description };
        action.Changed += _ => ShowInputs();
        foreach (var command in forms) inputs[command.Id] = [.. command.Inputs.Select(CreateField)];
        Form = [new FormSection(T("Downloads and installation"), [action, .. inputs.Values.SelectMany(f => f)])];
        ShowInputs();
    }

    public ConsoleAddressField Address { get; } = ConsoleAddressField.HostOnly(ConsoleId.PS3);

    public IReadOnlyList<WebManGroup> Groups { get; }

    /// <summary>Commands that need an address or a path.</summary>
    public IReadOnlyList<FormSection> Form { get; }

    [ObservableProperty]
    public partial string SendLabel { get; private set; } = "";

    /// <summary>True from sending a command to its answer.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(CanSend))]
    public partial bool IsSending { get; private set; }

    public bool CanSend => !IsSending;

    /// <summary>Temperatures, or why there are none.</summary>
    [ObservableProperty]
    public partial string Temperatures { get; private set; } = "";

    // --- Web interface ---

    public IReadOnlyList<WebManPage> Pages { get; } =
        [new(T("Start page"), "/"), new(T("Temperatures in °C"), "/tempc.html"), new(T("Temperatures in °F"), "/tempf.html"), new(T("Setup"), "/setup.ps3")];

    [ObservableProperty]
    public partial WebManPage? SelectedPage { get; set; }

    [ObservableProperty]
    public partial Uri? PageAddress { get; private set; }

    /// <summary>0 = commands, 1 = web interface.</summary>
    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(ShowsCommands), nameof(ShowsPages))]
    public partial int Tab { get; set; }

    public bool ShowsCommands => Tab == 0;

    public bool ShowsPages => Tab == 1;

    public override void OnShown() => Address.Refresh();

    partial void OnTabChanged(int value)
    {
        if (value == 1 && SelectedPage is null) SelectedPage = Pages[0];
    }

    partial void OnSelectedPageChanged(WebManPage? value) => ShowPage(value);

    [RelayCommand]
    private Task RunAsync(WebManButton button) => SendAsync(button.Command, []);

    [RelayCommand]
    private async Task SendFormAsync()
    {
        var command = action.ValueAs<WebManCommand>();
        var fields = inputs[command.Id];
        bool valid = true;
        foreach (var field in fields) valid &= (field.Error = field.Check()) is null;
        if (valid) await SendAsync(command, [.. fields.Select(f => f.Value)]);
    }

    [RelayCommand]
    private async Task ReadStatusAsync()
    {
        if (!Address.IsComplete()) return;
        Temperatures = T("Asking the PS3");
        string host = Address.Address.Host, answer;
        try
        {
            using var client = new WebManClient(host, Ps3Console.WebPort);
            answer = await Task.Run(() => client.ReadStatusAsync(CancellationToken.None)) is { } status
                ? T($"CPU {status.Cpu} °C, RSX {status.Rsx} °C") : T("webMAN MOD answers, but sends no temperatures.");
        }
        catch (Exception ex) { answer = UserException.Describe(ex); }
        // The user can enter the address of another console meanwhile.
        if (host == Address.Address.Host) Temperatures = answer;
    }

    [RelayCommand]
    private void OpenInBrowser()
    {
        if (PageAddress is { } address) SystemOpen.Url(address.AbsoluteUri);
    }

    private async Task SendAsync(WebManCommand command, string[] values)
    {
        if (IsSending || !Address.IsComplete() || !await Ps3Console.ConfirmAsync(command)) return;
        string host = Address.Address.Host;
        if (command.TakesLong)
        {
            await RunJobAsync(JobNameOf(command), async operation =>
            {
                operation.Begin(T("Waiting for the PS3"));
                using var client = new WebManClient(host, Ps3Console.WebPort);
                return ToResult(command, await client.SendAsync(command, values, operation.Token));
            });
            return;
        }
        IsSending = true;
        Result = null;
        try
        {
            using var client = new WebManClient(host, Ps3Console.WebPort);
            Result = ToResult(command, await Task.Run(() => client.SendAsync(command, values, CancellationToken.None)));
        }
        catch (Exception ex) { ShowError(ex); }
        finally { IsSending = false; }
    }

    /// <summary>The activity list keeps finished jobs, so their names must not read like an order.</summary>
    private static string JobNameOf(WebManCommand command) => command.Id switch
    {
        "refresh" => T("Scan for games", "name of a running job"),
        "install-package" => T("Install a package", "name of a running job"),
        "install-theme" => T("Install a theme", "name of a running job"),
        _ => command.Label,
    };

    private static ToolResult ToResult(WebManCommand command, WebManReply reply) => new(Ps3Console.Join(command.Label, reply.Text)) { IsError = !reply.Accepted };

    private static TextField CreateField(WebManInput input) => new(input.Label)
    {
        Text = input.Preset, Placeholder = input.Kind == WebManInputKind.ConsolePath ? "/dev_hdd0/" : "http://", IsRequired = true, Validate = text => WebManCommand.Check(input, text),
    };

    private void ShowInputs()
    {
        var command = action.ValueAs<WebManCommand>();
        foreach (var (id, fields) in inputs) foreach (var field in fields) field.IsVisible = id == command.Id;
        SendLabel = command.SendLabel;
    }

    private void ShowPage(WebManPage? page)
    {
        var address = Address.Address;
        PageAddress = page is not null && address.HasHost && HostNames.IsValid(address.Host) ? new UriBuilder("http", address.Host, Ps3Console.WebPort, page.Path).Uri : null;
    }

    private static WebManGroup Group(string title, WebManTopic topic)
        => new(title, [.. WebManCommands.All.Where(c => c.Topic == topic && c.Inputs.Count == 0).Select(c => new WebManButton(c, IconOf(c.Id)))]);

    internal static string IconOf(string id) => id switch
    {
        "play" => "Icon.Play",
        "unmount" => "Icon.CircleX",
        "eject" => "Icon.Eject",
        "insert" => "Icon.Disc3",
        "exit" => "Icon.LogOut",
        "reload" => "Icon.RotateCcw",
        "record" => "Icon.Film",
        "music" => "Icon.Volume2",
        "refresh" => "Icon.FolderSync",
        "info" => "Icon.Tv",
        "shutdown" => "Icon.PowerOff",
        "restart" or "reboot-hard" => "Icon.Power",
        "restart-scan" => "Icon.FolderSync",
        "restart-version" => "Icon.Info",
        _ => "Icon.RefreshCw",
    };
}
