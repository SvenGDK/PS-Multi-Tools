using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Ps5;

/// <summary>Values that the shell server shows after the connection.</summary>
public sealed record ConsoleStatus(string Model, string Serial, string Software, string SocTemperature, string CpuTemperature, string CpuFrequency);

/// <summary>Connection to shsrv, a simple shell on the PS5 (telnet, port 2323). It is ready when its prompt "/$ " arrives.</summary>
public sealed partial class ShellClient : IDisposable
{
    public const int Port = 2323;

    /// <summary>The server starts a program for each connection, which can take several seconds.</summary>
    private static readonly TimeSpan GreetingTime = TimeSpan.FromSeconds(30), AnswerTime = TimeSpan.FromSeconds(15);

    private readonly TcpClient client = new() { NoDelay = true };
    private NetworkStream stream = null!;

    private ShellClient() { }

    /// <summary>Text shown before the first prompt.</summary>
    public string Greeting { get; private set; } = "";

    public static async Task<ShellClient> ConnectAsync(string host, CancellationToken token, int port = Port)
    {
        var shell = new ShellClient();
        try
        {
            using (var limit = CancellationTokenSource.CreateLinkedTokenSource(token))
            {
                limit.CancelAfter(TimeSpan.FromSeconds(6));
                await shell.client.ConnectAsync(host.Trim(), port, limit.Token).ConfigureAwait(false);
            }
            shell.stream = shell.client.GetStream();
            shell.Greeting = await shell.ReadToPromptAsync(GreetingTime, token).ConfigureAwait(false);
            return shell;
        }
        catch (Exception ex) when (ex is SocketException or IOException or OperationCanceledException)
        {
            shell.Dispose();
            token.ThrowIfCancellationRequested();
            throw new UserException(T($"No connection to {host}:{port}. Send the shsrv payload to the PS5 first."), ex);
        }
        catch
        {
            shell.Dispose();
            throw;
        }
    }

    /// <summary>Runs a command and returns its output without the echo and the prompt.</summary>
    public async Task<string> RunAsync(string command, CancellationToken token)
    {
        try
        {
            await stream.WriteAsync(Encoding.ASCII.GetBytes(command + "\r\n"), token).ConfigureAwait(false);
            string answer = await ReadToPromptAsync(AnswerTime, token).ConfigureAwait(false);
            // Some versions repeat the command in the first line.
            return answer.StartsWith(command + "\n", StringComparison.Ordinal) ? answer[command.Length..].Trim() : answer;
        }
        catch (Exception ex) when (ex is SocketException or IOException)
        {
            throw new UserException(T("The PS5 closed the connection to the shell."), ex);
        }
    }

    /// <summary>Reads the values of the greeting. Fails when none of them is there.</summary>
    public static ConsoleStatus ParseStatus(string greeting)
    {
        var values = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (string line in greeting.Split('\n'))
        {
            int colon = line.IndexOf(':');
            if (colon > 0) values.TryAdd(line[..colon].Trim(), line[(colon + 1)..].Trim());
        }
        string Value(string key) => values.GetValueOrDefault(key) ?? "";
        var status = new ConsoleStatus(Value("Model"), Value("S/N"), Value("S/W"), Value("SoC temp"), Value("CPU temp"), Value("CPU freq"));
        return status == new ConsoleStatus("", "", "", "", "", "") ? throw new UserException(T("The shell server sent no console data. Its version may be too old.")) : status;
    }

    public void Dispose() => client.Dispose();

    private async Task<string> ReadToPromptAsync(TimeSpan time, CancellationToken token)
    {
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(time);
        using var data = new MemoryStream();
        byte[] buffer = new byte[4096];
        try
        {
            while (true)
            {
                int read = await stream.ReadAsync(buffer, limit.Token).ConfigureAwait(false);
                if (read == 0) break;
                data.Write(buffer, 0, read);
                string text = Clean(data);
                if (Prompt().Match(text) is { Success: true } prompt) return text[..prompt.Index].Trim();
            }
        }
        catch (OperationCanceledException) when (!token.IsCancellationRequested)
        {
            if (data.Length == 0) throw new UserException(T("The shell server on the PS5 did not answer in time."));
        }
        return Clean(data).Trim();
    }

    /// <summary>Text without telnet commands and carriage returns.</summary>
    private static string Clean(MemoryStream data)
    {
        const byte Command = 0xFF;
        var source = data.GetBuffer().AsSpan(0, (int)data.Length);
        byte[] text = new byte[source.Length];
        int length = 0;
        for (int i = 0; i < source.Length; i++)
        {
            if (source[i] != Command)
            {
                if (source[i] is not ((byte)'\r' or 0)) text[length++] = source[i];
                continue;
            }
            // The rest of the command can still be on its way.
            if (++i == source.Length) break;
            // The byte 0xFF itself is sent twice. Four commands have an option behind them.
            if (source[i] == Command) text[length++] = Command;
            else if (source[i] is >= 0xFB and <= 0xFE) i++;
        }
        return Encoding.UTF8.GetString(text, 0, length);
    }

    [GeneratedRegex(@"(^|\n)[^\n]*\$ $")]
    private static partial Regex Prompt();
}
