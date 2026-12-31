using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Payloads;

/// <summary>A repository on GitHub that builds payloads with GitHub Actions.</summary>
/// <param name="Name">Owner and name, for example "someone/ps5-payloads".</param>
/// <param name="Token">Access token of the user with the rights for contents and actions. It is only sent to GitHub, never written or shown.</param>
public sealed partial record PayloadRepository(string Name, string Branch, string Token)
{
    /// <summary>Hides the token when the record is written somewhere by mistake.</summary>
    public override string ToString() => $"{Name} ({Branch})";

    /// <summary>Accepts "owner/name" and the address of the repository. Null when the text is neither.</summary>
    public static string? ParseName(string text)
    {
        var match = NamePattern().Match(text.Trim());
        return match.Success ? $"{match.Groups[1].Value}/{match.Groups[2].Value}" : null;
    }

    [GeneratedRegex(@"^(?:https?://(?:www\.)?github\.com/)?([A-Za-z0-9](?:[A-Za-z0-9-]{0,38}))/([A-Za-z0-9._-]{1,100}?)(?:\.git)?/?$", RegexOptions.CultureInvariant)]
    private static partial Regex NamePattern();
}

/// <summary>The build failed. The log is on GitHub.</summary>
public sealed class PayloadBuildException(string message, string logAddress) : Exception(message)
{
    public string LogAddress => logAddress;
}

/// <summary>
/// Builds a payload in a repository: writes the settings into the source, starts the workflow, waits for the end and downloads the result.
/// The file slot.txt in the repository tells other users that a build is running. Repositories without this file work as well.
/// </summary>
public sealed class PayloadBuild(HttpClient client, PayloadRepository repository, Uri? server = null)
{
    private const string SlotFile = "slot.txt";
    private const int MostFailures = 10;
    private const string Message = "Update using PS Multi Tools";
    private readonly Uri root = new(server ?? new Uri("https://api.github.com/"), $"repos/{repository.Name}/");

    /// <summary>Failed questions in a row while the build runs.</summary>
    private int failures;

    /// <summary>Time between two questions for the state. Tests make it shorter.</summary>
    public TimeSpan Pause { get; init; } = TimeSpan.FromSeconds(8);

    /// <summary>A build that takes longer is given up.</summary>
    public TimeSpan Limit { get; init; } = TimeSpan.FromMinutes(30);

    /// <returns>Path of the downloaded ZIP file.</returns>
    public async Task<string> RunAsync(PayloadSource payload, string targetFile, Operation operation)
    {
        var token = operation.Token;
        operation.Begin(T("Checking the repository"));
        string branch = Uri.EscapeDataString(repository.Branch), workflow = $"actions/workflows/{payload.Workflow}";
        var running = await GetAsync($"{workflow}/runs?branch={branch}&status=in_progress&per_page=1", token, $".github/workflows/{payload.Workflow}")
            .ConfigureAwait(false);
        var slot = await ReadFileAsync(SlotFile, token, mayBeMissing: true).ConfigureAwait(false);
        if (Runs(running).Any() || (slot?.Text.Trim() == "reserved" && await AnyRunAsync(branch, token).ConfigureAwait(false)))
            throw new UserException(T("A payload is being built in this repository. Try again in a few minutes."));

        if (slot is not null) await WriteFileAsync(SlotFile, "reserved", slot.Value.Sha, token).ConfigureAwait(false);
        try
        {
            operation.Begin(T("Writing the settings"));
            var (source, sha) = await ReadFileAsync(payload.SourcePath, token, mayBeMissing: false).ConfigureAwait(false) ?? default;
            string changed = payload.Apply(source);
            if (changed == source) operation.Log(T("The source already has these settings."));
            else
            {
                await WriteFileAsync(payload.SourcePath, changed, sha, token).ConfigureAwait(false);
                operation.Log(T($"{payload.SourcePath} was changed."));
            }

            var run = await StartAsync(workflow, branch, operation).ConfigureAwait(false);
            await WaitAsync(run, operation).ConfigureAwait(false);
            return await DownloadAsync(run.Id, targetFile, operation).ConfigureAwait(false);
        }
        finally
        {
            if (slot is not null) await FreeSlotAsync().ConfigureAwait(false);
        }
    }

    /// <summary>Starts the workflow and finds the run that belongs to this start.</summary>
    private async Task<(long Id, string Address)> StartAsync(string workflow, string branch, Operation operation)
    {
        operation.Begin(T("Starting the build"));
        string list = $"{workflow}/runs?branch={branch}&event=workflow_dispatch&per_page=30";
        var before = Runs(await GetAsync(list, operation.Token).ConfigureAwait(false)).Select(IdOf).ToHashSet();
        using (var started = await SendAsync(HttpMethod.Post, $"{workflow}/dispatches", new JsonObject { ["ref"] = repository.Branch }, operation.Token).ConfigureAwait(false))
            await CheckAsync(started, T("The build could not be started."), operation.Token).ConfigureAwait(false);

        for (int i = 0; i < 15; i++)
        {
            await Task.Delay(i == 0 ? Pause / 4 : Pause, operation.Token).ConfigureAwait(false);
            // The newest run comes first. The oldest new one belongs to this start.
            if (await AskAsync(list, operation.Token).ConfigureAwait(false) is { } answer && Runs(answer).LastOrDefault(r => !before.Contains(IdOf(r))) is { } run)
            {
                string address = (string?)run["html_url"] ?? "";
                operation.Log(T($"Build {IdOf(run)} has started. {address}"));
                return (IdOf(run), address);
            }
        }
        throw new UserException(T("GitHub did not start the build. Check that GitHub Actions is enabled in the repository."));
    }

    private async Task WaitAsync((long Id, string Address) run, Operation operation)
    {
        operation.Begin(T("Building the payload"));
        for (long end = Environment.TickCount64 + (long)Limit.TotalMilliseconds; Environment.TickCount64 < end;)
        {
            var state = await AskAsync($"actions/runs/{run.Id}", operation.Token).ConfigureAwait(false);
            if ((string?)state?["status"] == "completed")
            {
                string conclusion = (string?)state["conclusion"] ?? "";
                if (conclusion != "success") throw new PayloadBuildException(T($"The build on GitHub ended with \"{conclusion}\". Its log shows the reason."), run.Address);
                return;
            }
            await Task.Delay(Pause, operation.Token).ConfigureAwait(false);
        }
        throw new PayloadBuildException(T($"The build is still not finished after {Limit.TotalMinutes:0} minutes."), run.Address);
    }

    /// <summary>Asks for something while the build runs. Null after a failure, because the build goes on while this computer has no connection or GitHub has a short disturbance.</summary>
    private async Task<JsonNode?> AskAsync(string path, CancellationToken token)
    {
        try
        {
            var answer = await GetAsync(path, token).ConfigureAwait(false);
            failures = 0;
            return answer;
        }
        catch (Exception ex) when (ex is HttpRequestException or IOException or UserException { InnerException: HttpRequestException or OperationCanceledException } && ++failures < MostFailures) { return null; }
    }

    private async Task<string> DownloadAsync(long run, string targetFile, Operation operation)
    {
        operation.Begin(T("Downloading the payload"));
        var artifact = ((await GetAsync($"actions/runs/{run}/artifacts", operation.Token).ConfigureAwait(false))["artifacts"] as JsonArray)?.FirstOrDefault()
            ?? throw new UserException(T("The build is finished, but it has no payload to download."));
        // GitHub answers with another address. The access token is removed from the request before it goes there.
        using var answer = await SendAsync(HttpMethod.Get, $"actions/artifacts/{(long)artifact["id"]!}/zip", null, operation.Token).ConfigureAwait(false);
        await CheckAsync(answer, T("The payload could not be downloaded."), operation.Token).ConfigureAwait(false);
        using var output = new OutputFile(targetFile, answer.Content.Headers.ContentLength ?? 0);
        await using (var content = await answer.Content.ReadAsStreamAsync(operation.Token).ConfigureAwait(false)) await content.CopyToAsync(output.Stream, operation.Token)
            .ConfigureAwait(false);
        return output.Commit();
    }

    private async Task<bool> AnyRunAsync(string branch, CancellationToken token)
        => Runs(await GetAsync($"actions/runs?branch={branch}&status=in_progress&per_page=1", token).ConfigureAwait(false)).Any();

    /// <summary>Also after a cancelled build, so it does not use the token of the job.</summary>
    private async Task FreeSlotAsync()
    {
        using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(20));
        try
        {
            if (await ReadFileAsync(SlotFile, limit.Token, mayBeMissing: true).ConfigureAwait(false) is { } slot)
                await WriteFileAsync(SlotFile, "free", slot.Sha, limit.Token).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is HttpRequestException or UserException or OperationCanceledException) { AppLog.Error("slot.txt could not be set to free", ex); }
    }

    private async Task<(string Text, string Sha)?> ReadFileAsync(string path, CancellationToken token, bool mayBeMissing)
    {
        using var answer = await SendAsync(HttpMethod.Get, $"contents/{path}?ref={Uri.EscapeDataString(repository.Branch)}", null, token).ConfigureAwait(false);
        if (answer.StatusCode == HttpStatusCode.NotFound)
            return mayBeMissing ? null : throw new UserException(T($"The file {path} does not exist in {repository.Name}, branch {repository.Branch}."));
        await CheckAsync(answer, T($"{path} could not be read."), token).ConfigureAwait(false);
        var file = await ParseAsync(answer, token).ConfigureAwait(false);
        byte[] content = Convert.FromBase64String(((string?)file["content"] ?? "").Replace("\n", "", StringComparison.Ordinal));
        return (Encoding.UTF8.GetString(content), (string?)file["sha"] ?? "");
    }

    private async Task WriteFileAsync(string path, string text, string sha, CancellationToken token)
    {
        var body = new JsonObject { ["message"] = Message, ["content"] = Convert.ToBase64String(Encoding.UTF8.GetBytes(text)), ["sha"] = sha, ["branch"] = repository.Branch };
        using var answer = await SendAsync(HttpMethod.Put, $"contents/{path}", body, token).ConfigureAwait(false);
        await CheckAsync(answer, T($"{path} could not be changed."), token).ConfigureAwait(false);
    }

    private async Task<JsonNode> GetAsync(string path, CancellationToken token, string? file = null)
    {
        using var answer = await SendAsync(HttpMethod.Get, path, null, token).ConfigureAwait(false);
        if (answer.StatusCode == HttpStatusCode.NotFound && file is not null)
            throw new UserException(T($"The repository {repository.Name} or its file {file} does not exist, or the token has no access to it."));
        await CheckAsync(answer, T("The request to GitHub failed."), token).ConfigureAwait(false);
        return await ParseAsync(answer, token).ConfigureAwait(false);
    }

    private async Task<HttpResponseMessage> SendAsync(HttpMethod method, string path, JsonNode? body, CancellationToken token)
    {
        using var request = new HttpRequestMessage(method, new Uri(root, path));
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", repository.Token);
        request.Headers.Accept.Add(new MediaTypeWithQualityHeaderValue("application/vnd.github+json"));
        request.Headers.Add("X-GitHub-Api-Version", "2022-11-28");
        if (request.Headers.UserAgent.Count == 0 && client.DefaultRequestHeaders.UserAgent.Count == 0) request.Headers.UserAgent.ParseAdd("PSMultiTools");
        if (body is not null) request.Content = JsonContent.Create(body);
        using var limit = CancellationTokenSource.CreateLinkedTokenSource(token);
        limit.CancelAfter(TimeSpan.FromMinutes(1));
        try { return await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, limit.Token).ConfigureAwait(false); }
        catch (OperationCanceledException ex) when (!token.IsCancellationRequested) { throw new UserException(T("GitHub does not answer. Check the internet connection."), ex); }
    }

    /// <summary>Turns error codes into messages. The answers of GitHub never contain the token.</summary>
    private async Task CheckAsync(HttpResponseMessage answer, string what, CancellationToken token)
    {
        if (answer.IsSuccessStatusCode) return;
        string reason = "";
        try { reason = (string?)(await ParseAsync(answer, token).ConfigureAwait(false))["message"] ?? ""; }
        catch (Exception ex) when (ex is JsonException or UserException) { /* Not every error has a text. */ }
        // From 500 on the fault is at the server.
        var cause = answer.StatusCode >= HttpStatusCode.InternalServerError ? new HttpRequestException(null, null, answer.StatusCode) : null;
        throw new UserException(answer.StatusCode switch
        {
            HttpStatusCode.Unauthorized => T("GitHub refused the access token. It is wrong or has expired."),
            HttpStatusCode.Forbidden => Sentences(what, T($"The access token needs the rights to read and write contents and actions of {repository.Name}."), reason),
            HttpStatusCode.Conflict => Sentences(what, T("Another change was made at the same time. Try again.")),
            _ => Sentences(what, T($"GitHub answered with error {(int)answer.StatusCode}."), reason),
        }, cause);
    }

    private static async Task<JsonNode> ParseAsync(HttpResponseMessage answer, CancellationToken token)
    {
        try { return await answer.Content.ReadFromJsonAsync<JsonNode>(token).ConfigureAwait(false) ?? throw new UserException(T("GitHub sent an empty answer.")); }
        catch (JsonException ex) { throw new UserException(T("GitHub sent an answer that cannot be read."), ex); }
    }

    private static IEnumerable<JsonNode> Runs(JsonNode answer) => (answer["workflow_runs"] as JsonArray)?.OfType<JsonNode>() ?? [];

    private static long IdOf(JsonNode run) => (long?)run["id"] ?? 0;
}
