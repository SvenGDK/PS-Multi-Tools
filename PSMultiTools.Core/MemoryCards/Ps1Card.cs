using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.MemoryCards;

/// <summary>
/// Saves a PS1 memory card in the adaptor as image. ps3mca-ps1 does the work. Writing is not offered: the program sends no checksums, so cards refuse the data.
/// </summary>
public static class Ps1Card
{
    /// <summary>1024 frames with 128 bytes.</summary>
    private const int CardSize = 1024 * 128;

    public static async Task SaveImageAsync(string target, Operation operation)
    {
        var tool = ExternalTool.Bundled("ps3mca-ps1");
        string folder = Path.Combine(AppPaths.CacheFolder("Ps1Card"), Guid.NewGuid().ToString("N"));
        Folders.Create(folder);
        try
        {
            operation.Begin(T("Reading the PS1 memory card. This takes about two minutes."));
            // The program always writes into its working folder and ends without error code when it fails.
            var run = await tool.RunAsync(["r"], operation, new ToolRunOptions { WorkingDirectory = folder }).ConfigureAwait(false);
            string? image = Directory.EnumerateFiles(folder, "*.mcd").FirstOrDefault();
            if (image is null || ByteSize.OfFile(image) != CardSize)
                throw new UserException(Sentences(T($"The PS1 memory card could not be read. Check the adaptor, its driver and the card."), run.LastLine));
            OutputFile.WriteAllBytes(target, await File.ReadAllBytesAsync(image, operation.Token).ConfigureAwait(false));
        }
        finally { Directory.Delete(folder, recursive: true); }
    }
}
