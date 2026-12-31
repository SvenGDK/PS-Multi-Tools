using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>A phone that can receive the code of the second factor.</summary>
/// <param name="Number">The number as Apple shows it, with most digits hidden.</param>
public sealed record TrustedPhone(long Id, string Number);

/// <summary>What the user has to do for the second factor.</summary>
/// <param name="SentTo">The phone that has got the code as a text message. Null when the code is on the other Apple devices of the user.</param>
/// <param name="Phones">More than one phone to choose from, after the user has asked for a text message.</param>
/// <param name="Problem">Why the last step did not work.</param>
public sealed record CodeRequest(TrustedPhone? SentTo, IReadOnlyList<TrustedPhone> Phones, string? Problem);

/// <summary>The answer of the user.</summary>
/// <param name="Code">The code. Null when the user wants a text message.</param>
/// <param name="SendTo">The phone for the text message, when there was a choice.</param>
public sealed record CodeAnswer(string? Code, TrustedPhone? SendTo = null);

/// <summary>A user who has signed in. The token opens the services for developers, the password is not part of it.</summary>
public sealed record AppleSession(string Email, string Name, string AccountId, string Token);

/// <summary>Signs in with an Apple Account.</summary>
public sealed class AppleAccount(ComputerIdentity computer) : IDisposable
{
    private const string Service = "https://gsa.apple.com/grandslam/GsService2", CodePages = "https://gsa.apple.com/auth", Json = "application/json";
    private readonly HttpClient apple = AppleServer.CreateClient();

    /// <summary>An error of the server with its number.</summary>
    private sealed class SignInException(long code, string message) : Exception(message)
    {
        public long Code => code;

        /// <summary>The account is fine, but the server does not accept the registration of this computer.</summary>
        public bool IsAboutComputer => code is -29004 or -22421 or -80045 or -80046;
    }

    /// <summary>Signs in and gets the token for the services for developers.</summary>
    /// <param name="askForCode">Asks the user for the code of the second factor. Null as answer cancels.</param>
    public async Task<AppleSession> SignInAsync(string email, string password, Func<CodeRequest, Task<CodeAnswer?>> askForCode, Operation operation)
    {
        const long CodeIsSent = 409;
        email = email.Trim().ToLowerInvariant();
        bool hasReset = false;
        try
        {
            for (int attempt = 0; attempt < 4; attempt++)
            {
                operation.Begin(T("Signing in"));
                PlistDictionary values, status;
                try { (values, status) = await ProveAsync(email, password, operation.Token).ConfigureAwait(false); }
                catch (SignInException ex) when (ex.IsAboutComputer && !hasReset)
                {
                    AppLog.Info($"Apple does not accept the registration of this computer ({ex.Code}). It gets a new one.");
                    computer.Reset();
                    hasReset = true;
                    continue;
                }
                string? step = status.Text("au");
                bool isSent = status.Number("hsc") == CodeIsSent;
                // An account without a second factor gets "repair".
                if (step == "repair" || (step is null && !isSent))
                    return new AppleSession(email, $"{values.Text("fn")} {values.Text("ln")}".Trim(), Required(values.Text("adsid")), await GetTokenAsync(values, operation.Token).ConfigureAwait(false));
                if (step is not (null or "trustedDeviceSecondaryAuth" or "secondaryAuth")) throw new UserException(T("Apple asks for one more step for this account. Sign in once at https://account.apple.com and follow the steps there. Then try again."));
                operation.Begin(T("Waiting for the code"));
                await ConfirmAsync(values, onlyPhone: step == "secondaryAuth", isSent, askForCode, operation.Token).ConfigureAwait(false);
            }
            throw new UserException(T("Apple asks for the code again and again. Try again later."));
        }
        catch (SignInException ex) { throw new UserException(Describe(ex), ex); }
        catch (HttpRequestException ex) when (ex.StatusCode is HttpStatusCode.ServiceUnavailable or HttpStatusCode.TooManyRequests) { throw new UserException(T("The server of Apple is busy. Try again in a few minutes."), ex); }
        catch (CryptographicException ex) { throw new UserException(T("The answer of Apple could not be checked. Try again."), ex); }
    }

    private static string Describe(SignInException error) => error switch
    {
        { Code: -20101 or -22406 } => T("The email address or the password is wrong."),
        { Code: -1 } => T("Apple does not know this email address, or its server has a problem. Check the address and try again."),
        { Code: -20209 } => T("Apple has locked this account. Unlock it at https://iforgot.apple.com and try again."),
        { Code: -20283 } => T("There were too many wrong attempts. Wait an hour and try again."),
        { IsAboutComputer: true } => T("Apple has not accepted this computer. Try again later."),
        _ => T($"Apple has refused the sign-in: {error.Message} ({error.Code})"),
    };

    private static string Required(string? value) => value ?? throw new InvalidDataException(T("The answer has an unknown format."));

    /// <summary>Proves that the user knows the password.</summary>
    /// <returns>The values of the account, and the status with the next step that Apple wants.</returns>
    private async Task<(PlistDictionary Values, PlistDictionary Status)> ProveAsync(string email, string password, CancellationToken token)
    {
        var proof = new SignInProof();
        var question = await AskAsync(new() { ["A2k"] = proof.PublicValue, ["ps"] = new List<object> { "s2k", "s2k_fo" }, ["u"] = email, ["o"] = "init" }, token).ConfigureAwait(false);
        byte[] salt = question.Data("s") ?? [], server = question.Data("B") ?? [];
        byte[] key = SignInProof.KeyOf(password, salt, (int)Math.Clamp(question.Number("i") ?? 0, 1, 10_000_000), question.Text("sp") ?? "s2k");
        byte[] answer = proof.Answer(email, key, salt, server);
        var result = await AskAsync(new() { ["c"] = Required(question.Text("c")), ["M1"] = answer, ["u"] = email, ["o"] = "complete" }, token).ConfigureAwait(false);
        if (!proof.Confirms(result.Data("M2") ?? [])) throw new CryptographicException();
        return (PropertyList.ReadDictionary(proof.Decrypt(result.Data("spd") ?? [])), result.Dictionary("Status") ?? []);
    }

    private async Task<PlistDictionary> AskAsync(PlistDictionary values, CancellationToken token)
    {
        var codes = await computer.GetHeadersAsync(apple, token).ConfigureAwait(false);
        var about = new PlistDictionary { ["bootstrap"] = true, ["capp"] = "Xcode", ["icscrec"] = true, ["pbe"] = false, ["prkgen"] = true, ["svct"] = "iCloud", ["loc"] = "en_US" };
        // Apple refuses the value RINFO of another computer here.
        foreach (var (name, value) in codes) if (name != "X-Apple-I-MD-RINFO") about[name] = value;
        values["cpd"] = about;
        var headers = new Dictionary<string, string>(AppleServer.About) { ["Accept"] = AppleServer.PlistType, ["User-Agent"] = ComputerIdentity.UserAgent, ["X-Apple-I-SRL-NO"] = codes["X-Apple-I-SRL-NO"] };
        byte[] body = PropertyList.Write(new() { ["Header"] = new PlistDictionary { ["Version"] = "1.0.1" }, ["Request"] = values });
        using var response = await AppleServer.SendAsync(apple, HttpMethod.Post, Service, headers, body, AppleServer.PlistType, token).ConfigureAwait(false);
        response.EnsureSuccessStatusCode();
        var answer = PropertyList.ReadDictionary(await response.Content.ReadAsByteArrayAsync(token).ConfigureAwait(false)).Dictionary("Response") ?? [];
        Check(answer);
        return answer;
    }

    private static void Check(PlistDictionary answer)
    {
        var status = answer.Dictionary("Status") ?? answer;
        if (status.Number("ec") is { } code and not 0) throw new SignInException(code, status.Text("em") ?? "");
    }

    // ----- The second factor: a code on another device of the user or in a text message

    private async Task ConfirmAsync(PlistDictionary values, bool onlyPhone, bool isSent, Func<CodeRequest, Task<CodeAnswer?>> askForCode, CancellationToken token)
    {
        string identity = Convert.ToBase64String(Encoding.UTF8.GetBytes($"{Required(values.Text("adsid"))}:{Required(values.Text("GsIdmsToken"))}"));
        TrustedPhone? sentTo = null;
        IReadOnlyList<TrustedPhone> phones = [];
        string? problem = null;
        if (onlyPhone) await OfferPhonesAsync().ConfigureAwait(false);
        else if (!isSent)
        {
            using var response = await RequestAsync(HttpMethod.Get, $"{CodePages}/verify/trusteddevice", identity, null, AppleServer.PlistType, token).ConfigureAwait(false);
            response.EnsureSuccessStatusCode();
        }

        while (true)
        {
            var answer = await askForCode(new CodeRequest(sentTo, phones, problem)).WaitAsync(token).ConfigureAwait(false) ?? throw new OperationCanceledException();
            (problem, phones) = (null, []);
            if (answer.SendTo is { } phone) await SendToPhoneAsync(phone).ConfigureAwait(false);
            else if (answer.Code is null) await OfferPhonesAsync().ConfigureAwait(false);
            else if (await IsRightAsync(string.Concat(answer.Code.Where(char.IsAsciiDigit))).ConfigureAwait(false)) return;
            else problem = T("The code is wrong or too old.");
        }

        // With one phone there is nothing to choose.
        async Task OfferPhonesAsync()
        {
            using var response = await RequestAsync(HttpMethod.Get, CodePages, identity, null, Json, token).ConfigureAwait(false);
            var known = ReadPhones(await response.Content.ReadAsStringAsync(token).ConfigureAwait(false));
            // For accounts without other devices Apple sends the text message by itself.
            if (response.StatusCode == HttpStatusCode.Created) sentTo = known.FirstOrDefault() ?? new TrustedPhone(1, "");
            else if (known.Count > 1) phones = known;
            else await SendToPhoneAsync(known.FirstOrDefault() ?? new TrustedPhone(1, "")).ConfigureAwait(false);
        }

        async Task SendToPhoneAsync(TrustedPhone phone)
        {
            const int CodesAreSent = 423;
            using var response = await RequestAsync(HttpMethod.Put, $"{CodePages}/verify/phone", identity, PhoneBody(phone), Json, token).ConfigureAwait(false);
            string text = await response.Content.ReadAsStringAsync(token).ConfigureAwait(false);
            // After several requests the last code is still valid.
            if (response.IsSuccessStatusCode || (int)response.StatusCode == CodesAreSent || text.Contains("-22979", StringComparison.Ordinal) || text.Contains("-22981", StringComparison.Ordinal)) sentTo = phone;
            else problem = T("Apple could not send a text message to this number.");
        }

        async Task<bool> IsRightAsync(string code)
        {
            if (code.Length == 0) return false;
            if (sentTo is not null)
            {
                using var response = await RequestAsync(HttpMethod.Post, $"{CodePages}/verify/phone/securitycode", identity, PhoneBody(sentTo, code), Json, token).ConfigureAwait(false);
                return response.IsSuccessStatusCode;
            }
            using var check = await RequestAsync(HttpMethod.Get, Service + "/validate", identity, null, AppleServer.PlistType, token, ("security-code", code)).ConfigureAwait(false);
            check.EnsureSuccessStatusCode();
            return PropertyList.ReadDictionary(await check.Content.ReadAsByteArrayAsync(token).ConfigureAwait(false)).Number("ec") is null or 0;
        }
    }

    /// <param name="code">The code from the text message, null to ask for one.</param>
    private static string PhoneBody(TrustedPhone phone, string? code = null)
        => $$"""{"phoneNumber": {"id": {{phone.Id}} }, "mode": "sms"{{(code is null ? "" : $$""", "securityCode": {"code": "{{code}}"}""")}} }""";

    private static IReadOnlyList<TrustedPhone> ReadPhones(string text)
    {
        try
        {
            using var json = JsonDocument.Parse(text);
            if (json.RootElement.ValueKind != JsonValueKind.Object || !json.RootElement.TryGetProperty("trustedPhoneNumbers", out var list) || list.ValueKind != JsonValueKind.Array) return [];
            return [.. list.EnumerateArray().Where(p => p.TryGetProperty("id", out var id) && id.TryGetInt64(out _))
                .Select(p => new TrustedPhone(p.GetProperty("id").GetInt64(), p.TryGetProperty("numberWithDialCode", out var number) ? number.ToString() : p.TryGetProperty("lastTwoDigits", out var end) ? $"•••• {end}" : ""))];
        }
        catch (Exception ex) when (ex is JsonException or InvalidOperationException) { AppLog.Error("The phone numbers of the account are not known", ex); return []; }
    }

    private async Task<HttpResponseMessage> RequestAsync(HttpMethod method, string address, string identity, string? body, string type, CancellationToken token, params (string Name, string Value)[] more)
    {
        var headers = new Dictionary<string, string>(AppleServer.About) { ["Accept"] = type, ["User-Agent"] = "Xcode", ["Accept-Language"] = "en-us", ["X-Apple-Identity-Token"] = identity };
        foreach (var (name, value) in await computer.GetHeadersAsync(apple, token).ConfigureAwait(false)) headers[name] = value;
        foreach (var (name, value) in more) headers[name] = value;
        return await AppleServer.SendAsync(apple, method, address, headers, body is null ? null : Encoding.UTF8.GetBytes(body), type, token).ConfigureAwait(false);
    }

    /// <summary>The token for the services for developers. It works for months, so the user does not have to sign in for every installation.</summary>
    private async Task<string> GetTokenAsync(PlistDictionary values, CancellationToken token)
    {
        string account = Required(values.Text("adsid"));
        byte[] key = values.Data("sk") ?? throw new CryptographicException();
        var answer = await AskAsync(new()
        {
            ["app"] = new List<object> { AppleServer.DeveloperServices }, ["c"] = values.Data("c") ?? [], ["o"] = "apptokens", ["t"] = Required(values.Text("GsIdmsToken")), ["u"] = account,
            ["checksum"] = HMACSHA256.HashData(key, Encoding.UTF8.GetBytes("apptokens" + account + AppleServer.DeveloperServices)),
        }, token).ConfigureAwait(false);
        const int Mark = 3, Start = 16, Check = 16;
        byte[] encrypted = answer.Data("et") ?? [];
        if (encrypted.Length < Mark + Start + Check || !encrypted.AsSpan().StartsWith("XYZ"u8)) throw new CryptographicException();
        var tokens = PropertyList.ReadDictionary(SignInProof.DecryptToken(key, encrypted.AsSpan(Mark, Start), encrypted.AsSpan(0, Mark), encrypted.AsSpan(Mark + Start)));
        return Required(tokens.Dictionary("t")?.Dictionary(AppleServer.DeveloperServices)?.Text("token"));
    }

    public void Dispose() => apple.Dispose();
}
