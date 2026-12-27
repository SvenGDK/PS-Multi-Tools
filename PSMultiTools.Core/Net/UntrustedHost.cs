using System.Collections.Concurrent;
using System.Net.Security;
using System.Security.Authentication;

namespace PSMultiTools.Core.Net;

/// <summary>
/// For downloads from one server whose certificate the system does not trust. The user has to agree for this server first.
/// All other servers, also after a redirection, are checked as usual.
/// </summary>
public static class UntrustedHost
{
    private static readonly ConcurrentDictionary<string, HttpClient> Clients = new(StringComparer.OrdinalIgnoreCase);

    /// <summary>True when a request failed because of the certificate of the server.</summary>
    public static bool IsCertificateProblem(Exception error)
    {
        for (var current = error; current is not null; current = current.InnerException)
            if (current is AuthenticationException || current is HttpRequestException { HttpRequestError: HttpRequestError.SecureConnectionError }) return true;
        return false;
    }

    /// <summary>A client that accepts any certificate from <paramref name="host"/> and only from there. It is kept, so it must not be disposed.</summary>
    public static HttpClient ClientFor(string host) => Clients.GetOrAdd(host, Create);

    private static HttpClient Create(string host)
    {
        var handler = new SocketsHttpHandler { ConnectTimeout = TimeSpan.FromSeconds(15), PooledConnectionLifetime = TimeSpan.FromMinutes(5) };
        handler.SslOptions.RemoteCertificateValidationCallback = (sender, _, _, errors)
            => errors == SslPolicyErrors.None || (sender is SslStream stream && stream.TargetHostName.Equals(host, StringComparison.OrdinalIgnoreCase));
        return new HttpClient(handler) { Timeout = Timeout.InfiniteTimeSpan };
    }
}
