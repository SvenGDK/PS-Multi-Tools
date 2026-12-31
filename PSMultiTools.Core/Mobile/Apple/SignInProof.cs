using System.Numerics;
using System.Security.Cryptography;
using System.Text;

namespace PSMultiTools.Core.Mobile.Apple;

/// <summary>
/// Proves to the server of Apple that the user knows the password, without sending it (SRP-6a with SHA-256 and the group of 2048 bits from RFC 5054). Both sides end up with the same key, which nobody
/// on the way can calculate.
/// </summary>
internal sealed class SignInProof
{
    private const int Size = 256;

    private static readonly BigInteger Prime = Number(Convert.FromHexString(
        "AC6BDB41324A9A9BF166DE5E1389582FAF72B6651987EE07FC3192943DB56050A37329CBB4A099ED8193E0757767A13DD52312AB4B03310DCD7F48A9DA04FD50E8083969EDB767B0CF6095179A163AB3661A05FBD5FAAAE82918A9962F0B93B8" +
        "55F97993EC975EEAA80D740ADBF4FF747359D041D5C33EA71D281E446B14773BCA97B43A23FB801676BD207A436C6481F1D2B9078717461A5B9D32E688F87748544523B524B0D57D5EA77A2775D2ECFA032CFBDBF52FB3786160279004E57AE6" +
        "AF874E7303CE53299CCC041C7BC308D82A5698F3A8D0C38271AE35F8E9DBFBB694B5C803D89F7AE435DE236D525F54759B65E372FCD68EF20FA7111F9E4AFF73"));

    private static readonly BigInteger Generator = 2;

    private readonly BigInteger secret;

    /// <param name="random">The secret number of this sign-in. Only tests give one.</param>
    public SignInProof(byte[]? random = null)
    {
        secret = Number(random ?? RandomNumberGenerator.GetBytes(32));
        PublicValue = Bytes(BigInteger.ModPow(Generator, secret, Prime));
    }

    /// <summary>The value for the server.</summary>
    public byte[] PublicValue { get; }

    /// <summary>The common key, after <see cref="Answer"/>.</summary>
    public byte[] Key { get; private set; } = [];

    private byte[] own = [];

    /// <summary>The key that Apple makes from the password.</summary>
    /// <param name="protocol">Name of the way that the server has chosen, "s2k" or "s2k_fo".</param>
    public static byte[] KeyOf(string password, byte[] salt, int rounds, string protocol)
    {
        byte[] hash = SHA256.HashData(Encoding.UTF8.GetBytes(password));
        if (protocol == "s2k_fo") hash = Encoding.ASCII.GetBytes(Convert.ToHexStringLower(hash));
        return Rfc2898DeriveBytes.Pbkdf2(hash, salt, rounds, HashAlgorithmName.SHA256, 32);
    }

    /// <summary>Answers the question of the server with a proof.</summary>
    public byte[] Answer(string user, byte[] passwordKey, byte[] salt, byte[] serverValue)
    {
        var server = Number(serverValue);
        if ((server % Prime).IsZero) throw new CryptographicException();
        byte[] serverBytes = Bytes(server);
        var multiplier = Number(SHA256.HashData([.. Bytes(Prime), .. Bytes(Generator)]));
        var mix = Number(SHA256.HashData([.. PublicValue, .. serverBytes]));
        // The name of the user is not part of this value, Apple leaves it out.
        var hidden = Number(SHA256.HashData([.. salt, .. SHA256.HashData([(byte)':', .. passwordKey])]));
        var root = (server - (multiplier * BigInteger.ModPow(Generator, hidden, Prime))) % Prime;
        if (root.Sign < 0) root += Prime;
        Key = SHA256.HashData(BigInteger.ModPow(root, secret + (mix * hidden), Prime).ToByteArray(isUnsigned: true, isBigEndian: true));

        byte[] group = SHA256.HashData(Bytes(Prime)), generator = SHA256.HashData(Bytes(Generator));
        for (int i = 0; i < group.Length; i++) group[i] ^= generator[i];
        return own = SHA256.HashData([.. group, .. SHA256.HashData(Encoding.UTF8.GetBytes(user)), .. salt, .. PublicValue, .. serverBytes, .. Key]);
    }

    /// <summary>True when the server knows the common key, too. Then it is the real one.</summary>
    public bool Confirms(byte[] serverProof) => CryptographicOperations.FixedTimeEquals(serverProof, SHA256.HashData([.. PublicValue, .. own, .. Key]));

    /// <summary>Decrypts what the server sends after the proof.</summary>
    public byte[] Decrypt(byte[] data)
    {
        using var aes = Aes.Create();
        aes.Key = HMACSHA256.HashData(Key, "extra data key:"u8);
        return aes.DecryptCbc(data, HMACSHA256.HashData(Key, "extra data iv:"u8).AsSpan(0, 16));
    }

    /// <summary>Decrypts a token with AES-GCM. .NET only supports start values of 12 bytes, Apple uses 16.</summary>
    /// <param name="data">Encrypted data with its check value of 16 bytes at the end.</param>
    /// <param name="open">Data that is not encrypted, but part of the check value.</param>
    public static byte[] DecryptToken(byte[] key, ReadOnlySpan<byte> start, ReadOnlySpan<byte> open, ReadOnlySpan<byte> data)
    {
        const int Block = 16;
        using var aes = Aes.Create();
        aes.Key = key;
        var hashKey = ReadBlock(aes.EncryptEcb(new byte[Block], PaddingMode.None));
        var text = data[..^Block];
        UInt128 counter = start.Length == 12 ? ReadBlock([.. start, 0, 0, 0, 1]) : Hash(hashKey, [], start);
        var first = ReadBlock(aes.EncryptEcb(WriteBlock(counter), PaddingMode.None));
        byte[] expected = WriteBlock(Hash(hashKey, open, text) ^ first);
        if (!CryptographicOperations.FixedTimeEquals(expected, data[^Block..])) throw new CryptographicException();

        byte[] result = new byte[text.Length];
        for (int at = 0; at < text.Length; at += Block)
        {
            // Only the last 32 bits count.
            counter = (counter & ~(UInt128)uint.MaxValue) | unchecked((uint)counter + 1);
            byte[] mask = aes.EncryptEcb(WriteBlock(counter), PaddingMode.None);
            for (int i = 0; i < Block && at + i < text.Length; i++) result[at + i] = (byte)(text[at + i] ^ mask[i]);
        }
        return result;

        static UInt128 Hash(UInt128 key, ReadOnlySpan<byte> open, ReadOnlySpan<byte> text)
        {
            UInt128 value = 0;
            foreach (var part in new[] { open.ToArray(), text.ToArray() })
                for (int at = 0; at < part.Length; at += Block)
                {
                    byte[] block = new byte[Block];
                    part.AsSpan(at, Math.Min(Block, part.Length - at)).CopyTo(block);
                    value = Multiply(value ^ ReadBlock(block), key);
                }
            return Multiply(value ^ (((UInt128)(ulong)open.Length * 8) << 64 | ((ulong)text.Length * 8)), key);
        }

        static UInt128 Multiply(UInt128 a, UInt128 b)
        {
            UInt128 result = 0, reduction = (UInt128)0xE1 << 120;
            for (int bit = 127; bit >= 0; bit--)
            {
                if (((a >> bit) & 1) != 0) result ^= b;
                b = (b & 1) != 0 ? (b >> 1) ^ reduction : b >> 1;
            }
            return result;
        }

        static UInt128 ReadBlock(ReadOnlySpan<byte> bytes) => System.Buffers.Binary.BinaryPrimitives.ReadUInt128BigEndian(bytes);

        static byte[] WriteBlock(UInt128 value)
        {
            byte[] bytes = new byte[Block];
            System.Buffers.Binary.BinaryPrimitives.WriteUInt128BigEndian(bytes, value);
            return bytes;
        }
    }

    private static BigInteger Number(byte[] bytes) => new(bytes, isUnsigned: true, isBigEndian: true);

    /// <summary>All large numbers have the length of the group in the calculations.</summary>
    private static byte[] Bytes(BigInteger number)
    {
        byte[] short_ = number.ToByteArray(isUnsigned: true, isBigEndian: true), result = new byte[Size];
        short_.CopyTo(result, Size - short_.Length);
        return result;
    }
}
