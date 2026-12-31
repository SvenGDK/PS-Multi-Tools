using System.Net.Security;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>
/// The certificates that this computer and a device use for each other after the user has tapped "Trust". The service for USB devices keeps them, so all programs share the same ones.
/// </summary>
internal static class DevicePairing
{
    private const string Root = "RootCertificate", RootKey = "RootPrivateKey", Host = "HostCertificate", HostKey = "HostPrivateKey", Device = "DeviceCertificate";

    /// <summary>The last certificate of this computer with its key. Loading it takes longer than everything else in a connection.</summary>
    private static (string HostId, X509Certificate2 Certificate)? loaded;

    /// <summary>The fields that the device gets. The private keys stay on this computer.</summary>
    private static readonly string[] Shared = [Device, Host, Root, "HostID", "SystemBUID"];

    /// <summary>Creates new certificates for a device.</summary>
    /// <param name="devicePublicKey">The public key that the device has sent, as PEM text.</param>
    public static PlistDictionary Create(byte[] devicePublicKey, string computerId)
    {
        using RSA rootKey = RSA.Create(2048), hostKey = RSA.Create(2048), deviceKey = RSA.Create();
        deviceKey.ImportFromPem(Encoding.ASCII.GetString(devicePublicKey));
        DateTimeOffset from = DateTimeOffset.UtcNow.AddDays(-1), to = from.AddYears(10);
        var nobody = new X500DistinguishedName("");

        var rootRequest = new CertificateRequest(nobody, rootKey, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        rootRequest.CertificateExtensions.Add(new X509BasicConstraintsExtension(certificateAuthority: true, hasPathLengthConstraint: false, 0, critical: true));
        using var root = rootRequest.CreateSelfSigned(from, to);

        string Issue(RSA key)
        {
            var request = new CertificateRequest(nobody, key, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
            request.CertificateExtensions.Add(new X509BasicConstraintsExtension(certificateAuthority: false, hasPathLengthConstraint: false, 0, critical: true));
            request.CertificateExtensions.Add(new X509KeyUsageExtension(X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.KeyEncipherment, critical: true));
            using var certificate = request.Create(root.SubjectName, X509SignatureGenerator.CreateForRSA(rootKey, RSASignaturePadding.Pkcs1), from, to, RandomNumberGenerator.GetBytes(8));
            return certificate.ExportCertificatePem() + "\n";
        }

        return new PlistDictionary
        {
            [Device] = Bytes(Issue(deviceKey)), [Host] = Bytes(Issue(hostKey)), [HostKey] = Bytes(hostKey.ExportPkcs8PrivateKeyPem() + "\n"),
            [Root] = Bytes(root.ExportCertificatePem() + "\n"), [RootKey] = Bytes(rootKey.ExportPkcs8PrivateKeyPem() + "\n"),
            ["HostID"] = Guid.NewGuid().ToString().ToUpperInvariant(), ["SystemBUID"] = computerId,
        };

        static byte[] Bytes(string text) => Encoding.ASCII.GetBytes(text);
    }

    public static PlistDictionary PublicPart(PlistDictionary record)
    {
        var result = new PlistDictionary();
        foreach (string key in Shared) if (record.TryGetValue(key, out object? value)) result[key] = value;
        return result;
    }

    /// <summary>Encrypts a connection to the device.</summary>
    public static async Task<Stream> SecureAsync(Stream stream, PlistDictionary record, CancellationToken token)
    {
        var own = LoadHost(record);
        using var device = X509Certificate2.CreateFromPem(Encoding.ASCII.GetString(record.Data(Device) ?? throw new AuthenticationException()));
        byte[] expected = device.GetPublicKey();
        var secure = new SslStream(stream);
        try
        {
            await secure.AuthenticateAsClientAsync(new SslClientAuthenticationOptions
            {
                TargetHost = "",
                ClientCertificates = [own],
                LocalCertificateSelectionCallback = (_, _, _, _, _) => own,
                // Nobody else has signed these certificates. The device has to show the key from the pairing.
                RemoteCertificateValidationCallback = (_, certificate, _, _) => certificate is not null && certificate.GetPublicKey().AsSpan().SequenceEqual(expected),
            }, token).ConfigureAwait(false);
            return secure;
        }
        catch
        {
            await secure.DisposeAsync().ConfigureAwait(false);
            throw;
        }
    }

    /// <summary>Windows and macOS only use certificates with a private key from their own store, so it takes the way through a file in memory.</summary>
    private static X509Certificate2 LoadHost(PlistDictionary record)
    {
        if (record.Data(Host) is not { } certificate || record.Data(HostKey) is not { } key || record.Text("HostID") is not { } id) throw new AuthenticationException();
        if (loaded is { } last && last.HostId == id) return last.Certificate;
        using var both = X509Certificate2.CreateFromPem(Encoding.ASCII.GetString(certificate), Encoding.ASCII.GetString(key));
        var result = X509CertificateLoader.LoadPkcs12(both.Export(X509ContentType.Pkcs12), null);
        loaded = (id, result);
        return result;
    }
}
