/*
 * The numbers in this file and the arithmetic of the whole JPEG XR decoder follow jxrlib, the reference program for this format:
 *
 * Copyright © Microsoft Corp.
 * All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions are met:
 *
 * - Redistributions of source code must retain the above copyright notice,
 *   this list of conditions and the following disclaimer.
 * - Redistributions in binary form must reproduce the above copyright notice,
 *   this list of conditions and the following disclaimer in the documentation
 *   and/or other materials provided with the distribution.
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
 * AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
 * IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
 * ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE
 * LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
 * CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
 * SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
 * INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
 * CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
 * ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 * POSSIBILITY OF SUCH DAMAGE.
 */
namespace PSMultiTools.Core.Imaging;

/// <summary>Code tables, orders and positions of the JPEG XR format.</summary>
internal static class JpegXrTables
{
    /// <summary>Bits that <see cref="Runs"/> looks at.</summary>
    public const int RunBits = 7;

    /// <summary>
    /// The codes by number of symbols, one or more tables each. Every symbol has two numbers: the code and its length.
    /// The changes tell how a symbol moves the balance that selects the next table.
    /// </summary>
    public static readonly JpegXrCodes Codes4 = new([[1, 1, 1, 2, 0, 3, 1, 3]], []);

    public static readonly JpegXrCodes Codes5 = new([[1, 1, 1, 2, 1, 3, 0, 4, 1, 4], [1, 1, 0, 3, 1, 3, 2, 3, 3, 3]], [[0, -1, 0, 1, 1]]);

    public static readonly JpegXrCodes Codes6 = new(
        [[1, 1, 0, 5, 1, 3, 1, 5, 1, 2, 1, 4], [1, 2, 0, 4, 2, 2, 1, 4, 3, 2, 1, 3], [0, 4, 1, 4, 1, 2, 2, 2, 3, 2, 1, 3], [0, 5, 1, 5, 1, 2, 1, 1, 1, 4, 1, 3]],
        [[-1, 1, 1, 1, 0, 1], [-2, 0, 0, 2, 0, 0], [-1, -1, 0, 1, -2, 0]]);

    public static readonly JpegXrCodes Codes7 = new(
        [[1, 2, 2, 2, 3, 2, 1, 3, 1, 4, 0, 5, 1, 5], [1, 1, 1, 2, 1, 3, 1, 4, 1, 5, 0, 6, 1, 6]], [[1, 0, -1, -1, -1, -1, -1]]);

    public static readonly JpegXrCodes Codes8 = new([[2, 2, 1, 3, 1, 5, 1, 4, 3, 2, 2, 3, 0, 5, 3, 3]], []);

    public static readonly JpegXrCodes Codes9 = new(
        [[2, 3, 0, 5, 2, 4, 1, 5, 2, 5, 1, 1, 3, 3, 3, 5, 3, 4], [1, 1, 1, 3, 2, 3, 1, 4, 1, 6, 3, 3, 1, 5, 0, 7, 1, 7]], [[2, 2, 1, 1, -1, -2, -2, -2, -3]]);

    public static readonly JpegXrCodes Codes12 = new(
        [
            [1, 5, 1, 6, 0, 7, 1, 7, 4, 5, 2, 3, 5, 5, 1, 1, 6, 5, 1, 4, 7, 5, 3, 3],
            [2, 4, 2, 5, 0, 6, 1, 6, 3, 4, 2, 3, 3, 5, 3, 2, 3, 3, 4, 3, 1, 5, 5, 3],
            [3, 2, 1, 3, 0, 7, 1, 7, 1, 5, 2, 3, 2, 7, 3, 3, 4, 3, 5, 3, 3, 7, 1, 4],
            [1, 3, 3, 2, 0, 7, 1, 5, 2, 5, 2, 3, 1, 7, 3, 3, 3, 5, 4, 3, 1, 6, 5, 3],
            [2, 3, 1, 1, 1, 7, 1, 4, 2, 7, 3, 3, 0, 8, 2, 4, 3, 7, 3, 4, 1, 8, 1, 5],
        ],
        [
            [1, 1, 1, 1, 1, 0, 0, -1, 2, 1, 0, 0],
            [2, 2, -1, -1, -1, 0, -2, -1, 0, 0, -2, -1],
            [-1, 1, 0, 2, 0, 0, 0, 0, -2, 0, 1, 1],
            [0, 1, 0, 1, -2, 0, -1, -1, -2, -1, -2, -2],
        ]);

    /// <summary>
    /// Number of zeros before the next coefficient by the free places (0 to 14) and the next 7 bits: the length of the code in the lowest byte, above it the number.
    /// </summary>
    public static readonly int[] Runs = BuildRuns();

    /// <summary>Start of a level by its symbol, and the number of bits that are added to it. Symbol 6 has its own code.</summary>
    public static ReadOnlySpan<byte> LevelStart => [2, 3, 4, 6, 10, 14];

    public static ReadOnlySpan<byte> LevelBits => [0, 0, 1, 2, 2, 2];

    /// <summary>First order of the coefficients in a block (position by number), for both directions and for the low frequencies.</summary>
    public static ReadOnlySpan<byte> HorizontalScan => [0, 5, 10, 12, 1, 2, 8, 4, 6, 9, 3, 14, 13, 7, 11, 15];

    public static ReadOnlySpan<byte> VerticalScan => [0, 10, 2, 12, 5, 9, 4, 8, 1, 13, 6, 15, 14, 3, 11, 7];

    public static ReadOnlySpan<byte> LowScan => [0, 1, 4, 5, 2, 8, 6, 9, 3, 12, 10, 7, 13, 11, 14, 15];

    /// <summary>The low frequencies of both small chroma planes in one order, the second plane starts at 16. The number of free places belongs to the code, so the order ends at place 15.</summary>
    public static ReadOnlySpan<byte> LowScan420 => [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 17, 2, 18, 3, 19];

    public static ReadOnlySpan<byte> LowScan422 => [0, 0, 4, 20, 1, 17, 2, 18, 3, 19, 5, 21, 6, 22, 7, 23];

    /// <summary>Order of the coefficients 1 to 15 for the lowest bits, which are stored without a code.</summary>
    public static ReadOnlySpan<byte> PlainOrder => [5, 1, 6, 10, 12, 8, 14, 2, 4, 3, 7, 9, 13, 11, 15];

    /// <summary>Place of a low frequency of a macroblock in the coefficients of all its blocks.</summary>
    public static ReadOnlySpan<byte> LowPlaces => [0, 128, 64, 208, 32, 240, 48, 224, 16, 192, 80, 144, 112, 176, 96, 160];

    public static ReadOnlySpan<byte> LowPlaces420 => [0, 32, 16, 48];

    public static ReadOnlySpan<byte> LowPlaces422 => [0, 64, 16, 80, 32, 96, 48, 112];

    /// <summary>Start of the blocks of a macroblock in the order of the file: always four blocks that form a square.</summary>
    public static ReadOnlySpan<byte> Blocks => [0, 64, 16, 80, 128, 192, 144, 208, 32, 96, 48, 112, 160, 224, 176, 240];

    public static ReadOnlySpan<byte> Blocks420 => [0, 32, 16, 48];

    public static ReadOnlySpan<byte> Blocks422 => [0, 64, 16, 80, 32, 96, 48, 112];

    private static int[] BuildRuns()
    {
        ReadOnlySpan<byte> start = [1, 2, 3, 5, 7, 1, 2, 3, 5, 7, 1, 2, 3, 4, 5], more = [0, 0, 1, 1, 3, 0, 0, 1, 1, 2, 0, 0, 0, 0, 1];
        var codes = Codes5.Lookups[0];
        var runs = new int[15 << RunBits];
        for (int free = 1; free <= 14; free++)
            for (int next = 0; next < 1 << RunBits; next++)
            {
                int length = 0, run = 1;
                if (free < 5)
                {
                    // One bit for each step, the last step needs none.
                    while (run < free && (next & (1 << (RunBits - 1 - length++))) == 0) run++;
                }
                else
                {
                    int entry = codes[next << (8 - RunBits)], symbol = ((entry >> 8) & 255) + (free >= 11 ? 0 : free >= 7 ? 5 : 10);
                    length = entry & 255;
                    run = start[symbol] + ((next >> (RunBits - length - more[symbol])) & ((1 << more[symbol]) - 1));
                    length += more[symbol];
                }
                runs[(free << RunBits) | next] = (run << 8) | length;
            }
        // No place is free: only damaged files get here, the number leads out of the block.
        Array.Fill(runs, 16 << 8, 0, 1 << RunBits);
        return runs;
    }
}

/// <summary>The code tables for one number of symbols, ready for a lookup by the next 8 bits.</summary>
internal sealed class JpegXrCodes
{
    /// <summary>One table per code: length of the code in the lowest byte, then the symbol and the changes of both balances.</summary>
    public readonly int[][] Lookups;

    /// <summary>With more than two tables there is one balance for the step down and one for the step up.</summary>
    public readonly bool HasTwoBalances;

    public JpegXrCodes(sbyte[][] codes, sbyte[][] changes)
    {
        Lookups = new int[codes.Length][];
        HasTwoBalances = codes.Length > 2;
        for (int i = 0; i < codes.Length; i++)
        {
            var down = changes.Length == 0 ? null : changes[Math.Clamp(i - 1, 0, changes.Length - 1)];
            var up = changes.Length == 0 ? null : changes[Math.Clamp(i, 0, changes.Length - 1)];
            var lookup = Lookups[i] = new int[256];
            for (int symbol = 0; symbol < codes[i].Length / 2; symbol++)
            {
                int length = codes[i][(symbol * 2) + 1], free = 8 - length;
                int entry = length | (symbol << 8) | ((down?[symbol] ?? 0) & 255) << 16 | (up?[symbol] ?? 0) << 24;
                Array.Fill(lookup, entry, codes[i][symbol * 2] << free, 1 << free);
            }
        }
    }
}

/// <summary>A code that follows the picture: the balance of the symbols decides now and then which of its tables is used.</summary>
internal sealed class JpegXrAdaptiveCode(JpegXrCodes codes)
{
    private const int Limit = 8, Highest = 64;
    private int number;

    public int[] Lookup = codes.Lookups[0];
    public int Balance, SecondBalance;

    public void Reset()
    {
        number = codes.HasTwoBalances ? 1 : 0;
        Lookup = codes.Lookups[number];
        Balance = SecondBalance = 0;
    }

    public void Adapt()
    {
        int step = number > 0 && Balance < -Limit ? -1 : number < codes.Lookups.Length - 1 && (codes.HasTwoBalances ? SecondBalance : Balance) > Limit ? 1 : 0;
        if (step == 0)
        {
            Balance = Math.Clamp(Balance, -Highest, Highest);
            SecondBalance = Math.Clamp(SecondBalance, -Highest, Highest);
            return;
        }
        number += step;
        Lookup = codes.Lookups[number];
        Balance = SecondBalance = 0;
    }
}
