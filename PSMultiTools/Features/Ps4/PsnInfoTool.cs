using System.Collections.ObjectModel;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Library;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Ps4;

/// <summary>Shows the PlayStation Store entry of a package: picture, text, category and product code.</summary>
public sealed partial class PsnInfoTool : ToolViewModel
{
    private CancellationTokenSource? loading;

    public PsnInfoTool()
    {
        Stores = new ObservableCollection<Ps4Store>(Ps4StorePage.Stores);
        Store = Stores[0];
    }

    public ObservableCollection<Ps4Store> Stores { get; }

    [ObservableProperty]
    [NotifyCanExecuteChangedFor(nameof(LoadCommand))]
    public partial string ContentId { get; set; } = "";

    [ObservableProperty]
    public partial Ps4Store Store { get; set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasEntry), nameof(Name), nameof(Description), nameof(Category), nameof(HasCategory), nameof(Price), nameof(HasPrice),
        nameof(Sku), nameof(Platforms), nameof(HasPlatforms), nameof(Released), nameof(HasReleased), nameof(Publisher), nameof(HasPublisher), nameof(Genres), nameof(HasGenres))]
    public partial Ps4StoreEntry? Entry { get; private set; }

    public bool HasEntry => Entry is not null;

    // Flat values, so the view never binds through a null Entry.
    public string Name => Entry?.Name ?? "";
    public string Description => Entry?.Description ?? "";
    public string Category => Entry?.Category ?? "";
    public bool HasCategory => Category.Length > 0;
    public string Price => Entry?.Price ?? "";
    public bool HasPrice => Price.Length > 0;
    public string Sku => Entry?.Sku ?? "";
    public string Platforms => Entry?.Platforms ?? "";
    public bool HasPlatforms => Platforms.Length > 0;
    public string Released => Entry?.Released ?? "";
    public bool HasReleased => Released.Length > 0;
    public string Publisher => Entry?.Publisher ?? "";
    public bool HasPublisher => Publisher.Length > 0;
    public string Genres => Entry?.Genres ?? "";
    public bool HasGenres => Genres.Length > 0;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasPicture))]
    public partial Bitmap? Picture { get; private set; }

    public bool HasPicture => Picture is not null;

    [ObservableProperty]
    public partial bool IsLoading { get; private set; }

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasMessage))]
    public partial string? Message { get; private set; }

    public bool HasMessage => Message is not null;

    /// <summary>Opens the store entry of a content ID.</summary>
    public void Show(string contentId, string? title)
    {
        ContentId = contentId.Trim();
        if (Ps4StorePage.IsContentId(ContentId)) { Store = Ps4StorePage.StoreFor(ContentId); _ = LoadAsync(); }
        else Message = title is { Length: > 0 } ? T($"{title} has no content ID, so it cannot be looked up in the store.") : null;
    }

    public override void UseFiles(IReadOnlyList<string> files)
    {
        var path = files.FirstOrDefault(f => File.Exists(f));
        if (path is null) return;
        try
        {
            using var package = Core.Packages.Ps4Package.Open(path);
            Show(package.ContentId, package.ReadSfo()?.Text("TITLE"));
        }
        catch (Exception ex) when (ex is UserException or IOException) { Message = UserException.Describe(ex); }
    }

    private bool CanLoad => Ps4StorePage.IsContentId(ContentId.Trim());

    partial void OnStoreChanged(Ps4Store value)
    {
        if (HasEntry || HasMessage) _ = LoadAsync();
    }

    [RelayCommand(CanExecute = nameof(CanLoad))]
    private async Task LoadAsync()
    {
        if (loading is { } running) await running.CancelAsync();
        var token = (loading = new CancellationTokenSource()).Token;
        Entry = null;
        Picture = null;
        Message = null;
        IsLoading = true;
        try
        {
            string id = ContentId.Trim();
            var entry = await Ps4StorePage.LoadAsync(id, Store, token);
            if (token.IsCancellationRequested) return;
            if (entry is null) { Message = T($"The store for {Store.Name} does not sell this product. Try the store of its region."); return; }
            Entry = entry;
            if (entry.PictureUrl is { } url && await Ps4StorePage.LoadPictureAsync(url, token) is { Length: > 0 } data && !token.IsCancellationRequested)
                Picture = await Task.Run(() => Decode(data), token);
        }
        catch (OperationCanceledException) { /* Another look-up started. */ }
        catch (Exception ex)
        {
            AppLog.Error($"Store look-up of {ContentId}", ex);
            Message = UserException.Describe(ex);
        }
        finally { if (!token.IsCancellationRequested) IsLoading = false; }
    }

    [RelayCommand]
    private void OpenInBrowser()
    {
        if (CanLoad) SystemOpen.Url(Entry?.Address ?? Ps4StorePage.AddressOf(ContentId.Trim(), Store));
    }

    [RelayCommand]
    private async Task CopyCodeAsync()
    {
        if (Entry?.Sku is { Length: > 0 } sku && await SystemClipboard.SetTextAsync(sku)) AppHost.Toasts.Info(T($"{sku} was copied."));
    }

    private static Bitmap? Decode(byte[] data)
    {
        try { using var stream = new MemoryStream(data); return Bitmap.DecodeToWidth(stream, 512, BitmapInterpolationMode.HighQuality); }
        catch (Exception ex) when (ex is ArgumentException or InvalidOperationException) { return null; }
    }
}
