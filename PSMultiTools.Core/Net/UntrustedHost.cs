using System.Collections.Concurrent;
using System.Net.Security;
using System.Security.Cryptography;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Downloads;

namespace PSMultiTools.Core.Net;

/// <summary>
/// One server with a certificate that the system does not trust, for example because it has expired. The user has to agree to exactly this certificate first.
/// All other servers and certificates, also after a redirection, are checked as usual.
/// </summary>
/// <param name="Host">Name of the server.</param>
/// <param name="Fingerprint">SHA-256 value of its certificate.</param>
public sealed record UntrustedHost(string Host, string Fingerprint)
{
    private static readonly ConcurrentDictionary<UntrustedHost, HttpClient> Clients = new();

    /// <summary>A client that accepts this certificate from this server. It is kept, so it must not be disposed.</summary>
    public HttpClient Client => Clients.GetOrAdd(this, known => CreateClient(host => host == known));

    /// <summary>Looks for a server with an untrusted certificate behind an address. The connection ends before anything is sent to this server.</summary>
    /// <returns>Null when all certificates are fine. The download itself reports other problems.</returns>
    public static async Task<UntrustedHost?> FindAsync(Uri address, CancellationToken token = default)
    {
        UntrustedHost? found = null;
        using var client = CreateClient(host => { found = host; return false; });
        try { await new FileDownload(client).ProbeAsync(address, token).ConfigureAwait(false); }
        catch (Exception ex) when (ex is HttpRequestException or UserException or IOException or OperationCanceledException) { token.ThrowIfCancellationRequested(); }
        return found;
    }

    /// <param name="accept">Decides about certificates that the system refuses.</param>
    private static HttpClient CreateClient(Predicate<UntrustedHost> accept)
    {
        var handler = new SocketsHttpHandler { ConnectTimeout = TimeSpan.FromSeconds(15), PooledConnectionLifetime = TimeSpan.FromMinutes(5) };
        handler.SslOptions.RemoteCertificateValidationCallback = (sender, certificate, _, errors) => errors == SslPolicyErrors.None
            || (sender is SslStream stream && certificate is not null && accept(new UntrustedHost(stream.TargetHostName.ToLowerInvariant(), certificate.GetCertHashString(HashAlgorithmName.SHA256))));
        return new HttpClient(handler) { Timeout = Timeout.InfiniteTimeSpan };
    }
}
