using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.MemoryCards;

/// <summary>A memory card in an image file. Every change is written to the file at once.</summary>
public sealed class ImageCard : IMemoryCard
{
    private readonly string path;
    private CardImage image;

    private ImageCard(string path, CardImage image) => (this.path, this.image) = (path, image);

    public string Name => Path.GetFileName(path);

    public string FilePath => path;

    public static ImageCard Open(string path) => new(Path.GetFullPath(path), CardImage.Open(path));

    /// <summary>Creates a formatted card. An existing file is replaced.</summary>
    public static ImageCard Create(string path, int megabytes, bool withEcc)
    {
        var card = new ImageCard(Path.GetFullPath(path), CardImage.Create(megabytes, withEcc, Now));
        card.image.Save(path);
        return card;
    }

    public Task<CardInfo> ReadInfoAsync(Operation operation)
        => Task.FromResult(new CardInfo { Size = image.Size, Free = image.FreeSpace, PageSize = CardImage.PageSize, PagesPerBlock = CardImage.PagesPerBlock, HasEcc = image.HasEcc });

    public Task<IReadOnlyList<CardEntry>> ListAsync(string folder, Operation operation) => Task.FromResult(image.List(folder));

    public Task ExtractAsync(CardEntry entry, string target, Operation operation)
    {
        OutputFile.WriteAllBytes(target, image.ReadFile(entry.Path));
        if (entry.Modified is { } time) File.SetLastWriteTimeUtc(target, DateTime.SpecifyKind(time, DateTimeKind.Utc));
        return Task.CompletedTask;
    }

    public Task AddAsync(IReadOnlyList<string> files, string folder, Operation operation) => ChangeAsync(() =>
    {
        for (int i = 0; i < files.Count; i++)
        {
            operation.Report(i, files.Count, T($"Adding {Path.GetFileName(files[i])}"));
            if (ByteSize.OfFile(files[i]) > image.Size) throw new UserException(T($"{Path.GetFileName(files[i])} is larger than the memory card."));
            image.WriteFile(CardPath.Join(CardPath.Clean(folder), Path.GetFileName(files[i])), File.ReadAllBytes(files[i]), Now);
        }
    });

    public Task CreateFolderAsync(string path, Operation operation) => ChangeAsync(() => image.CreateFolder(path, Now));

    public Task DeleteAsync(CardEntry entry, Operation operation) => ChangeAsync(() => image.Delete(entry.Path));

    public Task FormatAsync(Operation operation) => ChangeAsync(() => image = CardImage.Create((int)(image.Size >> 20), image.HasEcc, Now));

    public Task SaveImageAsync(string target, Operation operation)
    {
        image.Convert(CardImage.WantsEcc(target) ?? image.HasEcc).Save(target);
        return Task.CompletedTask;
    }

    /// <summary>The console and the adaptor store the time in UTC.</summary>
    private static DateTime Now => DateTime.UtcNow;

    /// <summary>Changes the image and saves it. After an error the state of the file counts again.</summary>
    private Task ChangeAsync(Action change)
    {
        try
        {
            change();
            image.Save(path);
        }
        catch
        {
            if (File.Exists(path)) image = CardImage.Open(path);
            throw;
        }
        return Task.CompletedTask;
    }
}
