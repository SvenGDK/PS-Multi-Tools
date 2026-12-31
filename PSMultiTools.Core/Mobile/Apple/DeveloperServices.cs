using System.Net;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>A team of the user. Everybody has a personal one, members of the paid program have more.</summary>
/// <param name="IsFree">True for the personal team of a free account. Its apps work for seven days.</param>
public sealed record DeveloperTeam(string Id, string Name, bool IsFree);

/// <summary>A certificate for apps in development.</summary>
/// <param name="Computer">Name of the computer or program that has requested it.</param>
public sealed record DeveloperCertificate(string Serial, string Name, string Computer, byte[]? Content);

/// <summary>An error of the services with its number.</summary>
public sealed class DeveloperServiceException(long code, string message) : Exception(message)
{
    /// <summary>The sign-in is not valid any more.</summary>
    public bool IsSignedOut => code is 1100;

    /// <summary>The team has as many certificates as Apple allows.</summary>
    public bool HasTooManyCertificates => code is 7460;

    public long Code => code;
}

/// <summary>The services of Apple that make certificates and profiles for apps in development. Xcode uses the same ones.</summary>
public sealed class DeveloperServices(AppleSession session, ComputerIdentity computer) : IDisposable
{
    private const string Address = "https://developerservices2.apple.com/services/QH65B2/";
    private readonly HttpClient apple = AppleServer.CreateClient();

    public async Task<IReadOnlyList<DeveloperTeam>> GetTeamsAsync(CancellationToken token)
    {
        var answer = await AskAsync("listTeams", [], token).ConfigureAwait(false);
        return [.. answer.List("teams").OfType<PlistDictionary>().Where(t => t.Text("teamId") is not null).Select(t => new DeveloperTeam(t.Text("teamId")!, t.Text("name") ?? "", t.Flag("xcodeFreeOnly")))];
    }

    /// <summary>Adds a device to the team, unless it is there already.</summary>
    public async Task AddDeviceAsync(DeveloperTeam team, string udid, string name, CancellationToken token)
    {
        var known = await AskAsync("ios/listDevices", new() { ["teamId"] = team.Id }, token).ConfigureAwait(false);
        if (known.List("devices").OfType<PlistDictionary>().Any(d => string.Equals(d.Text("deviceNumber"), udid, StringComparison.OrdinalIgnoreCase))) return;
        await AskAsync("ios/addDevice", new() { ["teamId"] = team.Id, ["name"] = SimpleName(name), ["deviceNumber"] = udid }, token).ConfigureAwait(false);
    }

    /// <summary>Apple only takes plain letters, digits and spaces as name.</summary>
    internal static string SimpleName(string name)
    {
        string plain = string.Concat(name.Normalize(NormalizationForm.FormKD).Where(c => char.IsAsciiLetterOrDigit(c) || c == ' ')).Trim();
        return plain.Length switch { 0 => "Device", > 50 => plain[..50], _ => plain };
    }

    public async Task<IReadOnlyList<DeveloperCertificate>> GetCertificatesAsync(DeveloperTeam team, CancellationToken token)
    {
        var answer = await AskAsync("ios/listAllDevelopmentCerts", new() { ["teamId"] = team.Id }, token).ConfigureAwait(false);
        return [.. answer.List("certificates").OfType<PlistDictionary>().Where(c => c.Text("serialNumber") is not null)
            .Select(c => new DeveloperCertificate(c.Text("serialNumber")!, c.Text("name") ?? "", c.Text("machineName") ?? "", c.Data("certContent")))];
    }

    /// <summary>Requests a certificate for a key of this computer. Apple only gets the public part of the key.</summary>
    public async Task<DeveloperCertificate> RequestCertificateAsync(DeveloperTeam team, RSA key, CancellationToken token)
    {
        var request = new CertificateRequest(new X500DistinguishedName("CN=PS Multi Tools, O=PS Multi Tools, C=US"), key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        var answer = await AskAsync("ios/submitDevelopmentCSR", new()
        {
            ["teamId"] = team.Id, ["csrContent"] = request.CreateSigningRequestPem(), ["machineId"] = Guid.NewGuid().ToString().ToUpperInvariant(), ["machineName"] = "PS Multi Tools",
        }, token).ConfigureAwait(false);
        string serial = answer.Dictionary("certRequest")?.Text("serialNum") ?? "";
        byte[] own = key.ExportRSAPublicKey();
        for (int attempt = 0; attempt < 5; attempt++)
        {
            foreach (var certificate in await GetCertificatesAsync(team, token).ConfigureAwait(false))
                if (certificate.Content is { } content && (certificate.Serial == serial || BelongsTo(content, own))) return certificate;
            await Task.Delay(1500, token).ConfigureAwait(false);
        }
        throw new UserException(T("Apple has not sent the certificate. Try again."));
    }

    internal static bool BelongsTo(byte[] certificate, byte[] publicKey)
    {
        using var parsed = X509CertificateLoader.LoadCertificate(certificate);
        return parsed.GetPublicKey().AsSpan().SequenceEqual(publicKey);
    }

    public Task RevokeCertificateAsync(DeveloperTeam team, DeveloperCertificate certificate, CancellationToken token)
        => AskAsync("ios/revokeDevelopmentCert", new() { ["teamId"] = team.Id, ["serialNumber"] = certificate.Serial }, token);

    /// <summary>The number of the app at Apple. Registers the app when the team does not know it yet.</summary>
    public async Task<string> GetAppAsync(DeveloperTeam team, string bundleId, string name, CancellationToken token)
        => await FindAppAsync(team, bundleId, token).ConfigureAwait(false)
            ?? (await AskAsync("ios/addAppId", new() { ["teamId"] = team.Id, ["name"] = name, ["identifier"] = bundleId }, token).ConfigureAwait(false)).Dictionary("appId")?.Text("appIdId")
            ?? throw new InvalidDataException(T("The answer has an unknown format."));

    private async Task<string?> FindAppAsync(DeveloperTeam team, string bundleId, CancellationToken token)
    {
        var known = await AskAsync("ios/listAppIds", new() { ["teamId"] = team.Id }, token).ConfigureAwait(false);
        return known.List("appIds").OfType<PlistDictionary>().FirstOrDefault(a => a.Text("identifier") == bundleId)?.Text("appIdId");
    }

    /// <summary>Deletes the app from the team, if it is there.</summary>
    public async Task DeleteAppAsync(DeveloperTeam team, string bundleId, CancellationToken token)
    {
        if (await FindAppAsync(team, bundleId, token).ConfigureAwait(false) is { } number) await AskAsync("ios/deleteAppId", new() { ["teamId"] = team.Id, ["appIdId"] = number }, token).ConfigureAwait(false);
    }

    /// <summary>The profile that allows the app to run on the devices of the team.</summary>
    public async Task<byte[]> GetProfileAsync(DeveloperTeam team, string appNumber, CancellationToken token)
    {
        var answer = await AskAsync("ios/downloadTeamProvisioningProfile", new() { ["teamId"] = team.Id, ["appIdId"] = appNumber }, token).ConfigureAwait(false);
        return answer.Dictionary("provisioningProfile")?.Data("encodedProfile") ?? throw new InvalidDataException(T("The answer has an unknown format."));
    }

    private async Task<PlistDictionary> AskAsync(string action, PlistDictionary values, CancellationToken token)
    {
        values["clientId"] = "XABBG36SBA";
        values["protocolVersion"] = "QH65B2";
        values["requestId"] = Guid.NewGuid().ToString().ToUpperInvariant();
        values["userLocale"] = new List<object> { "en_US" };
        using var request = new HttpRequestMessage(HttpMethod.Post, $"{Address}{action}.action?clientId=XABBG36SBA") { Content = new ByteArrayContent(PropertyList.Write(values)) };
        request.Content.Headers.ContentType = new(AppleServer.PlistType);
        var headers = new Dictionary<string, string>(AppleServer.About)
        {
            ["Accept"] = AppleServer.PlistType, ["Accept-Language"] = "en-us", ["User-Agent"] = "Xcode", ["X-Apple-I-Identity-Id"] = session.AccountId, ["X-Apple-GS-Token"] = session.Token, ["X-Apple-I-Locale"] = "en_US",
        };
        foreach (var (name, value) in await computer.GetHeadersAsync(apple, token).ConfigureAwait(false)) headers[name] = value;
        foreach (var (name, value) in headers) request.Headers.TryAddWithoutValidation(name, value);
        var answer = await SendAsync(request, token).ConfigureAwait(false);
        if (answer.Number("resultCode") is { } code and not 0) throw new DeveloperServiceException(code, answer.Text("userString") ?? answer.Text("resultString") ?? "");
        return answer;
    }

    private async Task<PlistDictionary> SendAsync(HttpRequestMessage request, CancellationToken token)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(60));
        try
        {
            using var response = await (AppleServer.HandlerForTest is null ? Http.Web : apple).SendAsync(request, timeout.Token).ConfigureAwait(false);
            if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden) throw new DeveloperServiceException(1100, response.ReasonPhrase ?? "");
            response.EnsureSuccessStatusCode();
            return PropertyList.ReadDictionary(await response.Content.ReadAsByteArrayAsync(timeout.Token).ConfigureAwait(false));
        }
        catch (OperationCanceledException ex) when (!token.IsCancellationRequested) { throw new TimeoutException(null, ex); }
    }

    public void Dispose() => apple.Dispose();
}
