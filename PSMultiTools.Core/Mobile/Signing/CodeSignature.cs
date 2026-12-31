using System.Buffers.Binary;
using System.Formats.Asn1;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using PSMultiTools.Core.Mobile.Apple;

namespace PSMultiTools.Core.Mobile.Signing;

/// <summary>What belongs to the signature of an app besides its program.</summary>
/// <param name="Entitlements">The rights of the app. They have to be part of the profile.</param>
internal sealed record SignedContent(string BundleId, string TeamId, byte[] Information, byte[] Resources, PlistDictionary Entitlements);

/// <summary>Writes the signature of a program for iOS, in the same form as Xcode.</summary>
internal static class CodeSignature
{
    private const int PageShift = 12, HashSize = 32, Special = 7, DirectoryHeader = 88;
    private const uint SuperBlob = 0xFADE0CC0, Directory = 0xFADE0C02, RequirementSet = 0xFADE0C01, Requirement = 0xFADE0C00, Rights = 0xFADE7171, RightsBinary = 0xFADE7172, Wrapper = 0xFADE0B01;
    private const string Sha256 = "2.16.840.1.101.3.4.2.1", Rsa = "1.2.840.113549.1.1.1", PlainData = "1.2.840.113549.1.7.1", SignedData = "1.2.840.113549.1.7.2",
        ContentType = "1.2.840.113549.1.9.3", MessageDigest = "1.2.840.113549.1.9.4", SigningTime = "1.2.840.113549.1.9.5", HashList = "1.2.840.113635.100.9.1", Hashes = "1.2.840.113635.100.9.2";

    /// <summary>Signs a program.</summary>
    /// <param name="certificates">The certificate of the user first, then the ones of Apple up to the root.</param>
    public static byte[] Sign(byte[] file, SignedContent content, IReadOnlyList<X509Certificate2> certificates, RSA key)
    {
        var program = MachProgram.Read(file);
        byte[] requirements = Requirements(content.BundleId, certificates[0].GetNameInfo(X509NameType.SimpleName, forIssuer: false));
        byte[] rights = Blob(Rights, PropertyList.Write(content.Entitlements)), binary = Blob(RightsBinary, EncodeRights(content.Entitlements));
        byte[] directory = CreateDirectory(program, content, requirements, rights, binary);

        byte[] Combine() => Join([(0, directory), (2, requirements), (5, rights), (7, binary), (0x10000, Blob(Wrapper, CreateMessage(directory, certificates, key)))]);

        // The size of the signature is part of the program, so it has to be known before.
        byte[] result = program.MakeRoom(Combine().Length);
        for (int page = 0, at = directory.Length - (Pages(program) * HashSize); page < Pages(program); page++, at += HashSize)
        {
            int start = page << PageShift;
            SHA256.HashData(result.AsSpan(start, Math.Min(1 << PageShift, program.CodeLength - start)), directory.AsSpan(at));
        }
        Combine().CopyTo(result, program.CodeLength);
        return result;
    }

    private static int Pages(MachProgram program) => (program.CodeLength + (1 << PageShift) - 1) >> PageShift;

    /// <summary>The list of all hashes. Those of the program are still empty.</summary>
    private static byte[] CreateDirectory(MachProgram program, SignedContent content, byte[] requirements, byte[] rights, byte[] binary)
    {
        const uint Version = 0x20400;
        const long MainProgram = 1, Debuggable = 0x10;
        byte[] names = Encoding.UTF8.GetBytes($"{content.BundleId}\0{content.TeamId}\0");
        int team = DirectoryHeader + Encoding.UTF8.GetByteCount(content.BundleId) + 1, special = DirectoryHeader + names.Length, first = special + (Special * HashSize);
        byte[] result = new byte[first + (Pages(program) * HashSize)];
        uint[] values = [Directory, (uint)result.Length, Version, 0, (uint)first, DirectoryHeader, Special, (uint)Pages(program), (uint)program.CodeLength];
        for (int i = 0; i < values.Length; i++) BinaryPrimitives.WriteUInt32BigEndian(result.AsSpan(i * 4), values[i]);
        const byte Sha256Kind = 2;
        (result[36], result[37], result[39]) = (HashSize, Sha256Kind, PageShift);
        BinaryPrimitives.WriteInt32BigEndian(result.AsSpan(48), team);
        BinaryPrimitives.WriteInt64BigEndian(result.AsSpan(64), program.Code.Start);
        BinaryPrimitives.WriteInt64BigEndian(result.AsSpan(72), program.Code.Size);
        BinaryPrimitives.WriteInt64BigEndian(result.AsSpan(80), content.Entitlements.Flag("get-task-allow") ? MainProgram | Debuggable : MainProgram);
        names.CopyTo(result, DirectoryHeader);
        // The places have the numbers -7 to -1.
        byte[]?[] parts = [binary, null, rights, null, content.Resources, requirements, content.Information];
        for (int i = 0; i < parts.Length; i++) if (parts[i] is { } part) SHA256.HashData(part, result.AsSpan(special + (i * HashSize)));
        return result;
    }

    private static byte[] Blob(uint magic, ReadOnlySpan<byte> content)
    {
        byte[] result = new byte[8 + content.Length];
        BinaryPrimitives.WriteUInt32BigEndian(result, magic);
        BinaryPrimitives.WriteInt32BigEndian(result.AsSpan(4), result.Length);
        content.CopyTo(result.AsSpan(8));
        return result;
    }

    private static byte[] Join(IReadOnlyList<(int Place, byte[] Content)> blobs, uint magic = SuperBlob)
    {
        int header = 4 + (blobs.Count * 8), at = 8 + header;
        using var body = new MemoryStream();
        body.Write(Big(blobs.Count));
        foreach (var (place, content) in blobs)
        {
            body.Write(Big(place));
            body.Write(Big(at));
            at += content.Length;
        }
        foreach (var (_, content) in blobs) body.Write(content);
        return Blob(magic, body.ToArray());
    }

    private static byte[] Big(int value)
    {
        byte[] bytes = new byte[4];
        BinaryPrimitives.WriteInt32BigEndian(bytes, value);
        return bytes;
    }

    /// <summary>The rule by which iOS recognizes a newer version of the same app: the identifier and the certificate of the user.</summary>
    private static byte[] Requirements(string bundleId, string certificateName)
    {
        const int And = 6, Identifier = 2, AppleAnchor = 15, Field = 11, Extension = 14, Equal = 1, Exists = 0, Expression = 1, Designated = 3;
        byte[] developerExtension = [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x63, 0x64, 0x06, 0x02, 0x01];
        using var rule = new MemoryStream();
        foreach (int number in new[] { Expression, And, Identifier }) rule.Write(Big(number));
        Text(Encoding.UTF8.GetBytes(bundleId));
        foreach (int number in new[] { And, AppleAnchor, And, Field, 0 }) rule.Write(Big(number));
        Text("subject.CN"u8.ToArray());
        rule.Write(Big(Equal));
        Text(Encoding.UTF8.GetBytes(certificateName));
        foreach (int number in new[] { Extension, 1 }) rule.Write(Big(number));
        Text(developerExtension);
        rule.Write(Big(Exists));
        return Join([(Designated, Blob(Requirement, rule.ToArray()))], RequirementSet);

        void Text(byte[] text)
        {
            rule.Write(Big(text.Length));
            rule.Write(text);
            rule.Write(new byte[(4 - (text.Length % 4)) % 4]);
        }
    }

    /// <summary>The rights in the binary form that iOS 15 and newer read.</summary>
    internal static byte[] EncodeRights(PlistDictionary rights)
    {
        var writer = new AsnWriter(AsnEncodingRules.DER);
        using (writer.PushSequence(new Asn1Tag(TagClass.Application, 16)))
        {
            writer.WriteInteger(1);
            Write(rights);
        }
        return writer.Encode();

        void Write(object value)
        {
            switch (value)
            {
                case bool flag: writer.WriteBoolean(flag); break;
                case int or long: writer.WriteInteger(Convert.ToInt64(value, System.Globalization.CultureInfo.InvariantCulture)); break;
                case string text: writer.WriteCharacterString(UniversalTagNumber.UTF8String, text); break;
                case PlistDictionary dictionary:
                    using (writer.PushSequence(new Asn1Tag(TagClass.ContextSpecific, 16)))
                        foreach (var (key, item) in dictionary.OrderBy(p => p.Key, StringComparer.Ordinal))
                            using (writer.PushSequence())
                            {
                                Write(key);
                                Write(item);
                            }
                    break;
                case System.Collections.IList list:
                    using (writer.PushSequence()) foreach (object item in list) Write(item);
                    break;
                default: throw new ArgumentException($"A right cannot contain {value.GetType()}.");
            }
        }
    }

    /// <summary>Signs the list of hashes. The result has the form CMS with the hashes as additional values of Apple.</summary>
    private static byte[] CreateMessage(byte[] directory, IReadOnlyList<X509Certificate2> certificates, RSA key)
    {
        const int ShortHash = 20;
        byte[] hash = SHA256.HashData(directory);
        var attributes = new AsnWriter(AsnEncodingRules.DER);
        using (attributes.PushSetOf())
        {
            Attribute(ContentType, w => w.WriteObjectIdentifier(PlainData));
            Attribute(SigningTime, w => w.WriteUtcTime(DateTimeOffset.UtcNow));
            Attribute(MessageDigest, w => w.WriteOctetString(hash));
            Attribute(HashList, w => w.WriteOctetString(PropertyList.Write(new() { ["cdhashes"] = new List<object> { hash[..ShortHash] } })));
            Attribute(Hashes, w =>
            {
                using (w.PushSequence())
                {
                    w.WriteObjectIdentifier(Sha256);
                    w.WriteOctetString(hash);
                }
            });
        }
        byte[] signed = attributes.Encode();
        byte[] signature = key.SignData(signed, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);

        var message = new AsnWriter(AsnEncodingRules.DER);
        using (message.PushSequence())
        {
            message.WriteObjectIdentifier(SignedData);
            using (message.PushSequence(new Asn1Tag(TagClass.ContextSpecific, 0)))
            using (message.PushSequence())
            {
                message.WriteInteger(1);
                using (message.PushSetOf()) Algorithm(Sha256);
                using (message.PushSequence()) message.WriteObjectIdentifier(PlainData);
                using (message.PushSetOf(new Asn1Tag(TagClass.ContextSpecific, 0))) foreach (var certificate in certificates) message.WriteEncodedValue(certificate.RawData);
                using (message.PushSetOf())
                using (message.PushSequence())
                {
                    message.WriteInteger(1);
                    using (message.PushSequence())
                    {
                        message.WriteEncodedValue(certificates[0].IssuerName.RawData);
                        message.WriteInteger(certificates[0].SerialNumberBytes.Span);
                    }
                    Algorithm(Sha256);
                    // The same values as signed, but with the tag of this place.
                    message.WriteEncodedValue([0xA0, .. signed.AsSpan(1)]);
                    Algorithm(Rsa);
                    message.WriteOctetString(signature);
                }
            }
        }
        return message.Encode();

        void Algorithm(string id)
        {
            using (message.PushSequence())
            {
                message.WriteObjectIdentifier(id);
                message.WriteNull();
            }
        }

        void Attribute(string id, Action<AsnWriter> write)
        {
            using (attributes.PushSequence())
            {
                attributes.WriteObjectIdentifier(id);
                using (attributes.PushSetOf()) write(attributes);
            }
        }
    }
}
