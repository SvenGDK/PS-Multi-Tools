using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Mobile.Signing;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>Everything that only the user can answer during an installation. The page shows dialogs for it.</summary>
public interface IInstallationQuestions
{
    /// <summary>Lets the user sign in. Null when they cancel.</summary>
    Task<AppleSession?> SignInAsync();

    /// <summary>Which of several teams signs the app. Null when the user cancels.</summary>
    Task<DeveloperTeam?> ChooseTeamAsync(IReadOnlyList<DeveloperTeam> teams);

    /// <summary>Apple allows only a few certificates. Asks which one may be replaced. Null when the user cancels.</summary>
    Task<DeveloperCertificate?> ChooseReplacedAsync(IReadOnlyList<DeveloperCertificate> certificates);

    /// <summary>The user has to do something on the device, for example tap "Trust". Null when that is done.</summary>
    void ShowStep(string? text);
}

/// <summary>What the user has to know after an installation on an iPhone or iPad.</summary>
/// <param name="Device">The device with its state after the installation.</param>
/// <param name="ValidUntil">On this day the app stops until it is installed again.</param>
/// <param name="NeedsTrust">The user has to allow apps of their account in the settings of the device first.</param>
public sealed record InstallationResult(AppleDevice Device, string Version, DateTime ValidUntil, bool NeedsTrust);

/// <summary>
/// Installs the app on an iPhone or iPad: gets a certificate and a profile for the account of the user, signs the app with them and copies it to the device. This is what Xcode does for an own app.
/// </summary>
public sealed class AppleInstallation(AppleKeys keys, IInstallationQuestions questions)
{
    private const string AppName = "PS Multi Tools";

    /// <summary>The identifier of the app for a team. Two teams cannot use the same one.</summary>
    internal static string BundleIdOf(DeveloperTeam team) => $"{AppSigner.BundleId}.{team.Id}";

    public async Task<InstallationResult> RunAsync(AppleDevice device, string file, Operation operation)
    {
        string version = AppSigner.ReadVersion(file);
        if (device.System.Major < 17) throw new UserException(T("The app needs iOS 17 or newer."));
        operation.Begin(T("Connecting to the device"));
        (await OpenAsync(device, operation).ConfigureAwait(false)).Dispose();

        var (team, identity) = await PrepareAsync(device, operation).ConfigureAwait(false);
        using var certificate = identity.Certificate;
        using var key = identity.Key;
        string signed = Path.Combine(AppPaths.CacheFolder("Mobile"), $"signed-{Guid.NewGuid():N}.ipa");
        try
        {
            await AppSigner.SignAsync(file, signed, BundleIdOf(team), identity, operation).ConfigureAwait(false);
            // The user may have locked the device while the app was signed.
            using var session = await OpenAsync(device, operation).ConfigureAwait(false);
            await AppInstaller.InstallAsync(session, signed, BundleIdOf(team), operation).ConfigureAwait(false);
            if (device.System.Major >= 16) await session.ShowDeveloperModeAsync(operation.Token).ConfigureAwait(false);
        }
        finally { File.Delete(signed); }
        operation.Log(T($"Installed version {version} on {device.Name}."));
        var now = await DeviceSession.DescribeAsync(device.Connection, operation.Token).ConfigureAwait(false);
        return new InstallationResult(now, version, AppSigner.ValidUntil(identity.Profile), team.IsFree);
    }

    private async Task<DeviceSession> OpenAsync(AppleDevice device, Operation operation)
    {
        try { return await DeviceSession.OpenAsync(device.Connection, questions.ShowStep, operation.Token).ConfigureAwait(false); }
        finally { questions.ShowStep(null); }
    }

    /// <summary>The certificate and the profile for a device.</summary>
    internal Task<(DeveloperTeam Team, SigningIdentity Identity)> PrepareAsync(AppleDevice device, Operation operation) => UseServicesAsync(T("Getting the certificate from Apple"), async services =>
    {
        var team = await ChooseTeamAsync(services, operation.Token).ConfigureAwait(false);
        operation.Log(T($"Team: {team.Name} ({team.Id})"));
        await services.AddDeviceAsync(team, device.Connection.Udid, device.Name, operation.Token).ConfigureAwait(false);
        var (key, certificate) = await GetSignatureAsync(services, team, operation).ConfigureAwait(false);
        string app = await services.GetAppAsync(team, BundleIdOf(team), AppName, operation.Token).ConfigureAwait(false);
        byte[] profile = await services.GetProfileAsync(team, app, operation.Token).ConfigureAwait(false);
        return (team, new SigningIdentity(certificate, key, profile));
    }, operation);

    /// <summary>Deletes the certificate and the app of PS Multi Tools from the account, and everything that this computer remembers about it. The app on the devices does not start any more then.</summary>
    public async Task RemoveAsync(Operation operation)
    {
        await UseServicesAsync(T("Removing the certificate from your account"), async services =>
        {
            var teams = await services.GetTeamsAsync(operation.Token).ConfigureAwait(false);
            foreach (var team in teams.Where(t => keys.SignedTeams.Contains(t.Id))) await RemoveAsync(services, team, operation.Token).ConfigureAwait(false);
            return true;
        }, operation).ConfigureAwait(false);
        keys.Delete();
    }

    private async Task RemoveAsync(DeveloperServices services, DeveloperTeam team, CancellationToken token)
    {
        if (keys.FindSignature(team.Id) is { } own)
        {
            using var certificate = own.Certificate;
            using var key = own.Key;
            foreach (var known in await services.GetCertificatesAsync(team, token).ConfigureAwait(false))
                if (known.Content is { } content && content.AsSpan().SequenceEqual(certificate.RawData)) await services.RevokeCertificateAsync(team, known, token).ConfigureAwait(false);
        }
        await services.DeleteAppAsync(team, BundleIdOf(team), token).ConfigureAwait(false);
    }

    /// <summary>Works with the services for developers. The user signs in first when that is necessary, and once more when Apple has ended the last sign-in.</summary>
    private async Task<TResult> UseServicesAsync<TResult>(string step, Func<DeveloperServices, Task<TResult>> work, Operation operation)
    {
        for (bool isNew = false; ; isNew = true)
        {
            if (keys.Session is null || isNew)
            {
                operation.Begin(T("Signing in"));
                keys.SignIn(await questions.SignInAsync().ConfigureAwait(false) ?? throw new OperationCanceledException());
            }
            using var services = new DeveloperServices(keys.Session!, keys.Identity);
            try
            {
                operation.Begin(step);
                return await work(services).ConfigureAwait(false);
            }
            catch (DeveloperServiceException ex) when (ex.IsSignedOut && !isNew) { AppLog.Info("The sign-in is not valid any more"); }
            catch (DeveloperServiceException ex) { throw new UserException(T($"Apple has refused the request: {ex.Message} ({ex.Code})"), ex); }
            finally { keys.Save(); }
        }
    }

    private async Task<DeveloperTeam> ChooseTeamAsync(DeveloperServices services, CancellationToken token)
    {
        var teams = await services.GetTeamsAsync(token).ConfigureAwait(false);
        if (teams.Count == 0) throw new UserException(T("This account cannot sign apps yet. Sign in once at https://developer.apple.com/account and accept the agreement there. Then try again."));
        if (teams.Count == 1) return teams[0];
        if (teams.FirstOrDefault(t => t.Id == keys.TeamId) is { } last) return last;
        var team = await questions.ChooseTeamAsync(teams).ConfigureAwait(false) ?? throw new OperationCanceledException();
        keys.ChooseTeam(team.Id);
        return team;
    }

    /// <summary>The key of this computer and its certificate. Asks Apple for a new one when the old one has ended or was deleted.</summary>
    private async Task<(RSA Key, X509Certificate2 Certificate)> GetSignatureAsync(DeveloperServices services, DeveloperTeam team, Operation operation)
    {
        var known = await services.GetCertificatesAsync(team, operation.Token).ConfigureAwait(false);
        if (keys.FindSignature(team.Id) is { } own)
        {
            if (own.Certificate.NotAfter > DateTime.Now.AddDays(7) && known.Any(c => c.Content is { } content && content.AsSpan().SequenceEqual(own.Certificate.RawData))) return own;
            own.Certificate.Dispose();
            own.Key.Dispose();
        }
        var key = RSA.Create(2048);
        try
        {
            while (true)
            {
                try
                {
                    var certificate = await services.RequestCertificateAsync(team, key, operation.Token).ConfigureAwait(false);
                    keys.SaveSignature(team.Id, key, certificate.Content!);
                    operation.Log(T("Apple has made a new certificate."));
                    return (key, X509CertificateLoader.LoadCertificate(certificate.Content!));
                }
                catch (DeveloperServiceException ex) when (ex.HasTooManyCertificates && known.Count > 0)
                {
                    var replaced = await questions.ChooseReplacedAsync(known).ConfigureAwait(false) ?? throw new OperationCanceledException();
                    await services.RevokeCertificateAsync(team, replaced, operation.Token).ConfigureAwait(false);
                    known = [.. known.Where(c => c.Serial != replaced.Serial)];
                }
            }
        }
        catch { key.Dispose(); throw; }
    }
}
