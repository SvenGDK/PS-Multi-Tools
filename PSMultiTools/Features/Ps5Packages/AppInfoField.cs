using System.Collections.ObjectModel;
using Avalonia.Media.Imaging;
using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Packages;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>One value below the title.</summary>
public sealed record AppInfoLine(string Label, string Text);

/// <summary>Icon, title and ids of a PS5 app inside of a form. Hidden while there is nothing to show.</summary>
public sealed partial class AppInfoField : Field
{
    private CancellationTokenSource? loading;

    public AppInfoField() : base("") => IsVisible = false;

    [ObservableProperty]
    [NotifyPropertyChangedFor(nameof(HasIcon))]
    public partial Bitmap? Icon { get; private set; }

    public bool HasIcon => Icon is not null;

    [ObservableProperty]
    public partial string Title { get; private set; } = "";

    public ObservableCollection<AppInfoLine> Lines { get; } = [];

    /// <summary>Shows the app in a folder. Folders without param.json show nothing.</summary>
    public Task ShowFolderAsync(string folder, bool withSize = true) => ShowAsync(async token =>
    {
        if (!Directory.Exists(folder) || await Task.Run(() => Ps5AppFolder.TryOpen(folder), token) is not { } app) return;
        Show(app.Param.Title, app.Icon,
        [
            new(T("Title ID"), app.Param.TitleId), new(T("Content ID"), app.Param.ContentId), new(T("Region"), T(Ps5ParamInfo.RegionOf(app.Param.ContentId))),
            new(T("Version"), app.Param.ContentVersion),
            new(T("Type"), T(app.Param.CategoryText)), new("SDK", app.Param.SdkVersion), new(T("Firmware"), app.Param.RequiredFirmware),
        ]);
        if (!withSize) return;
        // Large games need a while, so the size comes last.
        long size = await Task.Run(() => ByteSize.OfFolder(folder, token), token);
        Lines.Add(new AppInfoLine(T("Size"), ByteSize.Format(size)));
    });

    /// <summary>Shows a package.</summary>
    /// <param name="size">Size of the complete package when the file is only a part of it.</param>
    public Task ShowPackageAsync(string path, long? size = null) => ShowAsync(async token =>
    {
        if (!File.Exists(path)) return;
        var (package, icon) = await Task.Run(() => { using var p = Ps5Package.Open(path); return (p, p.ReadIcon()); }, token);
        Show(package.Title, icon,
        [
            new(T("Title ID"), package.TitleId), new(T("Content ID"), package.ContentId), new(T("Region"), T(package.Region)), new(T("Version"), package.Version), new(T("Type"), T(package.Kind)),
            new(T("Made for"), T(package.MadeFor)),
            new(T("Firmware"), package.RequiredFirmware), new(T("Size"), ByteSize.Format(size ?? package.Size)),
        ]);
    });

    public void Clear()
    {
        loading?.Cancel();
        IsVisible = false;
        Icon = null;
        Lines.Clear();
    }

    private async Task ShowAsync(Func<CancellationToken, Task> load)
    {
        Clear();
        Error = null;
        var stop = loading = new CancellationTokenSource();
        try { await load(stop.Token); }
        catch (OperationCanceledException) { /* Something else was chosen. */ }
        catch (Exception ex)
        {
            if (stop.IsCancellationRequested) return;
            AppLog.Error("The details of an app could not be read", ex);
            (Title, Error, IsVisible) = ("", UserException.Describe(ex), true);
        }
    }

    private void Show(string title, byte[]? icon, IEnumerable<AppInfoLine> lines)
    {
        Title = title.Length > 0 ? title : T("No title");
        if (icon is not null)
        {
            using var stream = new MemoryStream(icon);
            Icon = Bitmap.DecodeToWidth(stream, 224, BitmapInterpolationMode.HighQuality);
        }
        foreach (var line in lines.Where(l => l.Text.Length > 0)) Lines.Add(line);
        IsVisible = true;
    }
}
