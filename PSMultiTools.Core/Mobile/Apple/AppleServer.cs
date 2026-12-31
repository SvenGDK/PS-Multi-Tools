using System.Net;
using System.Net.Security;
using System.Security.Cryptography.X509Certificates;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>Requests to the server of Apple that signs users in.</summary>
internal static class AppleServer
{
    public const string PlistType = "text/x-xml-plist", DeveloperServices = "com.apple.gs.xcode.auth";

    /// <summary>What every request says about this computer. The services for developers expect Xcode.</summary>
    public static IReadOnlyDictionary<string, string> About { get; } = new Dictionary<string, string>
    {
        ["X-MMe-Client-Info"] = ComputerIdentity.ClientInfo, ["X-Apple-Client-App-Name"] = "Xcode", ["X-Apple-I-Client-Bundle-Id"] = "com.apple.dt.Xcode", ["X-Apple-App-Info"] = DeveloperServices,
        ["X-Xcode-Version"] = "27.0 (27A5218g)",
    };

    /// <summary>Answers in the place of the servers, for tests.</summary>
    internal static HttpMessageHandler? HandlerForTest { get; set; }

    /// <summary>The certificate of this server has the root of Apple itself, which only the systems of Apple know. So this client accepts this root and no other one.</summary>
    public static HttpClient CreateClient()
    {
        if (HandlerForTest is { } handler) return new HttpClient(handler, disposeHandler: false);
        var policy = new X509ChainPolicy { TrustMode = X509ChainTrustMode.CustomRootTrust, RevocationMode = X509RevocationMode.NoCheck };
        policy.CustomTrustStore.Add(AppleCertificates.Root);
        return new HttpClient(new SocketsHttpHandler
        {
            ConnectTimeout = TimeSpan.FromSeconds(15), UseCookies = false, SslOptions = new SslClientAuthenticationOptions { CertificateChainPolicy = policy },
            // The server refuses the third request of a connection.
            PooledConnectionLifetime = TimeSpan.Zero,
        })
        { Timeout = TimeSpan.FromSeconds(40) };
    }

    /// <summary>Sends a request. The server is often busy for a moment, so it asks a few times.</summary>
    public static async Task<HttpResponseMessage> SendAsync(HttpClient client, HttpMethod method, string address, IReadOnlyDictionary<string, string> headers, byte[]? body, string type, CancellationToken token)
    {
        for (int attempt = 0; ; attempt++)
        {
            using var request = new HttpRequestMessage(method, address);
            foreach (var (name, value) in headers) request.Headers.TryAddWithoutValidation(name, value);
            request.Headers.ConnectionClose = true;
            if (body is not null) request.Content = new ByteArrayContent(body) { Headers = { ContentType = new(type) } };
            HttpResponseMessage response;
            try { response = await client.SendAsync(request, token).ConfigureAwait(false); }
            catch (OperationCanceledException ex) when (!token.IsCancellationRequested) { throw new TimeoutException(null, ex); }
            if (response.StatusCode != HttpStatusCode.ServiceUnavailable || attempt >= 3) return response;
            response.Dispose();
            await Task.Delay(400 << attempt, token).ConfigureAwait(false);
        }
    }
}
