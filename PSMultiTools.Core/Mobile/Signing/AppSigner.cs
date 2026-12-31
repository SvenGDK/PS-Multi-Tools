using System.Buffers.Binary;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Mobile.Apple;

namespace PSMultiTools.Core.Mobile.Signing;

/// <summary>Everything that an own signature needs. Apple has made the certificate and the profile for the account of the user.</summary>
public sealed record SigningIdentity(X509Certificate2 Certificate, RSA Key, byte[] Profile);

/// <summary>Signs the app for iPhone and iPad with the certificate of the user.</summary>
public static class AppSigner
{
    private const string Payload = "Payload/", Information = "Info.plist", Profile = "embedded.mobileprovision", Signature = "_CodeSignature/", Resources = Signature + "CodeResources";

    /// <summary>The identifier of the app before the signature.</summary>
    public const string BundleId = "com.psmultitools";

    /// <summary>The version of an .ipa file.</summary>
    /// <exception cref="UserException">The file is not the app of PS Multi Tools.</exception>
    public static string ReadVersion(string file)
    {
        using var archive = Open(file, ZipArchiveMode.Read);
        return ReadInformation(archive, FindApp(archive)).Text("CFBundleShortVersionString") ?? "";
    }

    /// <summary>Makes a signed copy of an .ipa file.</summary>
    /// <param name="bundleId">New identifier of the app. Each team needs an own one.</param>
    public static async Task SignAsync(string file, string target, string bundleId, SigningIdentity identity, Operation operation)
    {
        operation.Begin(T("Signing the app"));
        await Task.Run(() =>
        {
            File.Copy(file, target, overwrite: true);
            using var archive = Open(target, ZipArchiveMode.Update);
            string app = FindApp(archive);
            var information = ReadInformation(archive, app);
            information["CFBundleIdentifier"] = bundleId;
            string program = app + (information.Text("CFBundleExecutable") ?? throw NotOurs());
            byte[] informationFile = PropertyList.Write(information);
            Replace(archive, app + Information, informationFile);
            Replace(archive, app + Profile, identity.Profile);
            byte[] resources = ListResources(archive, app, program, operation.Token);
            Replace(archive, app + Resources, resources);

            var profile = ReadProfile(identity.Profile);
            string team = profile.List("TeamIdentifier").OfType<string>().FirstOrDefault() ?? throw new InvalidDataException(T("The answer has an unknown format."));
            var rights = new PlistDictionary { ["application-identifier"] = $"{team}.{bundleId}", ["com.apple.developer.team-identifier"] = team, ["get-task-allow"] = true };
            var content = new SignedContent(bundleId, team, informationFile, resources, rights);
            Replace(archive, program, CodeSignature.Sign(Read(archive.GetEntry(program) ?? throw NotOurs()), content, Chain(identity.Certificate), identity.Key));
            archive.Comment = "";
        }, operation.Token).ConfigureAwait(false);
        KeepRights(target);
    }

    /// <summary>Marks the archive as one from macOS or Linux. Otherwise the device does not see which file is a program, when Windows has written the archive.</summary>
    private static void KeepRights(string file)
    {
        const int EndSize = 22, EntrySize = 46, Unix = 3;
        const uint Entry = 0x02014B50;
        using var stream = new FileStream(file, FileMode.Open, FileAccess.ReadWrite);
        byte[] end = new byte[EndSize];
        stream.Position = stream.Length - EndSize;
        stream.ReadExactly(end);
        byte[] list = new byte[BinaryPrimitives.ReadInt32LittleEndian(end.AsSpan(12))];
        int start = BinaryPrimitives.ReadInt32LittleEndian(end.AsSpan(16));
        stream.Position = start;
        stream.ReadExactly(list);
        int Length(int at) => BinaryPrimitives.ReadUInt16LittleEndian(list.AsSpan(at));
        for (int at = 0; at < list.Length && BinaryPrimitives.ReadUInt32LittleEndian(list.AsSpan(at)) == Entry; at += EntrySize + Length(at + 28) + Length(at + 30) + Length(at + 32)) list[at + 5] = Unix;
        stream.Position = start;
        stream.Write(list);
    }

    /// <summary>The end of a profile. The app does not start any more after it.</summary>
    internal static DateTime ValidUntil(byte[] profile) => (ReadProfile(profile).Date("ExpirationDate") ?? DateTime.UtcNow.AddDays(7)).ToLocalTime();

    private static UserException NotOurs(Exception? inner = null) => new(T("This file is not the app of PS Multi Tools for iPhone and iPad."), inner);

    private static ZipArchive Open(string file, ZipArchiveMode mode)
    {
        try { return ZipFile.Open(file, mode); }
        catch (InvalidDataException ex) { throw NotOurs(ex); }
    }

    /// <summary>The folder of the app in the archive, with a slash at the end.</summary>
    private static string FindApp(ZipArchive archive)
    {
        foreach (var entry in archive.Entries)
            if (entry.FullName.StartsWith(Payload, StringComparison.Ordinal) && entry.FullName.EndsWith(".app/" + Information, StringComparison.Ordinal) && entry.FullName.Count(c => c == '/') == 2)
                return entry.FullName[..^Information.Length];
        throw NotOurs();
    }

    private static PlistDictionary ReadInformation(ZipArchive archive, string app)
    {
        var information = PropertyList.ReadDictionary(Read(archive.GetEntry(app + Information)!));
        return information.Text("CFBundleIdentifier") is { } id && (id == BundleId || id.EndsWith(".psmultitools", StringComparison.Ordinal)) ? information : throw NotOurs();
    }

    private static byte[] Read(ZipArchiveEntry entry)
    {
        using var source = entry.Open();
        using var result = new MemoryStream();
        source.CopyTo(result);
        return result.ToArray();
    }

    private static void Replace(ZipArchive archive, string name, byte[] content)
    {
        const int UsualFile = 0x81A4 << 16;
        if (archive.GetEntry(name) is not { } entry)
        {
            entry = archive.CreateEntry(name);
            entry.ExternalAttributes = UsualFile;
        }
        using var target = entry.Open();
        target.SetLength(0);
        target.Write(content);
    }

    /// <summary>The profile is a signed message with a property list inside.</summary>
    private static PlistDictionary ReadProfile(byte[] profile)
    {
        int start = profile.AsSpan().IndexOf("<?xml"u8), end = profile.AsSpan().LastIndexOf("</plist>"u8);
        return start >= 0 && end > start ? PropertyList.ReadDictionary(profile.AsSpan(start, end + "</plist>".Length - start)) : throw new InvalidDataException(T("The answer has an unknown format."));
    }

    /// <summary>Own certificates in the place of the ones of Apple, for tests.</summary>
    internal static (IReadOnlyList<X509Certificate2> Developers, X509Certificate2 Root)? IssuersForTest { get; set; }

    private static List<X509Certificate2> Chain(X509Certificate2 own)
    {
        var (developers, root) = IssuersForTest ?? (AppleCertificates.Developers, AppleCertificates.Root);
        var issuer = developers.FirstOrDefault(c => c.SubjectName.RawData.AsSpan().SequenceEqual(own.IssuerName.RawData))
            ?? throw new UserException(T("Apple has signed the certificate with a key that this version does not know. Update PS Multi Tools."));
        return [own, issuer, root];
    }

    /// <summary>The list with the hashes of all files. iOS does not start the app when one of them was changed later.</summary>
    private static byte[] ListResources(ZipArchive archive, string app, string program, CancellationToken token)
    {
        PlistDictionary first = [], second = [];
        foreach (var entry in archive.Entries.Where(e => e.FullName.StartsWith(app, StringComparison.Ordinal) && !e.FullName.EndsWith('/')).OrderBy(e => e.FullName, StringComparer.Ordinal))
        {
            token.ThrowIfCancellationRequested();
            string name = entry.FullName[app.Length..];
            if (entry.FullName == program || name.StartsWith(Signature, StringComparison.Ordinal)) continue;
            byte[] content = Read(entry);
            // The app consists of one program. A later version with more of them needs more signatures.
            if (MachProgram.IsProgram(content)) throw new UserException(T("This version of the app needs a newer version of PS Multi Tools on this computer."));
            byte[] old = SHA1.HashData(content);
            bool isTranslation = name.Contains(".lproj/", StringComparison.Ordinal) && !name.StartsWith("Base.lproj/", StringComparison.Ordinal);
            first[name] = isTranslation ? new PlistDictionary { ["hash"] = old, ["optional"] = true } : old;
            if (name is Information or "PkgInfo") continue;
            var item = new PlistDictionary { ["hash2"] = SHA256.HashData(content) };
            if (isTranslation) item["optional"] = true;
            second[name] = item;
        }
        return PropertyList.Write(new() { ["files"] = first, ["files2"] = second, ["rules"] = Rules(isOld: true), ["rules2"] = Rules(isOld: false) });
    }

    /// <summary>The rules by which iOS checks the list. They are the same for every app from Xcode.</summary>
    private static PlistDictionary Rules(bool isOld)
    {
        var rules = new PlistDictionary
        {
            ["^.*"] = true, [@"^.*\.lproj/"] = Rule(1000, "optional"), [@"^.*\.lproj/locversion.plist$"] = Rule(1100, "omit"), [@"^Base\.lproj/"] = Rule(1010),
        };
        if (isOld)
        {
            rules["^version.plist$"] = true;
            return rules;
        }
        rules[@".*\.dSYM($|/)"] = Rule(11);
        rules[@"^(.*/)?\.DS_Store$"] = Rule(2000, "omit");
        rules[@"^Info\.plist$"] = Rule(20, "omit");
        rules["^PkgInfo$"] = Rule(20, "omit");
        rules[@"^embedded\.provisionprofile$"] = Rule(20);
        rules[@"^version\.plist$"] = Rule(20);
        return rules;

        static PlistDictionary Rule(double weight, string? flag = null)
        {
            var rule = new PlistDictionary();
            if (flag is not null) rule[flag] = true;
            rule["weight"] = weight;
            return rule;
        }
    }
}
