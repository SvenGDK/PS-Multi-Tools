using System.Diagnostics;
using System.Reflection;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Install;

/// <summary>Starts the receiver of the project pkg-sender on a PS5 that runs an ELF loader. With it, the PS5 installs packages without etaHEN.</summary>
public static class ReceiverStarter
{
    private const string Program = "ps5-receiver.elf";
    private static readonly TimeSpan StartTime = TimeSpan.FromSeconds(20);

    /// <summary>True when the ELF loader answers.</summary>
    public static Task<bool> CanStartAsync(string host, CancellationToken token, int loaderPort = InstallerFinder.LoaderPort) => PayloadSender.IsOpenAsync(host, loaderPort, TimeSpan.FromSeconds(2.5), token);

    /// <summary>Sends the receiver and waits until it answers.</summary>
    public static async Task<FoundInstaller> StartAsync(string host, Operation operation, int loaderPort = InstallerFinder.LoaderPort, int? port = null)
    {
        operation.Begin(T("Starting the receiver on the PS5"));
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream($"PSMultiTools.Core.Data.Install.{Program}") ?? throw new InvalidOperationException($"{Program} is not part of the program.");
        byte[] data = new byte[stream.Length];
        await stream.ReadExactlyAsync(data, operation.Token).ConfigureAwait(false);
        // The loader only answers when it refuses the program.
        string answer = await PayloadSender.SendAsync(host, loaderPort, data, operation, name: Program).ConfigureAwait(false);
        if (answer.Length > 0) operation.Log(answer);
        for (long start = Stopwatch.GetTimestamp(); Stopwatch.GetElapsedTime(start) < StartTime;)
        {
            if (await InstallerFinder.WebServiceAsync(host, port ?? InstallerKind.Receiver.Port, operation.Token).ConfigureAwait(false) is { Kind: InstallerKind.Receiver } receiver) return receiver;
            await Task.Delay(500, operation.Token).ConfigureAwait(false);
        }
        throw new UserException(Sentences(T("The receiver does not answer after its start. Look at the messages on the PS5 and try again."), answer.Length > 0 ? answer : null));
    }
}
