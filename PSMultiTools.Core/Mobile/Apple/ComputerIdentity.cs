using System.Globalization;
using System.Net.WebSockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Net;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>The registration of this computer at Apple.</summary>
/// <param name="Identifier">16 random bytes that stand for this computer.</param>
/// <param name="Data">The answer of Apple. Only the server that has asked for it understands it.</param>
/// <param name="Server">Address of that server.</param>
public sealed record ComputerRegistration(byte[] Identifier, byte[] Data, string Server);

/// <summary>
/// Apple only lets a computer sign in that identifies itself with codes like a Mac. Volunteers of the SideStore community run servers that calculate these codes for programs on other systems. They get
/// a random number that stands for this computer, but never the account, the password or the app.
/// </summary>
/// <param name="registration">From an earlier use. Apple remembers this computer by it and does not ask for the second factor every time.</param>
public sealed class ComputerIdentity(ComputerRegistration? registration = null)
{
    /// <summary>What this computer calls itself. Apple refuses names of other programs.</summary>
    internal const string ClientInfo = "<MacBookPro17,1> <Mac OS X;27.2.1;26B131> <com.apple.AuthKit/1 (com.apple.akd/1.0)>", UserAgent = "akd/1.0 CFNetwork/3896.200.61 Darwin/27.2.0";

    /// <summary>A serial number that no computer has.</summary>
    private const string SerialNumber = "C02000000000";

    private const string LookupAddress = "https://gsa.apple.com/grandslam/GsService2/lookup";
    private static readonly string[] Servers = ["https://ani.iloader.app", "https://mac-ani.jkcoxson.com", "https://new.ani.sidestore.io", "https://ani.sidestore.io", "https://ani3.stikstore.app"];

    /// <summary>The codes are only valid for a short time.</summary>
    private static readonly TimeSpan Lifetime = TimeSpan.FromSeconds(45);

    private Dictionary<string, string>? codes;
    private DateTime madeAt;
    private string? refusedServer;

    public ComputerRegistration? Registration => registration;

    /// <summary>Forgets the registration, because Apple does not accept it. The next one comes from another server.</summary>
    internal void Reset() => (refusedServer, registration, codes) = (registration?.Server, null, null);

    /// <summary>The codes and values that belong to every request to Apple.</summary>
    internal async Task<IReadOnlyDictionary<string, string>> GetHeadersAsync(HttpClient apple, CancellationToken token)
    {
        if (codes is not null && DateTime.UtcNow - madeAt < Lifetime) return WithTime(codes);
        if (AppleServer.HandlerForTest is not null) return WithTime(NamesOf(new byte[16]));
        Exception? last = null;
        // The known server comes twice, because a new registration ends the sign-in of the user.
        string[] order = registration is { Server: var known } ? [known, known, .. Servers] : [.. Servers.OrderBy(s => s == refusedServer)];
        foreach (string server in order)
        {
            try
            {
                var current = registration?.Server == server ? registration : await RegisterAsync(server, apple, token).ConfigureAwait(false);
                codes = await GetCodesAsync(current, token).ConfigureAwait(false);
                (registration, madeAt) = (current, DateTime.UtcNow);
                return WithTime(codes);
            }
            catch (Exception ex) when (!token.IsCancellationRequested && ex is HttpRequestException or OperationCanceledException or WebSocketException or JsonException or FormatException or InvalidDataException or UserException)
            {
                AppLog.Error($"{server} cannot identify this computer", ex);
                last = ex;
                if (registration?.Server == server) await Task.Delay(1000, token).ConfigureAwait(false);
            }
        }
        throw new UserException(T("None of the servers that identify this computer for Apple is available at the moment. Check the internet connection and try again later."), last);
    }

    private static Dictionary<string, string> WithTime(Dictionary<string, string> codes) => new(codes)
    {
        ["X-Apple-I-Client-Time"] = DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture), ["X-Apple-I-TimeZone"] = "UTC", ["X-Apple-Locale"] = "en_US",
    };

    /// <summary>The names under which Apple knows a random identifier.</summary>
    private static Dictionary<string, string> NamesOf(byte[] identifier) => new()
    {
        ["X-Apple-I-MD-LU"] = Convert.ToHexString(SHA256.HashData(identifier)), ["X-Mme-Device-Id"] = new Guid(identifier, bigEndian: true).ToString().ToUpperInvariant(), ["X-Apple-I-SRL-NO"] = SerialNumber,
    };

    private static string TextOf(JsonDocument json, string name) => json.RootElement.TryGetProperty(name, out var value) ? value.ToString() : "";

    private static HttpRequestException Refused(JsonDocument answer) => new($"The server has refused the request: {TextOf(answer, "result")} {TextOf(answer, "message")}");

    private static byte[] ToJson(Dictionary<string, string> values)
    {
        using var stream = new MemoryStream();
        using (var json = new Utf8JsonWriter(stream))
        {
            json.WriteStartObject();
            foreach (var (key, value) in values) json.WriteString(key, value);
            json.WriteEndObject();
        }
        return stream.ToArray();
    }

    private static async Task<Dictionary<string, string>> GetCodesAsync(ComputerRegistration registration, CancellationToken token)
    {
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(20));
        using var content = new ByteArrayContent(ToJson(new() { ["identifier"] = Convert.ToBase64String(registration.Identifier), ["adi_pb"] = Convert.ToBase64String(registration.Data) }));
        content.Headers.ContentType = new("application/json");
        using var response = await Http.Web.PostAsync(registration.Server + "/v3/get_headers", content, timeout.Token).ConfigureAwait(false);
        response.EnsureSuccessStatusCode();
        using var answer = JsonDocument.Parse(await response.Content.ReadAsStringAsync(timeout.Token).ConfigureAwait(false));
        if (TextOf(answer, "result") != "Headers") throw Refused(answer);
        var result = NamesOf(registration.Identifier);
        foreach (string name in new[] { "X-Apple-I-MD", "X-Apple-I-MD-M", "X-Apple-I-MD-RINFO" }) result[name] = TextOf(answer, name);
        return result;
    }

    /// <summary>Registers this computer at Apple. The server and Apple exchange a few values, and this program carries them between the two.</summary>
    private static async Task<ComputerRegistration> RegisterAsync(string server, HttpClient apple, CancellationToken token)
    {
        byte[] identifier = RandomNumberGenerator.GetBytes(16);
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(token);
        timeout.CancelAfter(TimeSpan.FromSeconds(40));
        var addresses = await AskAppleAsync(apple, HttpMethod.Get, LookupAddress, identifier, null, "urls", timeout.Token).ConfigureAwait(false);
        using var socket = new ClientWebSocket();
        await socket.ConnectAsync(new Uri(server.Replace("https://", "wss://", StringComparison.Ordinal) + "/v3/provisioning_session"), timeout.Token).ConfigureAwait(false);
        while (true)
        {
            using var message = await ReceiveAsync(socket, timeout.Token).ConfigureAwait(false);
            switch (TextOf(message, "result"))
            {
                case "GiveIdentifier":
                    await SendAsync(socket, new() { ["identifier"] = Convert.ToBase64String(identifier) }, timeout.Token).ConfigureAwait(false);
                    break;
                case "GiveStartProvisioningData":
                    var first = await AskAppleAsync(apple, HttpMethod.Post, Required(addresses, "midStartProvisioning"), identifier, [], "Response", timeout.Token).ConfigureAwait(false);
                    await SendAsync(socket, new() { ["spim"] = Required(first, "spim") }, timeout.Token).ConfigureAwait(false);
                    break;
                case "GiveEndProvisioningData":
                    var second = await AskAppleAsync(apple, HttpMethod.Post, Required(addresses, "midFinishProvisioning"), identifier, new() { ["cpim"] = TextOf(message, "cpim") }, "Response", timeout.Token).ConfigureAwait(false);
                    await SendAsync(socket, new() { ["ptm"] = Required(second, "ptm"), ["tk"] = Required(second, "tk") }, timeout.Token).ConfigureAwait(false);
                    break;
                case "ProvisioningSuccess": return new ComputerRegistration(identifier, Convert.FromBase64String(TextOf(message, "adi_pb")), server);
                default: throw Refused(message);
            }
        }
    }

    private static string Required(PlistDictionary values, string name) => values.Text(name) ?? throw new InvalidDataException($"Apple has not sent {name}.");

    /// <param name="part">The part of the answer with the values.</param>
    private static async Task<PlistDictionary> AskAppleAsync(HttpClient apple, HttpMethod method, string address, byte[] identifier, PlistDictionary? values, string part, CancellationToken token)
    {
        var headers = NamesOf(identifier);
        foreach (var (name, value) in AppleServer.About) headers[name] = value;
        (headers["Accept"], headers["User-Agent"]) = ("*/*", UserAgent);
        byte[]? body = values is null ? null : PropertyList.Write(new() { ["Header"] = new PlistDictionary(), ["Request"] = values });
        using var response = await AppleServer.SendAsync(apple, method, address, headers, body, AppleServer.PlistType, token).ConfigureAwait(false);
        response.EnsureSuccessStatusCode();
        return PropertyList.ReadDictionary(await response.Content.ReadAsByteArrayAsync(token).ConfigureAwait(false)).Dictionary(part) ?? throw new InvalidDataException($"Apple has not sent {part}.");
    }

    private static Task SendAsync(ClientWebSocket socket, Dictionary<string, string> values, CancellationToken token) => socket.SendAsync(ToJson(values), WebSocketMessageType.Text, endOfMessage: true, token);

    private static async Task<JsonDocument> ReceiveAsync(ClientWebSocket socket, CancellationToken token)
    {
        using var message = new MemoryStream();
        byte[] buffer = new byte[16 << 10];
        while (true)
        {
            var part = await socket.ReceiveAsync(buffer, token).ConfigureAwait(false);
            if (part.MessageType == WebSocketMessageType.Close) throw new WebSocketException(WebSocketError.ConnectionClosedPrematurely);
            message.Write(buffer, 0, part.Count);
            if (part.EndOfMessage) return JsonDocument.Parse(Encoding.UTF8.GetString(message.ToArray()));
        }
    }
}
