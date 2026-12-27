using System.Net;
using System.Net.Sockets;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Library;

/// <summary>Starts programs and titles on the console through the payload websrv, which listens on port 8080.</summary>
public static class Ps5WebSrv
{
    /// <summary>Changed only by tests.</summary>
    public static int Port { get; internal set; } = 8080;

    /// <summary>Starts a program in the background with a working folder.</summary>
    public static Task StartAsync(string host, int port, string program, string folder, IReadOnlyList<string> arguments, CancellationToken token)
        => SendAsync(StartAddress(host, port, program, folder, arguments),
            T($"{RemotePath.NameOf(program)} could not be started. Check that the file is on the console and not already running."), token);

    /// <summary>Starts a title that is registered on the console.</summary>
    public static Task LaunchAsync(string host, int port, string titleId, CancellationToken token)
        => SendAsync(LaunchAddress(host, port, titleId), T($"The console could not start {titleId}. Check that it is installed."), token);

    /// <summary>Address that runs a program. The first argument is the program itself, as programs expect it.</summary>
    internal static Uri StartAddress(string host, int port, string program, string folder, IReadOnlyList<string> arguments)
    {
        string line = string.Join(' ', arguments.Prepend(program).Select(Escape));
        return new($"{Root(host, port)}/hbldr?pipe=0&daemon=1&path={Uri.EscapeDataString(program)}&args={Uri.EscapeDataString(line)}&cwd={Uri.EscapeDataString(folder)}");
    }

    internal static Uri LaunchAddress(string host, int port, string titleId) => new($"{Root(host, port)}/launch?titleId={Uri.EscapeDataString(titleId)}");

    /// <summary>The payload splits the arguments at spaces. A backslash keeps the next letter.</summary>
    private static string Escape(string argument) => argument.Replace("\\", "\\\\", StringComparison.Ordinal).Replace(" ", "\\ ", StringComparison.Ordinal);

    private static string Root(string host, int port)
    {
        host = host.Trim();
        if (!HostNames.IsValid(host)) throw new UserException(T($"{host} is not a valid IP address."));
        return $"http://{(host.Contains(':') ? $"[{host}]" : host)}:{port}";
    }

    private static async Task SendAsync(Uri address, string failure, CancellationToken token)
    {
        try
        {
            using var response = await Http.Console.GetAsync(address, token).ConfigureAwait(false);
            if (response.IsSuccessStatusCode) return;
            if (response.StatusCode == HttpStatusCode.ServiceUnavailable) throw new UserException(failure);
            throw new UserException(response.StatusCode == HttpStatusCode.NotFound
                ? T("The program that answers is not websrv, or its version is too old.") : T($"websrv answered with error {(int)response.StatusCode}."));
        }
        catch (HttpRequestException ex) when (ex.InnerException is SocketException or IOException or null
            || ex.HttpRequestError is HttpRequestError.ConnectionError or HttpRequestError.ResponseEnded) { throw NoAnswer(address, ex); }
        catch (TaskCanceledException ex) when (!token.IsCancellationRequested) { throw NoAnswer(address, ex); }
    }

    private static UserException NoAnswer(Uri address, Exception reason)
        => new(T($"websrv does not answer at {address.Host}:{address.Port}. Send the websrv payload to the PS5 first."), reason);
}
