using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.MemoryCards;

/// <summary>A PS2 memory card: a real one in the adaptor of the PS3, or an image file. All paths use "/", "" is the root folder.</summary>
public interface IMemoryCard
{
    /// <summary>Name for the page: file name of the image or name of the adaptor.</summary>
    string Name { get; }

    Task<CardInfo> ReadInfoAsync(Operation operation);

    Task<IReadOnlyList<CardEntry>> ListAsync(string folder, Operation operation);

    /// <summary>Copies a file from the card to the computer. An existing file is replaced.</summary>
    Task ExtractAsync(CardEntry entry, string target, Operation operation);

    /// <summary>Copies files into a folder of the card. Files with the same name are replaced.</summary>
    Task AddAsync(IReadOnlyList<string> files, string folder, Operation operation);

    Task CreateFolderAsync(string path, Operation operation);

    /// <summary>Deletes a file, or a folder with everything inside.</summary>
    Task DeleteAsync(CardEntry entry, Operation operation);

    /// <summary>Deletes everything on the card.</summary>
    Task FormatAsync(Operation operation);

    /// <summary>Saves the complete card as an image file. Its extension tells for which program, see <see cref="CardImage.WantsEcc"/>.</summary>
    Task SaveImageAsync(string target, Operation operation);
}
