namespace PSMultiTools.Core.Formats;

/// <summary>
/// Lets libc.prx of newer games start on firmware 6.xx: the import of one function that the firmware does not have is replaced by another one.
/// Imports are stored as text with the hashed name of the function.
/// </summary>
public static class LibcPatch
{
    private static ReadOnlySpan<byte> Missing => "4h6F1LLbTiw#A#B"u8;
    private static ReadOnlySpan<byte> Replacement => "IWIBBdTHit4#A#B"u8;

    public static bool IsApplied(ReadOnlySpan<byte> library) => library.IndexOf(Missing) < 0 && library.IndexOf(Replacement) >= 0;

    /// <param name="count">Number of changed places.</param>
    public static byte[] Apply(ReadOnlySpan<byte> library, out int count)
    {
        byte[] result = library.ToArray();
        count = 0;
        for (var rest = result.AsSpan(); rest.IndexOf(Missing) is >= 0 and var at; rest = rest[(at + Missing.Length)..])
        {
            Replacement.CopyTo(rest[at..]);
            count++;
        }
        return result;
    }
}
