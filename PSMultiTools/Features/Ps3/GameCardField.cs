using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps3;

/// <summary>What was found in a chosen file.</summary>
internal sealed record GameCard(string Title, string Description, byte[]? Cover);

/// <summary>Picture, title and facts of the chosen game or package. Hidden while nothing is chosen.</summary>
public sealed partial class GameCardField : Field
{
    private int reading;

    public GameCardField() : base("") => IsVisible = false;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasCover))]
    public partial Bitmap? Cover { get; private set; }

    public bool HasCover => Cover is not null;

    [ObservableProperty]
    public partial string Title { get; private set; } = "";

    [ObservableProperty]
    public partial string Description { get; private set; } = "";

    /// <summary>True when the file could not be read. The description is the reason then.</summary>
    [ObservableProperty]
    public partial bool IsProblem { get; private set; }

    /// <summary>Reads a file on a worker thread and shows it. Only the last call counts.</summary>
    /// <returns>True when the file was read and is still the chosen one.</returns>
    internal async Task<bool> ShowAsync(string path, Func<GameCard?> read, string nothing)
    {
        int current = ++reading;
        if (!File.Exists(path) && !Directory.Exists(path)) { IsVisible = false; return false; }
        GameCard? card = null;
        string problem = nothing;
        try { card = await Task.Run(read); }
        catch (Exception ex)
        {
            if (ex is not UserException) AppLog.Error($"{path} could not be read", ex);
            problem = UserException.Describe(ex);
        }
        if (current != reading) return false;
        Title = card?.Title ?? Path.GetFileName(path);
        Description = card?.Description ?? problem;
        IsProblem = card is null;
        Cover = card?.Cover is { Length: > 0 } picture ? Decode(picture) : null;
        IsVisible = true;
        return card is not null;
    }

    private static Bitmap? Decode(byte[] data)
    {
        try
        {
            using var stream = new MemoryStream(data);
            return Bitmap.DecodeToWidth(stream, 320);
        }
        catch (Exception ex) when (ex is ArgumentException or InvalidOperationException or NullReferenceException) { return null; }
    }
}
