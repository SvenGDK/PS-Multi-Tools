using System.Buffers.Binary;
using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>An app on the device.</summary>
public sealed record InstalledApp(string Id, string Version);

/// <summary>Copies signed apps to an iPhone or iPad and installs them.</summary>
public static class AppInstaller
{
    private const string Folder = "PublicStaging";

    /// <summary>The apps that the user has installed and whose identifier begins with the text.</summary>
    public static async Task<IReadOnlyList<InstalledApp>> FindAsync(DeviceSession session, string prefix, CancellationToken token)
    {
        using var service = new PlistChannel(await session.StartAsync("com.apple.mobile.installation_proxy", token).ConfigureAwait(false));
        await service.SendAsync(new()
        {
            ["Command"] = "Browse",
            ["ClientOptions"] = new PlistDictionary { ["ApplicationType"] = "User", ["ReturnAttributes"] = new List<object> { "CFBundleIdentifier", "CFBundleShortVersionString" } },
        }, token).ConfigureAwait(false);
        var apps = new List<InstalledApp>();
        while (true)
        {
            var answer = await service.ReceiveAsync(TimeSpan.FromSeconds(60), token).ConfigureAwait(false);
            if (answer.Text("Error") is { } error) throw DeviceSession.Refused(error);
            foreach (var app in answer.List("CurrentList").OfType<PlistDictionary>())
                if (app.Text("CFBundleIdentifier") is { } id && id.StartsWith(prefix, StringComparison.Ordinal)) apps.Add(new InstalledApp(id, app.Text("CFBundleShortVersionString") ?? ""));
            if (answer.Text("Status") == "Complete") return apps;
        }
    }

    /// <summary>Installs a signed .ipa file. An older version of the app is replaced and keeps its data.</summary>
    public static async Task InstallAsync(DeviceSession session, string file, string bundleId, Operation operation)
    {
        string target = $"{Folder}/{bundleId}.ipa";
        using var files = new DeviceFiles(await session.StartAsync("com.apple.afc", operation.Token).ConfigureAwait(false));
        await files.CreateFolderAsync(Folder, operation.Token).ConfigureAwait(false);
        try
        {
            await files.UploadAsync(file, target, operation.Part(0, 0.6), T("Copying the app to the device")).ConfigureAwait(false);
            await StartInstallationAsync(session, target, bundleId, operation.Part(0.6, 1)).ConfigureAwait(false);
        }
        finally { await files.TryDeleteAsync(target).ConfigureAwait(false); }
    }

    /// <param name="path">The file on the device.</param>
    private static async Task StartInstallationAsync(DeviceSession session, string path, string bundleId, Operation operation)
    {
        operation.Report(0, 100, T("Installing the app"));
        using var service = new PlistChannel(await session.StartAsync("com.apple.mobile.installation_proxy", operation.Token).ConfigureAwait(false));
        await service.SendAsync(new() { ["Command"] = "Install", ["PackagePath"] = path, ["ClientOptions"] = new PlistDictionary { ["CFBundleIdentifier"] = bundleId } }, operation.Token).ConfigureAwait(false);
        while (true)
        {
            // The device checks the signature over the internet, which can take a while.
            var answer = await service.ReceiveAsync(TimeSpan.FromMinutes(5), operation.Token).ConfigureAwait(false);
            if (answer.Text("Error") is { } error) throw new UserException(Describe(error, answer.Text("ErrorDescription")));
            if (answer.Number("PercentComplete") is { } percent) operation.Report(percent, 100);
            if (answer.Text("Status") == "Complete") return;
        }
    }

    private static string Describe(string error, string? details) => error switch
    {
        "ApplicationVerificationFailed" or "InvalidSignature" when details?.Contains("maximum number", StringComparison.OrdinalIgnoreCase) == true || details?.Contains("0xe8008021", StringComparison.OrdinalIgnoreCase) == true
            => T("The device has reached the limit of three apps from a free Apple Account. Delete one of them and try again."),
        "ApplicationVerificationFailed" or "InvalidSignature" => Sentences(T("The device does not accept the signature of the app."), details ?? ""),
        "DeviceOSVersionTooLow" => T("The app needs iOS 17 or newer."),
        "InsufficientStorage" or "NotEnoughSpace" => T("The device does not have enough free space."),
        "MismatchedApplicationIdentifierEntitlement" => T("The app was installed with another Apple Account before. Delete it on the device first. Its settings are lost then."),
        _ => Sentences(T($"The device could not install the app: {error}."), details ?? ""),
    };
}

/// <summary>The file service of a device. It only reaches the folder for transfers.</summary>
internal sealed class DeviceFiles(Stream stream) : IDisposable
{
    /// <summary>One block fits into one packet of the service for USB devices. Larger ones need empty packets, which some USB connections lose, for example the one of WSL.</summary>
    private const int BlockSize = 32 << 10;

    private const int HeaderSize = 40;
    private const int Status = 1, Delete = 8, MakeFolder = 9, OpenFile = 0x0D, FileOpened = 0x0E, WriteFile = 0x10, CloseFile = 0x14;
    private long number;

    public Task CreateFolderAsync(string path, CancellationToken token) => AskAsync(MakeFolder, Encoding.UTF8.GetBytes(path + "\0"), default, token);

    /// <summary>Removes a file. The device deletes old ones itself some time, so a failure does no harm.</summary>
    public async Task TryDeleteAsync(string path)
    {
        try { await AskAsync(Delete, Encoding.UTF8.GetBytes(path + "\0"), default, CancellationToken.None).ConfigureAwait(false); }
        catch (Exception ex) when (ex is UserException or IOException or InvalidDataException or TimeoutException or ObjectDisposedException) { AppLog.Info($"{path} is not on the device any more: {ex.Message}"); }
    }

    public async Task UploadAsync(string file, string target, Operation operation, string status)
    {
        const long CreateNew = 3;
        byte[] name = Encoding.UTF8.GetBytes(target + "\0"), request = new byte[8 + name.Length];
        BinaryPrimitives.WriteInt64LittleEndian(request, CreateNew);
        name.CopyTo(request, 8);
        byte[] handle = (await AskAsync(OpenFile, request, default, operation.Token).ConfigureAwait(false))[..8];

        await using var source = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.Read, 1, FileOptions.Asynchronous | FileOptions.SequentialScan);
        byte[] buffer = new byte[BlockSize];
        long done = 0;
        operation.Report(0, source.Length, status);
        for (int read; (read = await source.ReadAtLeastAsync(buffer, buffer.Length, throwOnEndOfStream: false, operation.Token).ConfigureAwait(false)) > 0;)
        {
            await AskAsync(WriteFile, handle, buffer.AsMemory(0, read), operation.Token).ConfigureAwait(false);
            operation.Report(done += read, source.Length);
        }
        await AskAsync(CloseFile, handle, default, operation.Token).ConfigureAwait(false);
    }

    private async Task<byte[]> AskAsync(long command, byte[] arguments, ReadOnlyMemory<byte> data, CancellationToken token)
    {
        byte[] packet = new byte[HeaderSize + arguments.Length];
        "CFA6LPAA"u8.CopyTo(packet);
        BinaryPrimitives.WriteInt64LittleEndian(packet.AsSpan(8), packet.Length + data.Length);
        BinaryPrimitives.WriteInt64LittleEndian(packet.AsSpan(16), packet.Length);
        BinaryPrimitives.WriteInt64LittleEndian(packet.AsSpan(24), number++);
        BinaryPrimitives.WriteInt64LittleEndian(packet.AsSpan(32), command);
        arguments.CopyTo(packet, HeaderSize);

        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(60));
        try
        {
            await stream.WriteAsync(packet, timeout.Token).ConfigureAwait(false);
            if (data.Length > 0) await stream.WriteAsync(data, timeout.Token).ConfigureAwait(false);
            await stream.FlushAsync(timeout.Token).ConfigureAwait(false);
            byte[] header = new byte[HeaderSize];
            await stream.ReadExactlyAsync(header, timeout.Token).ConfigureAwait(false);
            long size = BinaryPrimitives.ReadInt64LittleEndian(header.AsSpan(8)) - HeaderSize, kind = BinaryPrimitives.ReadInt64LittleEndian(header.AsSpan(32));
            if (size is < 8 or > BlockSize || kind is not (Status or FileOpened)) throw new InvalidDataException(T("The answer has an unknown format."));
            byte[] answer = new byte[size];
            await stream.ReadExactlyAsync(answer, timeout.Token).ConfigureAwait(false);
            if (kind == Status && BinaryPrimitives.ReadInt64LittleEndian(answer) is var code and not 0) throw new UserException(code switch
            {
                18 => T("The device does not have enough free space."),
                _ => T($"The device could not take the file. Error {code}."),
            });
            return answer;
        }
        catch (OperationCanceledException) when (!token.IsCancellationRequested) { throw new TimeoutException(); }
        catch (Exception ex) when (ex is EndOfStreamException or IOException) { throw new UserException(T("The connection to the device has ended. Connect the cable again and try once more."), ex); }
    }

    public void Dispose() => stream.Dispose();
}
