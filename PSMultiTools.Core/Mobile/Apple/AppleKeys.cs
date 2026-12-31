using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using PSMultiTools.Core.App;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>
/// What the program remembers between two installations: the identity of this computer, the token of the last sign-in and the keys for signatures. The password is never part of it.
/// The file belongs to the current user alone, see <see cref="SecretFile"/>.
/// </summary>
public sealed class AppleKeys
{
    private const string Computer = "computer", Registration = "registration", Server = "server", Account = "account", Email = "email", Name = "name", Id = "id", Token = "token", Team = "team", Signatures = "signatures", Key = "key", Certificate = "certificate";
    private readonly PlistDictionary values;

    private AppleKeys(PlistDictionary values)
    {
        this.values = values;
        Identity = new ComputerIdentity(values.Data(Computer) is { Length: 16 } id && values.Data(Registration) is { } data && values.Text(Server) is { } server ? new ComputerRegistration(id, data, server) : null);
        if (values.Dictionary(Account) is { } account && account.Text(Email) is { } email && account.Text(Id) is { } user && account.Text(Token) is { } token) Session = new AppleSession(email, account.Text(Name) ?? "", user, token);
    }

    private static string FilePath => Path.Combine(AppPaths.UserData, "apple.dat");

    public ComputerIdentity Identity { get; }

    /// <summary>The user who is signed in, or null.</summary>
    public AppleSession? Session { get; private set; }

    /// <summary>The team that the user has chosen last.</summary>
    public string? TeamId => values.Text(Team);

    public static AppleKeys Load()
    {
        try { return new AppleKeys(SecretFile.Read(FilePath) is { } data ? PropertyList.ReadDictionary(data) : []); }
        catch (InvalidDataException ex)
        {
            AppLog.Error($"{FilePath} is damaged", ex);
            return new AppleKeys([]);
        }
    }

    public void SignIn(AppleSession session)
    {
        Session = session;
        values[Account] = new PlistDictionary { [Email] = session.Email, [Name] = session.Name, [Id] = session.AccountId, [Token] = session.Token };
        Save();
    }

    /// <summary>The teams for which this computer has a key.</summary>
    internal IReadOnlyList<string> SignedTeams => values.Dictionary(Signatures)?.Keys.ToList() ?? [];

    /// <summary>Forgets everything: the account, the keys and the identity of this computer.</summary>
    public void Delete()
    {
        Session = null;
        values.Clear();
        Identity.Reset();
        File.Delete(FilePath);
    }

    /// <summary>Forgets the account. The keys for signatures stay, so the next installation does not need another certificate.</summary>
    public void SignOut()
    {
        Session = null;
        values.Remove(Account);
        values.Remove(Team);
        Save();
    }

    public void ChooseTeam(string id)
    {
        values[Team] = id;
        Save();
    }

    /// <summary>The key and certificate of a team from an earlier installation, or null.</summary>
    internal (RSA Key, X509Certificate2 Certificate)? FindSignature(string team)
    {
        if (values.Dictionary(Signatures)?.Dictionary(team) is not { } entry || entry.Data(Key) is not { } key || entry.Data(Certificate) is not { } certificate) return null;
        var rsa = RSA.Create();
        try
        {
            rsa.ImportPkcs8PrivateKey(key, out _);
            return (rsa, X509CertificateLoader.LoadCertificate(certificate));
        }
        catch (CryptographicException ex)
        {
            AppLog.Error("The key for signatures is damaged", ex);
            rsa.Dispose();
            return null;
        }
    }

    internal void SaveSignature(string team, RSA key, byte[] certificate)
    {
        if (values.Dictionary(Signatures) is not { } all) values[Signatures] = all = [];
        all[team] = new PlistDictionary { [Key] = key.ExportPkcs8PrivateKey(), [Certificate] = certificate };
        Save();
    }

    /// <summary>Also called after a registration of this computer, which happens during the first request to Apple.</summary>
    internal void Save()
    {
        if (Identity.Registration is { } registration) (values[Computer], values[Registration], values[Server]) = (registration.Identifier, registration.Data, registration.Server);
        SecretFile.Write(FilePath, PropertyList.Write(values));
    }
}
