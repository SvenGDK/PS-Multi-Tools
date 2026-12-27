// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
#nullable disable

namespace PSMultiTools.Core.Sound.Atrac9;

/// <summary>
/// Decodes an ATRAC9 stream into PCM.
/// </summary>
internal class Atrac9Decoder
{
    /// <summary>
    /// The config data for the current ATRAC9 stream.
    /// </summary>
    public Atrac9Config Config { get; private set; }

    private Frame Frame { get; set; }
    private BitReader Reader { get; set; }
    private bool _initialized;

    /// <summary>
    /// Sets up the decoder to decode an ATRAC9 stream based on the information in <paramref name="configData"/>.
    /// </summary>
    /// <param name="configData">A 4-byte value containing information about the ATRAC9 stream.</param>
    public void Initialize(byte[] configData)
    {
        Config = new Atrac9Config(configData);
        Frame = new Frame(Config);
        Reader = new BitReader(null);
        _initialized = true;
    }

    /// <summary>
    /// Decodes one superframe. The samples are not rounded and have the range of 16-bit PCM.
    /// Changed for PS Multi Tools: the library itself writes 16-bit samples.
    /// </summary>
    public void Decode(byte[] atrac9Data, double[][] pcmOut)
    {
        if (!_initialized) throw new InvalidOperationException("Decoder must be initialized before decoding.");

        Reader.SetBuffer(atrac9Data);
        for (int i = 0; i < Config.FramesPerSuperframe; i++)
        {
            Frame.FrameIndex = i;
            DecodeFrame(Reader, Frame);
            int channelNum = 0;
            foreach (Block block in Frame.Blocks)
            {
                foreach (Channel channel in block.Channels)
                {
                    Array.Copy(channel.Pcm, 0, pcmOut[channelNum++], i * Config.FrameSamples, Config.FrameSamples);
                }
            }
            Reader.AlignPosition(8);
        }
    }

    private static void DecodeFrame(BitReader reader, Frame frame)
    {
        Unpack.UnpackFrame(reader, frame);

        foreach (Block block in frame.Blocks)
        {
            Quantization.DequantizeSpectra(block);
            Stereo.ApplyIntensityStereo(block);
            Quantization.ScaleSpectrum(block);
            BandExtension.ApplyBandExtension(block);
            ImdctBlock(block);
        }
    }

    private static void ImdctBlock(Block block)
    {
        foreach (Channel channel in block.Channels)
        {
            channel.Mdct.RunImdct(channel.Spectra, channel.Pcm);
        }
    }
}
