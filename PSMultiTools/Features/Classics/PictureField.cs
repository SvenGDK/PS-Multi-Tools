using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;
using PSMultiTools.Services;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Classics;

/// <summary>A picture with preview. The own picture counts before the one that was found on the disc.</summary>
public sealed partial class PictureField : Field
{
    private const int PreviewHeight = 110;
    private static readonly FileType Types = new(Mark("Pictures"), "*.png", "*.jpg", "*.jpeg", "*.webp", "*.bmp", "*.gif", "*.dds");
    private readonly int width, height;
    private readonly string emptyText;
    private byte[]? own;
    private byte[]? found;
    private byte[]? fallback;
    private int choice;
    private PictureMode mode = PictureMode.Fill;

    /// <param name="label">Name of the field.</param>
    /// <param name="width">Width in the package.</param>
    /// <param name="height">Height in the package.</param>
    /// <param name="emptyText">What is used without a picture.</param>
    public PictureField(string label, int width, int height, string emptyText) : base(label)
        => (this.width, this.height, this.emptyText, SourceText) = (width, height, emptyText, emptyText);

    /// <summary>The picture for the package, or null.</summary>
    public byte[]? Picture => own ?? found;

    public double PreviewWidth => (double)PreviewHeight * width / height;

    public string SizeText => $"{width} x {height}";

    /// <summary>Picture of the disc. It is used until the user chooses another one.</summary>
    public byte[]? Found
    {
        get => found;
        set
        {
            found = value;
            _ = ShowAsync();
        }
    }

    /// <summary>What the package contains without a picture from the disc or the user. Only shown, not returned by <see cref="Picture"/>.</summary>
    public byte[]? Fallback
    {
        get => fallback;
        set
        {
            fallback = value;
            _ = ShowAsync();
        }
    }

    /// <summary>How pictures with other proportions are fitted.</summary>
    public PictureMode Mode
    {
        get => mode;
        set
        {
            mode = value;
            _ = ShowAsync();
        }
    }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasPreview))]
    public partial Bitmap? Preview { get; private set; }

    public bool HasPreview => Preview is not null;

    /// <summary>File name or origin of the picture.</summary>
    [ObservableProperty]
    public partial string SourceText { get; private set; }

    /// <summary>True when there is an own picture that can be removed.</summary>
    [ObservableProperty]
    public partial bool HasOwn { get; private set; }

    public async Task<bool> UseFileAsync(string path)
    {
        Error = null;
        int version = ++choice;
        try
        {
            byte[] data = await Task.Run(() =>
            {
                byte[] file = File.ReadAllBytes(path);
                Pictures.SizeOf(file);
                return file;
            });
            // Another picture was chosen or removed meanwhile.
            if (version != choice) return true;
            own = data;
            OwnName = System.IO.Path.GetFileName(path);
            await ShowAsync();
            return true;
        }
        catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException)
        {
            if (version == choice) Error = UserException.Describe(ex);
            return false;
        }
    }

    private string OwnName { get; set; } = "";

    [RelayCommand]
    private async Task BrowseAsync()
    {
        if (await AppHost.Files.OpenFileAsync(Label, "classics.pictures", Types) is { } path) await UseFileAsync(path);
    }

    [RelayCommand]
    private Task RemoveAsync()
    {
        choice++;
        own = null;
        Error = null;
        return ShowAsync();
    }

    /// <summary>Shows the picture as it will be in the package.</summary>
    private async Task ShowAsync()
    {
        byte[]? picture = Picture ?? fallback;
        HasOwn = own is not null;
        SourceText = own is not null ? OwnName : found is not null ? T("From the disc") : emptyText;
        if (picture is null) { Preview = null; return; }
        var fit = mode;
        try
        {
            int previewWidth = (int)Math.Round(PreviewWidth * 2);
            byte[] small = await Task.Run(() => Pictures.ToPng(picture, previewWidth, PreviewHeight * 2, fit, withoutTransparency: true));
            if (ReferenceEquals(picture, Picture ?? fallback) && fit == mode) Preview = new Bitmap(new MemoryStream(small));
        }
        catch (UserException ex)
        {
            if (!ReferenceEquals(picture, Picture ?? fallback)) return;
            Preview = null;
            Error = ex.Message;
        }
    }
}
