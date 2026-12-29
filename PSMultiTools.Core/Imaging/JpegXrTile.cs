using System.Numerics;
using System.Runtime.CompilerServices;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Imaging;

/// <summary>The packets of a tile: one reader for everything, or one for each frequency band.</summary>
internal readonly record struct JpegXrReaders(JpegXrBitReader Dc, JpegXrBitReader? Low, JpegXrBitReader? High, JpegXrBitReader? Plain);

/// <summary>Reads the coefficients of the macroblocks in one tile column. The colors and a transparency that is stored between them have one object each.</summary>
internal sealed class JpegXrTile
{
    // Numbers of the adaptive codes. The high frequencies use the same eight kinds as the low ones, but with codes of their own.
    private const int ChromaGroups = 1, DcPattern = 2, DcLevel = 3, LowCodes = 5, HighCodes = 13, ChromaCodes = 3, LevelCodes = 6, CodeCount = 21;

    // What the next macroblocks need to know about a macroblock: DC, three low frequencies of the first line, three of the first column, pattern of the blocks.
    private const int Known = 8, KnownPattern = 7;

    private readonly JpegXrPlanes planes;
    private readonly JpegXrLayout layout;
    private readonly int channels, fullChannels, width;
    private readonly bool hasLow, hasHigh;

    private readonly JpegXrAdaptiveCode[] codes = new JpegXrAdaptiveCode[CodeCount];
    private readonly JpegXrAdaptiveCode patternCode, groupCode;
    private readonly JpegXrPlainBits dcBits = new(0), lowBits = new(1), highBits = new(2);

    // Order of the coefficients: the number of uses above the lowest byte, the position in the lowest byte.
    private readonly int[] lowScan = new int[16], chromaScan = new int[16], horizontalScan = new int[16], verticalScan = new int[16];

    private readonly int[] low, patterns;
    private readonly int[] found = new int[2];
    private readonly int[] ones = new int[2], zeros = new int[2], patternState = new int[2];
    private int allLowCount, noLowCount;

    private int[] above, current;
    private byte[] setsAbove, setsCurrent;
    private readonly JpegXrQuantizers dcSteps, lowSteps, highSteps;

    private JpegXrReaders readers;
    private int trimmedBits;
    private bool isFirstRow;

    /// <param name="withLow">False when the low frequencies are not needed and have a packet of their own.</param>
    /// <param name="withHigh">The same for the high frequencies.</param>
    public JpegXrTile(JpegXrPlanes planes, int width, bool withLow, bool withHigh)
    {
        (this.planes, layout, channels, this.width) = (planes, planes.Layout, planes.Channels, width);
        fullChannels = planes.HasSmallChroma ? 1 : channels;
        hasLow = withLow && planes.Bands != JpegXrBands.OnlyDc;
        hasHigh = withHigh && planes.Bands is JpegXrBands.All or JpegXrBands.NoPlainBits;
        ReadOnlySpan<byte> symbols = [5, 4, 8, 7, 7, 12, 6, 6, 12, 6, 6, 7, 7, 12, 6, 6, 12, 6, 6, 7, 7];
        for (int i = 0; i < CodeCount; i++)
            codes[i] = new JpegXrAdaptiveCode(symbols[i] switch { 4 => JpegXrTables.Codes4, 5 => JpegXrTables.Codes5, 6 => JpegXrTables.Codes6, 7 => JpegXrTables.Codes7,
                8 => JpegXrTables.Codes8, _ => JpegXrTables.Codes12 });
        patternCode = new JpegXrAdaptiveCode(HasSharedChroma ? JpegXrTables.Codes9 : JpegXrTables.Codes5);
        groupCode = new JpegXrAdaptiveCode(JpegXrTables.Codes5);

        (low, patterns) = (new int[channels * 16], new int[channels]);
        (above, current) = (new int[width * channels * Known], new int[width * channels * Known]);
        (setsAbove, setsCurrent) = (new byte[width], new byte[width]);
        (dcSteps, lowSteps, highSteps) = (new(channels), new(channels), new(channels));
    }

    /// <summary>The planes are luma and two chroma planes, which share some of their codes.</summary>
    private bool HasSharedChroma => layout is JpegXrLayout.Yuv420 or JpegXrLayout.Yuv422 or JpegXrLayout.Yuv444;

    /// <summary>Size of a step of the high frequencies of the first channel, the old filter needs it. Without this band it is a fixed value like in the decoder of Windows.</summary>
    public int HighStep(int set) => hasHigh ? highSteps.Steps[set * channels] : 1255;

    /// <summary>Starts with a new tile, everything that was learned is forgotten.</summary>
    /// <param name="trimmed">Number of the lowest bits that are not in the file.</param>
    public void Start(JpegXrReaders packets, int trimmed)
    {
        (readers, trimmedBits, isFirstRow) = (packets, trimmed, true);
        foreach (var code in codes) code.Reset();
        patternCode.Reset();
        groupCode.Reset();
        for (int i = 0; i < 16; i++)
            (lowScan[i], horizontalScan[i], verticalScan[i]) = (JpegXrTables.LowScan[i], JpegXrTables.HorizontalScan[i], JpegXrTables.VerticalScan[i]);
        dcBits.Reset(8);
        lowBits.Reset(4);
        highBits.Reset(0);
        (allLowCount, noLowCount) = (1, 1);
        ones.AsSpan().Fill(-4);
        zeros.AsSpan().Fill(4);
        patternState.AsSpan().Clear();
    }

    /// <summary>Reads the steps at the start of a tile. The colors and the transparency take turns, so there is one function for each band.</summary>
    public void ReadDcSteps()
    {
        if (planes.Dc is { } steps) dcSteps.CopyFrom(steps);
        else dcSteps.ReadSet(readers.Dc, 0, planes.IsScaled, isLow: true);
    }

    public void ReadLowSteps()
    {
        if (!hasLow) return;
        if (planes.Low is { } steps) lowSteps.CopyFrom(steps);
        else if (readers.Low!.ReadFlag()) lowSteps.CopyFrom(dcSteps);
        else lowSteps.ReadSets(readers.Low, planes.IsScaled, isLow: true);
    }

    public void ReadHighSteps()
    {
        if (!hasHigh) return;
        if (planes.High is { } steps) highSteps.CopyFrom(steps);
        else if (readers.High!.ReadFlag()) highSteps.CopyFrom(lowSteps);
        else highSteps.ReadSets(readers.High, planes.IsScaled, isLow: false);
    }

    /// <summary>Call this after each line of macroblocks.</summary>
    public void EndRow()
    {
        (above, current) = (current, above);
        (setsAbove, setsCurrent) = (setsCurrent, setsAbove);
        isFirstRow = false;
        if (readers.Dc.IsPastEnd || readers.Low is { IsPastEnd: true } || readers.High is { IsPastEnd: true })
            throw new UserException(T("The file ends too early. It is damaged or incomplete."));
    }

    /// <summary>Reads the next macroblock and writes its coefficients into the planes, which must be zero there.</summary>
    /// <param name="x">Number of the macroblock in the tile, all of them have to be read one after the other.</param>
    /// <param name="starts">Place of the macroblock in each plane.</param>
    /// <returns>The set of steps of the high frequencies.</returns>
    public int Read(int x, int[][] targets, ReadOnlySpan<int> starts)
    {
        // The codes adapt at every 16th macroblock and at the end of the line.
        bool isStart = (x & 15) == 0, adapts = isStart || x == width - 1;
        var (lowSet, highSet) = ReadDc(adapts);
        if (hasLow)
        {
            if (readers.Low != readers.Dc) lowSet = ReadSet(readers.Low!, lowSteps);
            ReadLow(isStart, adapts);
        }
        PredictLow(x, lowSet);
        Scale(targets, starts, lowSet);
        if (hasHigh)
        {
            if (readers.High != readers.Dc) highSet = ReadSet(readers.High!, highSteps);
            if (highSteps is { IndexBits: 0, Sets: > 1 }) highSet = lowSet;
            int direction = FindHighDirection();
            ReadHigh(x, targets, starts, highSet, direction == 1 ? verticalScan : horizontalScan, isStart, adapts);
            PredictHigh(targets, starts, direction);
        }
        Remember(x, lowSet);
        return highSet;
    }

    private static int ReadSet(JpegXrBitReader reader, JpegXrQuantizers steps)
    {
        int set = steps.IndexBits > 0 && reader.ReadFlag() ? reader.Read(steps.IndexBits) + 1 : 0;
        return set < steps.Sets ? set : throw Damaged();
    }

    private static UserException Damaged() => new(T("The picture is damaged."));

    private static int ReadSymbol(JpegXrBitReader reader, JpegXrAdaptiveCode code)
    {
        reader.Refill();
        int entry = code.Lookup[reader.Bits >> 56];
        reader.Read(entry & 255);
        code.Balance += (sbyte)(entry >> 16);
        return (entry >> 8) & 255;
    }

    private (int LowSet, int HighSet) ReadDc(bool adapts)
    {
        var reader = readers.Dc;
        low.AsSpan().Clear();
        int lowSet = hasLow && readers.Low == reader ? ReadSet(reader, lowSteps) : 0, highSet = hasHigh && readers.High == reader ? ReadSet(reader, highSteps) : 0;

        found.AsSpan().Clear();
        if (HasSharedChroma)
        {
            int pattern = ReadSymbol(reader, codes[DcPattern]);
            low[0] = ReadDcValue(reader, (pattern & 4) != 0, 0, DcLevel);
            low[16] = ReadDcValue(reader, (pattern & 2) != 0, 1, DcLevel + 1);
            low[32] = ReadDcValue(reader, (pattern & 1) != 0, 1, DcLevel + 1);
        }
        else
            for (int channel = 0; channel < channels; channel++) low[channel * 16] = ReadDcValue(reader, reader.ReadFlag(), channel == 0 ? 0 : 1, DcLevel);
        dcBits.Update(layout, channels, found);

        if (adapts)
        {
            codes[DcLevel].Adapt();
            codes[DcLevel + 1].Adapt();
        }
        return (lowSet, highSet);
    }

    private int ReadDcValue(JpegXrBitReader reader, bool isLarge, int kind, int code)
    {
        int value = 0, count = dcBits.Count[kind];
        if (isLarge)
        {
            int symbol = ReadSymbol(reader, codes[code]);
            value = (symbol < 6 ? JpegXrTables.LevelStart[symbol] + reader.Read(JpegXrTables.LevelBits[symbol]) : ReadLargeLevel(reader)) - 1;
            found[kind]++;
        }
        value = (value << count) | reader.Read(count);
        return value != 0 && reader.ReadFlag() ? -value : value;
    }

    private static int ReadLargeLevel(JpegXrBitReader reader)
    {
        int count = reader.Read(4) + 4;
        if (count == 19)
        {
            count += reader.Read(2);
            if (count == 22) count += reader.Read(3);
        }
        return 2 + (1 << count) + reader.Read(count);
    }

    private void ReadLow(bool isStart, bool adapts)
    {
        var reader = readers.Low!;
        if (isStart)
        {
            ResetUses(lowScan);
            if (planes.HasSmallChroma)
            {
                // The order of the small chroma planes never changes: the numbers of uses are far apart.
                var order = layout == JpegXrLayout.Yuv420 ? JpegXrTables.LowScan420 : JpegXrTables.LowScan422;
                for (int i = 0; i < 16; i++) chromaScan[i] = ((16 - i) << 16) | order[i];
            }
        }
        int parts = planes.HasSmallChroma ? 2 : channels, pattern = 0;
        if (HasSharedChroma) pattern = ReadLowPattern(reader, parts);
        else
            for (int channel = 0; channel < channels; channel++) pattern |= reader.Read(1) << channel;

        found.AsSpan().Clear();
        for (int part = 0; part < parts; part++, pattern >>= 1)
        {
            int kind = part == 0 ? 0 : 1, count = lowBits.Count[kind];
            if (part == 0 || !planes.HasSmallChroma)
            {
                if ((pattern & 1) != 0) found[kind] += ReadBlock(reader, low, part * 16, 1, 1, lowScan, LowCodes + (kind * ChromaCodes));
                if (count > 0)
                    for (int i = 1; i < 16; i++) AddPlainBits(reader, ref low[(part * 16) + i], count);
                continue;
            }

            // The low frequencies of both small chroma planes take turns. The number of free places behind them belongs to the code, so they end at place 15.
            int perChannel = layout == JpegXrLayout.Yuv420 ? 4 : 8;
            if ((pattern & 1) != 0) found[kind] += ReadBlock(reader, low, 16, 1, 18 - (2 * perChannel), chromaScan, LowCodes + ChromaCodes);
            if (count > 0)
                for (int i = 1; i < perChannel; i++)
                {
                    AddPlainBits(reader, ref low[16 + i], count);
                    AddPlainBits(reader, ref low[32 + i], count);
                }
        }
        lowBits.Update(layout, channels, found);

        if (!adapts) return;
        for (int i = LowCodes; i < HighCodes; i++) codes[i].Adapt();
    }

    /// <summary>Tells which planes have low frequencies with a code, one bit for each. Both small chroma planes count as one.</summary>
    private int ReadLowPattern(JpegXrBitReader reader, int parts)
    {
        int all = (1 << parts) - 1, pattern = 0;
        if (noLowCount <= 0 || allLowCount < 0)
        {
            if (reader.ReadFlag())
            {
                int more = reader.Read(parts - 1);
                pattern = more == 0 ? 1 : (more * 2) + reader.Read(1);
            }
            if (allLowCount < noLowCount) pattern = all - pattern;
        }
        else pattern = reader.Read(parts);
        allLowCount = Math.Clamp(allLowCount + (pattern == all ? -3 : 1), -8, 7);
        noLowCount = Math.Clamp(noLowCount + (pattern == 0 ? -3 : 1), -8, 7);
        return pattern;
    }

    private static void AddPlainBits(JpegXrBitReader reader, ref int value, int count)
    {
        int more = reader.Read(count);
        if (value > 0) value = (value << count) + more;
        else if (value < 0) value = (value << count) - more;
        else value = more != 0 && reader.ReadFlag() ? -more : more;
    }

    private static void ResetUses(int[] scan)
    {
        // The first place never moves. The others start with an advantage that shrinks with their number.
        scan[0] = (short.MaxValue << 8) | (scan[0] & 255);
        for (int i = 1; i < 16; i++) scan[i] = ((34 - (2 * i)) << 8) | (scan[i] & 255);
    }

    /// <summary>
    /// Reads the coefficients of a block that are not zero and counts them. It works on copies of the state of the reader, most of the time is spent here.
    /// </summary>
    /// <param name="step">Size of a step, it is multiplied with each value.</param>
    /// <param name="position">The first place that can have a value.</param>
    /// <param name="scan">Order of the places, it follows the picture.</param>
    /// <param name="firstCode">The code for the first symbol, two others and the ones for the levels follow it.</param>
    private int ReadBlock(JpegXrBitReader reader, int[] target, int start, int step, int position, int[] scan, int firstCode)
    {
        reader.Refill();
        ulong bits = reader.Bits;
        int count = reader.Count;
        var runs = JpegXrTables.Runs;
        int levelCode = firstCode < HighCodes ? LowCodes + LevelCodes : HighCodes + LevelCodes;

        // Bits of the first symbol: 1 no zeros before the coefficient, 2 the level is 2 or more. The rest tells what follows: 0 nothing, odd the next place, even a run of zeros.
        var code = codes[firstCode];
        int entry = code.Lookup[bits >> 56], symbol = (entry >> 8) & 255;
        bits <<= entry & 255;
        count -= entry & 255;
        code.Balance += (sbyte)(entry >> 16);
        code.SecondBalance += entry >> 24;
        int next = symbol >> 2, context = symbol & next & 1, number = 0;
        bool hasRun = (symbol & 1) == 0, isLarge = (symbol & 2) != 0;

        while (true)
        {
            int sign = (int)((long)bits >> 63), value = (step ^ sign) - sign;
            bits <<= 1;
            count--;
            if (isLarge)
            {
                code = codes[levelCode + context];
                entry = code.Lookup[bits >> 56];
                symbol = (entry >> 8) & 255;
                bits <<= entry & 255;
                count -= entry & 255;
                code.Balance += (sbyte)(entry >> 16);
                if (symbol < 6)
                {
                    int more = JpegXrTables.LevelBits[symbol];
                    value *= JpegXrTables.LevelStart[symbol] + (int)(bits >> 1 >> (63 - more));
                    bits <<= more;
                    count -= more;
                }
                else
                {
                    (reader.Bits, reader.Count) = (bits, count);
                    value *= ReadLargeLevel(reader);
                    reader.Refill();
                    (bits, count) = (reader.Bits, reader.Count);
                }
            }
            if (hasRun)
            {
                // Only the first run is stored behind its coefficient.
                entry = runs[((15 - position) << JpegXrTables.RunBits) | (int)(bits >> (64 - JpegXrTables.RunBits))];
                bits <<= entry & 255;
                count -= entry & 255;
                position += entry >> 8;
                if (position > 15) throw Damaged();
                hasRun = false;
            }

            entry = scan[position] + 256;
            target[start + (entry & 255)] = value;
            int before = scan[position - 1];
            if (entry > (before | 255)) (scan[position], scan[position - 1]) = (before, entry);
            else scan[position] = entry;
            position++;
            number++;
            if (next == 0) break;

            // The rest of the loop needs less than 24 bits, large levels fill up on their own.
            if (count < 24)
            {
                (reader.Bits, reader.Count) = (bits, count);
                reader.Refill();
                (bits, count) = (reader.Bits, reader.Count);
            }
            if (position > 15) throw Damaged();
            if ((next & 1) == 0)
            {
                entry = runs[((15 - position) << JpegXrTables.RunBits) | (int)(bits >> (64 - JpegXrTables.RunBits))];
                bits <<= entry & 255;
                count -= entry & 255;
                position += entry >> 8;
                if (position > 15) throw Damaged();
            }
            if (position < 14)
            {
                code = codes[firstCode + 1 + context];
                entry = code.Lookup[bits >> 56];
                symbol = (entry >> 8) & 255;
                bits <<= entry & 255;
                count -= entry & 255;
                code.Balance += (sbyte)(entry >> 16);
                code.SecondBalance += entry >> 24;
            }
            else if (position == 14)
            {
                // Only one more place is left: 0 nothing follows, 10 the last place follows, 11 this level is large and one more bit tells whether the last place follows.
                int length = (long)bits >= 0 ? 1 : (bits & (1UL << 62)) == 0 ? 2 : 3;
                symbol = length == 1 ? 0 : length == 2 ? 2 : 1 + (int)((bits >> 60) & 2);
                bits <<= length;
                count -= length;
            }
            else
            {
                symbol = (int)(bits >> 63);
                bits <<= 1;
                count--;
            }
            next = symbol >> 1;
            context &= next;
            isLarge = (symbol & 1) != 0;
        }
        (reader.Bits, reader.Count) = (bits, count);
        return number;
    }

    /// <summary>Reads the lowest bits of all coefficients of a block, they are stored without a code.</summary>
    private static void ReadPlainBits(JpegXrBitReader reader, Span<int> block, int step, int length)
    {
        ulong bits = reader.Bits;
        int count = reader.Count;
        foreach (byte place in JpegXrTables.PlainOrder)
        {
            if (count <= length)
            {
                (reader.Bits, reader.Count) = (bits, count);
                reader.Refill();
                (bits, count) = (reader.Bits, reader.Count);
            }
            ref int value = ref block[place];
            int more = (int)(bits >> (64 - length));
            bits <<= length;
            count -= length;
            if (value > 0) value += more * step;
            else if (value < 0) value -= more * step;
            else if (more != 0)
            {
                // Only coefficients that were zero have a sign here.
                int sign = (int)((long)bits >> 63);
                bits <<= 1;
                count--;
                value = ((more ^ sign) - sign) * step;
            }
        }
        (reader.Bits, reader.Count) = (bits, count);
    }

    private void ReadHigh(int x, int[][] targets, ReadOnlySpan<int> starts, int highSet, int[] scan, bool isStart, bool adapts)
    {
        if (isStart)
        {
            ResetUses(horizontalScan);
            ResetUses(verticalScan);
        }
        ReadPatterns();
        PredictPatterns(x);

        var reader = readers.High!;
        found.AsSpan().Clear();
        for (int channel = 0; channel < channels; channel++)
        {
            int kind = channel == 0 ? 0 : 1, count = highBits.Count[kind], plain = readers.Plain is null ? 0 : count - trimmedBits, number = 0;
            int step = highSteps.Steps[(highSet * channels) + channel], start = starts[channel], pattern = patterns[channel];
            var target = targets[channel];
            var blocks = channel < fullChannels ? JpegXrTables.Blocks : layout == JpegXrLayout.Yuv420 ? JpegXrTables.Blocks420 : JpegXrTables.Blocks422;
            foreach (byte block in blocks)
            {
                if ((pattern & 1) != 0) number += ReadBlock(reader, target, start + block, step << count, 1, scan, HighCodes + (kind * ChromaCodes));
                pattern >>= 1;
                if (plain > 0) ReadPlainBits(readers.Plain!, target.AsSpan(start + block, 16), step << trimmedBits, plain);
            }
            found[kind] += number;
        }
        highBits.Update(layout, channels, found);

        if (!adapts) return;
        patternCode.Adapt();
        groupCode.Adapt();
        for (int i = HighCodes; i < CodeCount; i++) codes[i].Adapt();
    }

    /// <summary>Reads which blocks have high frequencies with a code. The bits still have to be compared with the neighbors.</summary>
    private void ReadPatterns()
    {
        var reader = readers.High!;
        int parts = HasSharedChroma ? 1 : channels;
        patterns.AsSpan().Clear();
        for (int part = 0; part < parts; part++)
        {
            int groups = ReadChoice(reader, ReadSymbol(reader, groupCode));
            for (int group = 0; group < 4; group++)
            {
                if ((groups & (1 << group)) == 0) continue;
                int kind = ReadSymbol(reader, patternCode) + 1, chroma = 0;
                if (kind >= 6)
                {
                    chroma = reader.ReadFlag() ? 1 : reader.ReadFlag() ? 2 : 3;
                    if (kind == 9) kind += reader.ReadFlag() ? 0 : reader.ReadFlag() ? 1 : 2;
                    kind -= 6;
                }
                patterns[part] |= kind switch
                {
                    1 => 1 << reader.Read(2),
                    2 => reader.ReadFlag() ? 12 : 3,
                    3 => reader.Read(2) switch { 0 => 5, 1 => 6, 2 => 9, _ => 10 },
                    4 => 15 ^ (8 >> reader.Read(2)),
                    5 => 15,
                    _ => 0,
                } << (group * 4);
                if ((chroma & 1) != 0) patterns[1] |= ReadChromaPattern(reader, group);
                if ((chroma & 2) != 0) patterns[2] |= ReadChromaPattern(reader, group);
            }
        }
    }

    /// <summary>Reads four bits of which the given number is set.</summary>
    private static int ReadChoice(JpegXrBitReader reader, int count)
    {
        switch (count)
        {
            case 0: return 0;
            case 1: return 1 << reader.Read(2);
            case 2:
                int pair = reader.Read(2);
                return pair == 0 ? 3 : pair == 1 ? 5 : pair == 2 ? (reader.ReadFlag() ? 9 : 6) : reader.ReadFlag() ? 12 : 10;
            case 3: return 15 ^ (1 << reader.Read(2));
            default: return 15;
        }
    }

    private int ReadChromaPattern(JpegXrBitReader reader, int group)
    {
        if (layout == JpegXrLayout.Yuv444) return ReadChoice(reader, ReadSymbol(reader, codes[ChromaGroups]) + 1) << (group * 4);
        if (layout == JpegXrLayout.Yuv420) return 1 << group;
        // One of two blocks that lie below each other, or both. The groups 0 and 1 are the upper half, 2 and 3 the lower one.
        int blocks = reader.ReadFlag() ? 1 : reader.ReadFlag() ? 4 : 5;
        return blocks << ((group & 1) + ((group & 2) * 2));
    }

    /// <summary>Turns the differences into the patterns: how much the blocks change decides whether they are compared with their neighbors.</summary>
    private void PredictPatterns(int x)
    {
        int here = (x * channels * Known) + KnownPattern;
        for (int channel = 0; channel < channels; channel++, here += Known)
        {
            int kind = channel == 0 ? 0 : 1, pattern = patterns[channel];
            // Number of blocks that count as one, the bit of the neighbor at the left and the one of the neighbor above.
            var (weight, leftBit, aboveBit) = channel < fullChannels ? (1, 5, 10) : layout == JpegXrLayout.Yuv420 ? (4, 1, 2) : (2, 1, 6);
            if (patternState[kind] == 0)
            {
                pattern ^= x > 0 ? (current[here - (channels * Known)] >> leftBit) & 1 : isFirstRow ? 1 : (above[here] >> aboveBit) & 1;
                pattern ^= 2 & (pattern << 1);
                if (weight == 1)
                {
                    pattern ^= 0x10 & (pattern << 3);
                    pattern ^= 0x20 & (pattern << 1);
                    pattern ^= (pattern & 0x33) << 2;
                    pattern ^= (pattern & 0xCC) << 6;
                    pattern ^= (pattern & 0x3300) << 2;
                }
                else
                {
                    pattern ^= (pattern & 3) << 2;
                    if (weight == 2)
                    {
                        pattern ^= (pattern & 0xC) << 2;
                        pattern ^= (pattern & 0x30) << 2;
                    }
                }
            }
            else if (patternState[kind] == 2) pattern ^= 0xFFFF >> (16 - (16 / weight));
            patterns[channel] = pattern;

            const int Usual = 3;
            int count = BitOperations.PopCount((uint)pattern & 0xFFFF) * weight;
            ones[kind] = Math.Clamp(ones[kind] + count - Usual, -16, 15);
            zeros[kind] = Math.Clamp(zeros[kind] + 16 - count - Usual, -16, 15);
            patternState[kind] = ones[kind] < 0 ? ones[kind] < zeros[kind] ? 1 : 2 : zeros[kind] < 0 ? 2 : 0;
        }
    }

    // Math.Abs fails for the smallest number, which damaged files can have.
    private static int Abs(int value) => (value ^ (value >> 31)) - (value >> 31);

    /// <summary>Adds what the neighbors tell about the DC and about some low frequencies.</summary>
    private void PredictLow(int x, int lowSet)
    {
        int here = x * channels * Known, left = here - (channels * Known);
        int from = x == 0 ? isFirstRow ? 3 : 1 : isFirstRow ? 0 : FindDirection(here, left);
        bool lowFromAbove = from == 1 && lowSet == setsAbove[x], lowFromLeft = from == 0 && lowSet == setsCurrent[x - 1];

        for (int channel = 0; channel < channels; channel++, here += Known, left += Known)
        {
            var values = low.AsSpan(channel * 16, 16);
            bool isSmall = channel >= fullChannels;
            if (from == 0) values[0] += current[left];
            else if (from == 1) values[0] += above[here];
            else if (from == 2) values[0] += (current[left] + above[here] + (isSmall ? 1 : 0)) >> 1;

            if (!isSmall)
            {
                if (lowFromAbove)
                {
                    values[4] += above[here + 4];
                    values[8] += above[here + 5];
                    values[12] += above[here + 6];
                }
                else if (lowFromLeft)
                {
                    values[1] += current[left + 1];
                    values[2] += current[left + 2];
                    values[3] += current[left + 3];
                }
            }
            else if (layout == JpegXrLayout.Yuv420)
            {
                if (lowFromAbove) values[2] += above[here + 2];
                else if (lowFromLeft) values[1] += current[left + 1];
            }
            else if (lowFromLeft)
            {
                values[4] += current[left + 5];
                values[1] += current[left + 1];
                values[5] += current[left + 3];
            }
            else if (from == 1)
            {
                if (lowFromAbove)
                {
                    values[4] += above[here + 5];
                    values[2] += above[here + 4];
                }
                values[6] += values[2];
            }
        }
    }

    /// <summary>Compares the DC values around the macroblock. 0: the one at the left fits, 1: the one above, 2: both.</summary>
    private int FindDirection(int here, int left)
    {
        int horizontal = Abs(above[left] - current[left]), vertical = Abs(above[left] - above[here]);
        if (layout is not (JpegXrLayout.Gray or JpegXrLayout.Separate))
        {
            int scale = layout switch { JpegXrLayout.Yuv420 => 8, JpegXrLayout.Yuv422 => 4, _ => 2 };
            (horizontal, vertical) = (horizontal * scale, vertical * scale);
            for (int channel = 1; channel <= 2; channel++)
            {
                left += Known;
                here += Known;
                horizontal += Abs(above[left] - current[left]);
                vertical += Abs(above[left] - above[here]);
            }
        }
        return Weigh(horizontal, vertical);
    }

    /// <summary>Tells from the low frequencies whether the high ones resemble those of the block at the left (0), above (1) or none (2).</summary>
    private int FindHighDirection()
    {
        int horizontal = Abs(low[1]) + Abs(low[2]) + Abs(low[3]), vertical = Abs(low[4]) + Abs(low[8]) + Abs(low[12]);
        if (layout is not (JpegXrLayout.Gray or JpegXrLayout.Separate))
            for (int start = 16; start <= 32; start += 16)
            {
                horizontal += Abs(low[start + 1]);
                vertical += Abs(low[start + (planes.HasSmallChroma ? 2 : 4)]);
                if (layout != JpegXrLayout.Yuv422) continue;
                horizontal += Abs(low[start + 5]);
                vertical += Abs(low[start + 6]);
            }
        return Weigh(horizontal, vertical);
    }

    private static int Weigh(int horizontal, int vertical) => horizontal * 4 < vertical ? 1 : vertical * 4 < horizontal ? 0 : 2;

    /// <summary>Writes the DC and the low frequencies in their real size.</summary>
    private void Scale(int[][] targets, ReadOnlySpan<int> starts, int lowSet)
    {
        for (int channel = 0; channel < channels; channel++)
        {
            var target = targets[channel];
            int start = starts[channel];
            target[start] = low[channel * 16] * dcSteps.Steps[channel];
            if (!hasLow) continue;
            int step = lowSteps.Steps[(lowSet * channels) + channel];
            var places = channel < fullChannels ? JpegXrTables.LowPlaces : layout == JpegXrLayout.Yuv420 ? JpegXrTables.LowPlaces420 : JpegXrTables.LowPlaces422;
            var values = low.AsSpan(channel * 16, places.Length);
            for (int i = 1; i < places.Length; i++) target[start + places[i]] = values[i] * step;
        }
    }

    /// <summary>Adds three high frequencies of the neighbor to each block. Only blocks inside of the macroblock are neighbors.</summary>
    private void PredictHigh(int[][] targets, ReadOnlySpan<int> starts, int direction)
    {
        if (direction == 2) return;
        for (int channel = 0; channel < channels; channel++)
        {
            bool isSmall = channel >= fullChannels;
            int down = isSmall && layout == JpegXrLayout.Yuv420 ? 2 : 4, column = down * 16, size = (isSmall ? 2 : 4) * column;
            var values = targets[channel].AsSpan(starts[channel], size);
            if (direction == 1)
            {
                for (int at = 16; at < size; at += 16)
                {
                    if (at % column == 0) continue;
                    values[at + 2] += values[at - 16 + 2];
                    values[at + 10] += values[at - 16 + 10];
                    values[at + 9] += values[at - 16 + 9];
                }
            }
            else
                for (int at = column; at < size; at += 16)
                {
                    values[at + 1] += values[at - column + 1];
                    values[at + 5] += values[at - column + 5];
                    values[at + 6] += values[at - column + 6];
                }
        }
    }

    private void Remember(int x, int lowSet)
    {
        setsCurrent[x] = (byte)lowSet;
        for (int channel = 0; channel < channels; channel++)
        {
            var values = low.AsSpan(channel * 16, 16);
            var known = current.AsSpan(((x * channels) + channel) * Known, Known);
            (known[KnownPattern], known[0], known[1], known[2]) = (patterns[channel], values[0], values[1], values[2]);
            if (channel < fullChannels) (known[3], known[4], known[5], known[6]) = (values[3], values[4], values[8], values[12]);
            else (known[3], known[4], known[5]) = (values[5], values[6], values[4]);
        }
    }
}

/// <summary>Number of the lowest bits that a band stores without a code, one for luma and one for the other planes. It follows the number of coefficients.</summary>
internal sealed class JpegXrPlainBits(int band)
{
    public readonly int[] Count = new int[2];
    private readonly int[] state = new int[2];

    private static ReadOnlySpan<byte> LumaWeights => [240, 12, 1];
    private static ReadOnlySpan<byte> Weights420 => [120, 37, 2];
    private static ReadOnlySpan<byte> Weights422 => [120, 18, 1];

    /// <summary>For each band one weight for every number of channels.</summary>
    private static ReadOnlySpan<byte> Weights =>
    [
        0, 240, 120, 80, 60, 48, 40, 34, 30, 27, 24, 22, 20, 18, 17, 16,
        0, 12, 6, 4, 3, 2, 2, 2, 2, 1, 1, 1, 1, 1, 1, 1,
        0, 16, 8, 5, 4, 3, 3, 2, 2, 2, 2, 1, 1, 1, 1, 1,
    ];

    public void Reset(int count)
    {
        Count.AsSpan().Fill(count);
        state.AsSpan().Clear();
    }

    public void Update(JpegXrLayout layout, int channels, ReadOnlySpan<int> found)
    {
        Update(0, found[0] * LumaWeights[band]);
        if (layout == JpegXrLayout.Gray) return;
        Update(1, layout switch
        {
            JpegXrLayout.Yuv420 => found[1] * Weights420[band],
            JpegXrLayout.Yuv422 => found[1] * Weights422[band],
            _ => (found[1] * Weights[(band * 16) + channels - 1]) >> (band == 2 ? 4 : 0),
        });
    }

    private void Update(int kind, int mean)
    {
        const int Usual = 70, Limit = 8;
        int change = (mean - Usual) >> 2;
        if (change <= -8)
        {
            state[kind] += Math.Max(change + 4, -16);
            if (state[kind] >= -Limit) return;
            state[kind] = Count[kind] == 0 ? -Limit : 0;
            if (Count[kind] > 0) Count[kind]--;
        }
        else if (change >= 8)
        {
            state[kind] += Math.Min(change - 4, 15);
            if (state[kind] <= Limit) return;
            state[kind] = Count[kind] >= 15 ? Limit : 0;
            if (Count[kind] < 15) Count[kind]++;
        }
    }
}
