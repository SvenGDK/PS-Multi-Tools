using System.IO.Pipes;
using System.Text;
using PSMultiTools.Core.App;

namespace PSMultiTools.Services;

/// <summary>
/// Hands files over to the program that is already open, for example after a double click on a package.
/// Starting the program without files always opens a new window.
/// </summary>
public sealed class RunningInstance(string name = RunningInstance.DefaultName)
{
    private const string DefaultName = "ps-multi-tools-files";
    private const int ConnectTimeout = 400;
    private const int Attempts = 8;
    private static readonly TimeSpan BetweenAttempts = TimeSpan.FromMilliseconds(60);

    /// <summary>Returns false when no other window is open.</summary>
    public bool TrySend(IReadOnlyList<string> files)
    {
        byte[] message = Encoding.UTF8.GetBytes(string.Join('\n', files.Select(Path.GetFullPath)) + "\n\n");
        // The open window takes one start after the other. When several files are opened at once, a connection can be closed without an answer.
        for (int i = 0; i < Attempts; i++)
        {
            try
            {
                using var pipe = new NamedPipeClientStream(".", name, PipeDirection.InOut, PipeOptions.CurrentUserOnly);
                pipe.Connect(ConnectTimeout);
                pipe.Write(message);
                pipe.Flush();
                if (pipe.ReadByte() == 1) return true;
            }
            catch (Exception ex) when (ex is TimeoutException or UnauthorizedAccessException) { return false; }
            catch (IOException) { /* Closed before the answer. */ }
            Thread.Sleep(BetweenAttempts);
        }
        return false;
    }

    /// <summary>Waits for files from later starts until the token is cancelled. Only the first window of a user gets them.</summary>
    public async Task ListenAsync(Action<IReadOnlyList<string>> open, CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            bool isConnected = false;
            try
            {
                await using var pipe = new NamedPipeServerStream(name, PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                await pipe.WaitForConnectionAsync(token).ConfigureAwait(false);
                isConnected = true;
                var files = new List<string>();
                using var reader = new StreamReader(pipe, Encoding.UTF8, leaveOpen: true);
                while (await reader.ReadLineAsync(token).ConfigureAwait(false) is { Length: > 0 } line) files.Add(line);
                await pipe.WriteAsync(new byte[] { 1 }, token).ConfigureAwait(false);
                if (files.Count > 0) open(files);
            }
            catch (OperationCanceledException) { return; }
            catch (UnauthorizedAccessException) { return; }
            catch (IOException ex)
            {
                AppLog.Info($"Files from other starts: {ex.Message}");
                // The sender ended too early. Otherwise the name belongs to another window, which can be closed later.
                if (isConnected) continue;
                try { await Task.Delay(TimeSpan.FromSeconds(5), token).ConfigureAwait(false); }
                catch (OperationCanceledException) { return; }
            }
        }
    }
}
