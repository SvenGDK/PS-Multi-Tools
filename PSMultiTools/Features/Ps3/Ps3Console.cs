using PSMultiTools.Core.App;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Ps3;
using PSMultiTools.Features.Shared;

namespace PSMultiTools.Features.Ps3;

/// <summary>Sends commands to webMAN MOD on the PS3 of the settings.</summary>
internal static class Ps3Console
{
    /// <summary>Port of webMAN MOD. It is fixed, tests use another one.</summary>
    internal static int WebPort { get; set; } = 80;

    /// <summary>The address from the settings. The user is asked for it when it is missing. Null when the user cancels.</summary>
    public static Task<ConsoleAddress?> RequireAddressAsync() => ConsoleAddressPrompt.RequireAsync(ConsoleId.PS3);

    /// <summary>Asks before commands that end the running game. False when the user stops.</summary>
    public static async Task<bool> ConfirmAsync(WebManCommand command)
        => command.Question is not { } question || await AppHost.Dialogs.ConfirmAsync(command.Label, Sentences(command.Description, question), command.Label);

    /// <summary>Sends a command and shows the answer as a message. Used outside of the webMAN MOD page.</summary>
    public static async Task RunAsync(WebManCommand command)
    {
        if (await RequireAddressAsync() is not { } address || !await ConfirmAsync(command)) return;
        await SendAsync(address, command.Label, client => client.SendAsync(command, [], CancellationToken.None));
    }

    /// <summary>Sends a request and shows the answer as a message.</summary>
    /// <returns>True when webMAN MOD accepted it.</returns>
    public static async Task<bool> SendAsync(ConsoleAddress address, string title, Func<WebManClient, Task<WebManReply>> send)
    {
        using var client = new WebManClient(address.Host, WebPort);
        var reply = await Task.Run(() => send(client));
        string text = Join(title, reply.Text);
        if (reply.Accepted) AppHost.Toasts.Success(text);
        else AppHost.Toasts.Error(text);
        return reply.Accepted;
    }

    /// <summary>"Scan for games: 12 games found".</summary>
    public static string Join(string title, string answer) => answer.Length == 0 ? T($"{title}: sent to the PS3.") : Titled(title, ListOf(answer.Split('\n')));
}
