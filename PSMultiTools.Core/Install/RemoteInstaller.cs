using System.Text.Json.Nodes;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Install;

/// <summary>Remote Package Installer, an app of the PS4. It takes addresses, registers downloads and reports their progress.</summary>
public sealed class RemoteInstaller(string host, int port) : PackageInstaller
{
    /// <summary>Port of newer versions that can run next to another installer.</summary>
    public const int SecondPort = 12801;

    private const string ProgressPath = "/api/get_task_progress";
    private static readonly TimeSpan ShortTime = TimeSpan.FromSeconds(30);

    public override async Task<IInstallTask?> InstallAsync(InstallRequest request, Operation operation)
    {
        operation.Begin(T("Asking the console to install the package"));
        // The app decodes the address once.
        string address = ConsoleRequest.Quote(request.Address.AbsoluteUri.Replace("%", "%25", StringComparison.Ordinal));
        var answer = await CallAsync("/api/install", $"{{\"type\":\"direct\",\"packages\":[{address}]}}", operation, AnswerTime).ConfigureAwait(false);
        return answer.Number("task_id") switch
        {
            null => null,
            // This number is the only sign that the console has the same package already.
            < 0 => throw new UserException(T("The console has this package already.")),
            { } id => new InstallTask(this, id),
        };
    }

    private async Task<JsonObject> CallAsync(string path, string json, Operation operation, TimeSpan time)
    {
        string answer;
        try { answer = await ConsoleRequest.PostJsonAsync(host, port, path, json, time, operation.Token).ConfigureAwait(false); }
        catch (TimeoutException ex) { throw new UserException(T("The app on the PS4 did not answer in time. Look at the messages on the console."), ex); }
        catch (HttpRequestException ex) { throw new UserException(T($"No connection to {host}:{port}. Open the app Remote Package Installer on the PS4 and keep it open."), ex); }
        if (path != ProgressPath) operation.Log($"{InstallerKind.RemoteInstaller.Label}: {answer}");
        return ServiceAnswer.Check(answer);
    }

    private sealed class InstallTask(RemoteInstaller app, long id) : IInstallTask
    {
        private string Body => $"{{\"task_id\":{id}}}";

        public async Task<TaskState> ReadAsync(Operation operation)
        {
            var state = await app.CallAsync(ProgressPath, Body, operation, ShortTime).ConfigureAwait(false);
            long total = state.Number("length_total") ?? 0, done = state.Number("transferred_total") ?? 0;
            return new TaskState(done, total, state.Number("rest_sec_total") ?? 0, total > 0 && done >= total, unchecked((int)(state.Number("error") ?? 0)));
        }

        public Task PauseAsync(Operation operation) => app.CallAsync("/api/pause_task", Body, operation, ShortTime);

        public Task ResumeAsync(Operation operation) => app.CallAsync("/api/resume_task", Body, operation, ShortTime);

        public async Task RemoveAsync(Operation operation)
        {
            await app.CallAsync("/api/stop_task", Body, operation, ShortTime).ConfigureAwait(false);
            await app.CallAsync("/api/unregister_task", Body, operation, ShortTime).ConfigureAwait(false);
        }
    }
}

/// <summary>The answers of the Remote Package Installer and of services with the same interface.</summary>
internal static class ServiceAnswer
{
    /// <summary>Returns the values of a successful answer and fails with the reason of the console otherwise.</summary>
    public static JsonObject Check(string answer)
    {
        if (ConsoleRequest.ReadObject(answer) is not { } values) throw new UserException(T($"The console sent an unknown answer: {Shorten(answer)}"));
        if (values.Text("status") == "success") return values;
        if (values.Number("error_code") is { } code) throw InstallErrors.Failure(unchecked((int)code));
        throw new UserException(values.Text("error") is { Length: > 0 } reason ? T($"The console did not install the package. Its reason: {reason}") : T("The console did not install the package and gave no reason."));
    }

    public static string Shorten(string answer) => answer.Length > 300 ? answer[..300] : answer;
}
