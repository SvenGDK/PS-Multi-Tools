using System.Reflection;
using System.Security.Cryptography.X509Certificates;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>The public certificates of Apple. They come from https://www.apple.com/certificateauthority/.</summary>
internal static class AppleCertificates
{
    private const string Folder = "PSMultiTools.Core.Data.Apple.";

    public static X509Certificate2 Root { get; } = Load("AppleIncRootCertificate.cer");

    /// <summary>The certificates that sign the certificates of developers.</summary>
    public static IReadOnlyList<X509Certificate2> Developers { get; } =
        [.. Assembly.GetExecutingAssembly().GetManifestResourceNames().Where(n => n.StartsWith(Folder + "AppleWWDRCA", StringComparison.Ordinal)).Order(StringComparer.Ordinal).Select(n => Load(n[Folder.Length..]))];

    private static X509Certificate2 Load(string name)
    {
        using var stream = Assembly.GetExecutingAssembly().GetManifestResourceStream(Folder + name) ?? throw new InvalidOperationException($"{name} is missing.");
        byte[] data = new byte[stream.Length];
        stream.ReadExactly(data);
        return X509CertificateLoader.LoadCertificate(data);
    }
}
