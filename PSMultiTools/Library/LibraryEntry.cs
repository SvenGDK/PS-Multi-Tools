using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Library;

namespace PSMultiTools.Library;

/// <summary>A backup as a tile in the library.</summary>
public sealed partial class LibraryEntry : ObservableObject
{
    private const int CoverWidth = 320;
    private byte[]? shown;

    public LibraryEntry(LibraryItem item)
    {
        Item = item;
        Title = item.Title;
        SetCover(item.Cover);
    }

    public LibraryItem Item { get; }

    public override string ToString() => Title;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(Initials))]
    public partial string Title { get; set; }

    /// <summary>Id and size below the title.</summary>
    public string Subtitle => string.Join("  ", new[] { Item.Id, Item.Size > 0 ? ByteSize.Format(Item.Size) : "" }.Where(t => t.Length > 0));

    public string Format => T(Item.Format);

    /// <summary>Id, description and note are repeated here, because the item itself does not report changes.</summary>
    public string Id => Item.Id;

    public string? Description => Item.Description;

    public string? Note => Item.Note;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasCover))]
    public partial Bitmap? Cover { get; private set; }

    public bool HasCover => Cover is not null;

    /// <summary>True when the library has looked for a cover on the internet.</summary>
    internal bool HasAskedForCover { get; set; }

    /// <summary>Two letters shown when there is no cover.</summary>
    public string Initials => string.Concat(Title.Split(' ', StringSplitOptions.RemoveEmptyEntries).Where(w => char.IsLetterOrDigit(w[0])).Take(2).Select(w => char.ToUpperInvariant(w[0])));

    /// <summary>Shows a picture. Data that is not a picture is ignored.</summary>
    public void SetCover(byte[]? data)
    {
        if (data is not { Length: > 0 } || ReferenceEquals(data, shown)) return;
        shown = data;
        try
        {
            using var stream = new MemoryStream(data);
            Cover = Bitmap.DecodeToWidth(stream, CoverWidth, BitmapInterpolationMode.HighQuality);
        }
        catch (Exception ex) when (ex is ArgumentException or InvalidOperationException or NullReferenceException) { Core.App.AppLog.Info($"The cover of {Item.Path} is not a picture"); }
    }

    /// <summary>Reads title and texts again after the backup was changed.</summary>
    public void Refresh()
    {
        Title = Item.Title;
        SetCover(Item.Cover);
        OnPropertyChanged(string.Empty);
    }
}

/// <summary>Something that can be done with a library entry.</summary>
/// <param name="Icon">Name of the icon resource, or empty for an entry without one, for example a type that is not the current one.</param>
public sealed record LibraryAction(string Label, string Icon, Func<LibraryEntry, Task> Run)
{
    /// <summary>Shown as the large button.</summary>
    public bool IsPrimary { get; init; }

    /// <summary>Shown as a button below the details. The others are in the menu "More".</summary>
    public bool IsButton { get; init; }

    /// <summary>Starts a new group in the menu.</summary>
    public bool StartsGroup { get; init; }

    /// <summary>Entries of a sub-menu. <see cref="Run"/> is not used then.</summary>
    public IReadOnlyList<LibraryAction> Children { get; init; } = [];

    /// <summary>A sub-menu.</summary>
    public static LibraryAction Menu(string label, string icon, params IReadOnlyList<LibraryAction> children) => new(label, icon, _ => Task.CompletedTask) { Children = children };
}
