using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform;
using PSMultiTools.Core.App;
using PSMultiTools.Services;
using PSMultiTools.Shell;

namespace PSMultiTools.Controls;

/// <summary>A page that is about to load. <see cref="Cancel"/> stops it.</summary>
public sealed class WebPanelNavigation(Uri uri, bool isNewWindow) : EventArgs
{
    public Uri Uri => uri;

    /// <summary>True when the page wanted to open the address in a new window. The panel opens it in place.</summary>
    public bool IsNewWindow => isNewWindow;

    public bool Cancel { get; set; }
}

/// <summary>
/// A web page inside of the window, drawn by the browser engine of the system: WebView2 on Windows, WebKit on macOS, WebKitGTK on Linux.
/// When there is none, a text and the button "Open in browser" are shown instead. Without a real window, as in tests, no browser is created.
/// </summary>
public sealed class WebPanel : Decorator
{
    public static readonly StyledProperty<Uri?> AddressProperty = AvaloniaProperty.Register<WebPanel, Uri?>(nameof(Address));
    public static readonly DirectProperty<WebPanel, bool> IsLoadingProperty = AvaloniaProperty.RegisterDirect<WebPanel, bool>(nameof(IsLoading), p => p.IsLoading);
    public static readonly DirectProperty<WebPanel, bool> HasBrowserProperty = AvaloniaProperty.RegisterDirect<WebPanel, bool>(nameof(HasBrowser), p => p.HasBrowser);

    private NativeWebView? view;
    private SearchViewModel? search;
    private bool isLoading;

    /// <summary>The page to show. Setting it loads the page.</summary>
    public Uri? Address { get => GetValue(AddressProperty); set => SetValue(AddressProperty, value); }

    /// <summary>True from the start of a navigation to its end.</summary>
    public bool IsLoading { get => isLoading; private set => SetAndRaise(IsLoadingProperty, ref isLoading, value); }

    /// <summary>False when the system has no browser engine and only the replacement text is shown.</summary>
    public bool HasBrowser => view is not null;

    /// <summary>Raised before a page or file loads, for example to catch .pkg links.</summary>
    public event EventHandler<WebPanelNavigation>? Navigating;

    /// <summary>Raised after a page was loaded. The value tells whether it worked.</summary>
    public event EventHandler<bool>? PageLoaded;

    public void Back() => view?.GoBack();

    public void Reload() => view?.Refresh();

    /// <summary>Runs a script in the page and returns its result as text. Null without a browser or after an error.</summary>
    public async Task<string?> RunScriptAsync(string script)
    {
        if (view is null) return null;
        try { return await view.InvokeScript(script); }
        catch (Exception ex) { AppLog.Error("A script could not run in the web page", ex); return null; }
    }

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property == AddressProperty && view is not null) view.Source = Address ?? new Uri("about:blank");
    }

    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        if (view is null) Child = Create() ?? CreateReplacement();
        // The browser is a window of the system on top of everything the app draws, so it has to go while a dialog or the search is open.
        AppHost.Dialogs.PropertyChanged += OnLayerChanged;
        search = (TopLevel.GetTopLevel(this)?.DataContext as ShellViewModel)?.Search;
        if (search is not null) search.PropertyChanged += OnLayerChanged;
        ShowOrHide();
    }

    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e)
    {
        AppHost.Dialogs.PropertyChanged -= OnLayerChanged;
        if (search is not null) search.PropertyChanged -= OnLayerChanged;
        search = null;
        base.OnDetachedFromVisualTree(e);
    }

    private void OnLayerChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e) => ShowOrHide();

    private void ShowOrHide()
    {
        if (view is not null) view.IsVisible = !AppHost.Dialogs.IsOpen && search is not { IsOpen: true };
    }

    /// <summary>Creates the browser, or returns null when the system has none.</summary>
    private NativeWebView? Create()
    {
        try
        {
            if (!HasRealWindow() || !IsInstalled()) return null;
            var browser = new NativeWebView();
            browser.EnvironmentRequested += OnEnvironmentRequested;
            browser.NavigationStarted += OnNavigationStarted;
            browser.NavigationCompleted += (_, e) => { IsLoading = false; PageLoaded?.Invoke(this, e.IsSuccess); };
            browser.NewWindowRequested += OnNewWindowRequested;
            browser.ProcessTerminated += (_, e) => AppLog.Info($"The browser engine ended: {e.Reason}");
            view = browser;
            RaisePropertyChanged(HasBrowserProperty, false, true);
            browser.Source = Address ?? new Uri("about:blank");
            return browser;
        }
        catch (Exception ex)
        {
            // The engine belongs to the system and can fail in many ways. The page stays usable with the system browser.
            AppLog.Error("The browser engine of the system could not be loaded", ex);
            view = null;
            return null;
        }
    }

    private bool HasRealWindow() => TopLevel.GetTopLevel(this)?.TryGetPlatformHandle() is { HandleDescriptor: "HWND" or "NSWindow" or "NSView" or "XID" or "WAYLAND_SURFACE" } handle && handle.Handle != 0;

    /// <summary>Asks the system for its browser engine, without starting it.</summary>
    internal static bool IsInstalled()
    {
        // The WebKit package for the Linux layer of FreeBSD ends the whole program when it starts.
        if (FreeBsd.IsHost) return false;
        WebViewAdapterType[] engines = OperatingSystem.IsWindows() ? [WebViewAdapterType.WebView2] : OperatingSystem.IsMacOS() ? [WebViewAdapterType.WkWebView] : [WebViewAdapterType.WebKitGtk, WebViewAdapterType.WpeWebKit];
        foreach (var engine in engines)
        {
            var info = WebViewAdapterInfo.GetAdapterInfo(engine);
            if (info is { IsSupported: true, IsInstalled: true }) return true;
            AppLog.Info($"Browser engine {engine} is not available: {info?.UnavailableReason}");
        }
        return false;
    }

    private static void OnEnvironmentRequested(object? sender, WebViewEnvironmentRequestedEventArgs e)
    {
        // By default the data goes next to the program, which can be write-protected.
        string folder = AppPaths.CacheFolder("Browser");
        if (e is WindowsWebView2EnvironmentRequestedEventArgs windows) windows.UserDataFolder = folder;
        else if (e is GtkWebViewEnvironmentRequestedEventArgs gtk) (gtk.BaseDataDirectory, gtk.BaseCacheDirectory) = (folder, folder);
    }

    private void OnNavigationStarted(object? sender, WebViewNavigationStartingEventArgs e)
    {
        if (e.Request is not { } uri) return;
        var navigation = new WebPanelNavigation(uri, isNewWindow: false);
        Navigating?.Invoke(this, navigation);
        e.Cancel = navigation.Cancel;
        if (!navigation.Cancel) IsLoading = uri.Scheme is "http" or "https";
    }

    private void OnNewWindowRequested(object? sender, WebViewNewWindowRequestedEventArgs e)
    {
        e.Handled = true;
        if (e.Request is not { } uri) return;
        var navigation = new WebPanelNavigation(uri, isNewWindow: true);
        Navigating?.Invoke(this, navigation);
        if (!navigation.Cancel && uri.Scheme is "http" or "https") view?.Navigate(uri);
    }

    private Control CreateReplacement()
    {
        var icon = new Icon { Key = "Icon.Globe", Size = 34, HorizontalAlignment = HorizontalAlignment.Center };
        icon[!Icon.ForegroundProperty] = this.GetResourceObservable("Fg.Muted").ToBinding();
        var text = new TextBlock
        {
            Text = FreeBsd.IsHost ? T("Web pages cannot be shown here on FreeBSD. Use your browser.")
                : OperatingSystem.IsLinux() ? T("Web pages cannot be shown here. Install WebKitGTK (package libwebkit2gtk-4.1) or use your browser.")
                : OperatingSystem.IsWindows() ? T("Web pages cannot be shown here. Install the Microsoft WebView2 runtime or use your browser.") : T("Web pages cannot be shown here. Use your browser."),
            TextWrapping = TextWrapping.Wrap,
            TextAlignment = TextAlignment.Center,
            MaxWidth = 420,
        };
        text.Classes.Add("dim");
        var button = new Button { Content = T("Open in browser"), HorizontalAlignment = HorizontalAlignment.Center };
        button.Click += (_, _) => { if (Address is { } address) SystemOpen.Url(address.AbsoluteUri); };
        return new StackPanel { Spacing = 14, Margin = new Thickness(24), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center, Children = { icon, text, button } };
    }
}
