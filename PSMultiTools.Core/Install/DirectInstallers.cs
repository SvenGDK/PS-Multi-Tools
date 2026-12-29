using System.Globalization;
using System.Net.Http.Headers;
using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Install;

/// <summary>Direct Package Installer V2 of etaHEN: a web form.</summary>
public sealed class EtaHenInstaller(string host, int port) : PackageInstaller
{
    private const string Boundary = "----DirectPackageInstallerBoundary";

    public override async Task<IInstallTask?> InstallAsync(InstallRequest request, Operation operation)
    {
        operation.Begin(T("Asking the console to install the package"));
        using var content = new ByteArrayContent(FormBody(request.Address));
        content.Headers.ContentType = MediaTypeHeaderValue.Parse($"multipart/form-data; boundary=\"{Boundary}\"");
        string answer;
        try { answer = await ConsoleRequest.SendAsync(HttpMethod.Post, host, port, "/upload", content, AnswerTime, operation.Token).ConfigureAwait(false); }
        catch (TimeoutException ex) { throw new UserException(T("etaHEN did not answer in time. Look at the download list of the console."), ex); }
        catch (HttpRequestException ex) { throw new UserException(T($"No connection to {host}:{port}. Turn on the Direct Package Installer V2 in the etaHEN toolbox under Services."), ex); }
        operation.Log($"etaHEN: {answer}");
        if (answer.Contains("SUCCESS:", StringComparison.Ordinal)) return null;
        throw new UserException(answer.Length > 0 ? T($"The console did not install the package. etaHEN: {ServiceAnswer.Shorten(answer)}") : T("The console did not install the package and gave no reason."));
    }

    /// <summary>etaHEN takes the address from the field "url", the empty field "file" belongs to its form.</summary>
    internal static byte[] FormBody(Uri package) => Encoding.UTF8.GetBytes(
        $"--{Boundary}\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\"; filename*=utf-8''%22%22\r\n\r\n\r\n"
        + $"--{Boundary}\r\nContent-Disposition: form-data; name=\"url\"\r\n\r\n{package.AbsoluteUri}\r\n--{Boundary}--\r\n");
}

/// <summary>Direct Package Installer of etaHEN, version 1: a JSON message of at most 1024 bytes.</summary>
public sealed class EtaHenMessageInstaller(string host, int port) : PackageInstaller
{
    public override async Task<IInstallTask?> InstallAsync(InstallRequest request, Operation operation)
    {
        operation.Begin(T("Asking the console to install the package"));
        byte[] message = Encoding.UTF8.GetBytes($"{{\"url\":{ConsoleRequest.Quote(request.Address.AbsoluteUri)}}}");
        if (message.Length > 1000) throw new UserException(T("The address is too long for version 1 of the installer. Use version 2."));
        string answer = await ConsoleRequest.ExchangeAsync(host, port, message, AnswerTime, text => text.Contains('}'),
            ex => new UserException(T($"No connection to {host}:{port}. Turn on the Direct Package Installer in the etaHEN toolbox under Services."), ex), operation).ConfigureAwait(false);
        operation.Log($"etaHEN: {answer}");
        // {"res":"0"} or {"res":0}
        return ConsoleRequest.ReadObject(answer)?.Number("res") switch
        {
            0 => null,
            { } code => throw InstallErrors.Failure(unchecked((int)code)),
            null => throw new UserException(answer.Length > 0 ? T($"etaHEN sent an unknown answer: {ServiceAnswer.Shorten(answer)}") : T("etaHEN closed the connection without an answer. Look at the messages on the console.")),
        };
    }
}

/// <summary>The package installer of ezRemote: the address as text, the answer is a number.</summary>
public sealed partial class EzRemoteInstaller(string host, int port) : PackageInstaller
{
    public override async Task<IInstallTask?> InstallAsync(InstallRequest request, Operation operation)
    {
        operation.Begin(T("Asking the console to install the package"));
        string answer = await ConsoleRequest.ExchangeAsync(host, port, Encoding.UTF8.GetBytes(request.Address.AbsoluteUri), AnswerTime, _ => false,
            ex => new UserException(T($"No connection to {host}:{port}. Start the package installer of ezRemote on the PS5."), ex), operation).ConfigureAwait(false);
        operation.Log($"ezRemote: {answer}");
        if (!long.TryParse(Number().Match(answer).Value, NumberStyles.AllowLeadingSign, CultureInfo.InvariantCulture, out long code))
            throw new UserException(answer.Length > 0 ? T($"The console sent an unknown answer: {ServiceAnswer.Shorten(answer)}") : T("The console closed the connection without an answer. Look at its messages."));
        return code == 0 ? null : throw InstallErrors.Failure(unchecked((int)code));
    }

    [GeneratedRegex(@"-?\d+")]
    private static partial Regex Number();
}

/// <summary>The receiver of the project pkg-sender, a payload for the PS5.</summary>
public sealed class ReceiverInstaller(string host, int port) : PackageInstaller
{
    private const int Running = -998, NothingYet = -999;

    public override async Task<IInstallTask?> InstallAsync(InstallRequest request, Operation operation)
    {
        operation.Begin(T("Asking the console to install the package"));
        string address = ConsoleRequest.Quote(request.Address.AbsoluteUri.Replace("%", "%25", StringComparison.Ordinal));
        string name = ConsoleRequest.Quote(request.Name.Length > 100 ? request.Name[..100] : request.Name);
        string icon = request.IconAddress is { } picture ? $",\"icon_url\":{ConsoleRequest.Quote(picture.AbsoluteUri)}" : "";
        string answer;
        try { answer = await ConsoleRequest.PostJsonAsync(host, port, "/api/install", $"{{\"type\":\"direct\",\"packages\":[{address}],\"name\":{name}{icon}}}", AnswerTime, operation.Token).ConfigureAwait(false); }
        catch (TimeoutException ex) { throw new UserException(T("The receiver on the PS5 did not answer in time. Look at the messages on the console."), ex); }
        catch (HttpRequestException ex) { throw new UserException(T($"No connection to {host}:{port}. Start pkg-receiver.elf on the PS5."), ex); }
        operation.Log($"pkg-sender: {answer}");
        ServiceAnswer.Check(answer);
        await CheckResultAsync(operation).ConfigureAwait(false);
        return null;
    }

    /// <summary>The receiver accepts the job first and starts the installation afterwards. Its result follows within a few seconds.</summary>
    private async Task CheckResultAsync(Operation operation)
    {
        for (int i = 0; i < 20; i++)
        {
            await Task.Delay(500, operation.Token).ConfigureAwait(false);
            long? code;
            try { code = ConsoleRequest.ReadObject(await ConsoleRequest.SendAsync(HttpMethod.Get, host, port, "/api/version", null, TimeSpan.FromSeconds(5), operation.Token).ConfigureAwait(false))?.Number("last_install_rc"); }
            catch (Exception ex) when (ex is TimeoutException or HttpRequestException) { return; }
            // Older versions do not report a result.
            if (code is null or 0) return;
            if (code is not Running and not NothingYet) throw InstallErrors.Failure(unchecked((int)code.Value));
        }
    }
}
