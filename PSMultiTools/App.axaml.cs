using System.Globalization;
using Avalonia.Automation;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Markup.Xaml.Styling;
using Avalonia.Markup.Xaml;
using Avalonia.Threading;
using Avalonia;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Updates;
using PSMultiTools.Features;
using PSMultiTools.Languages;
using PSMultiTools.Pages;
using PSMultiTools.Services;
using PSMultiTools.Shell;
using PSMultiTools.Theme;

namespace PSMultiTools;

public sealed partial class App : Application
{
    private MacMenu? macMenu;

    public override void Initialize()
    {
        AvaloniaXamlLoader.Load(this);
        var root = new Uri("avares://PSMultiTools/App.axaml");
        var palettes = (ResourceDictionary)new ResourceInclude(root) { Source = new Uri("/Theme/Palettes.axaml", UriKind.Relative) }.Loaded;
        FluentBridge.Apply(palettes);
        Resources.MergedDictionaries.Add(palettes);
        Resources.MergedDictionaries.Add(new ResourceInclude(root) { Source = new Uri("/Theme/Icons.axaml", UriKind.Relative) });
        AppLanguage.Apply(this);
        ViewRegistration.RegisterShared();
        FeatureSetup.RegisterAll();
        AppThemes.Apply(this, AppHost.Settings);
        if (OperatingSystem.IsMacOS())
        {
            macMenu = new MacMenu(OpenPage);
            NativeMenu.SetMenu(this, macMenu.Menu);
        }
        // Screen readers announce buttons that only have an icon by their tooltip.
        Control.LoadedEvent.AddClassHandler<Button>((button, _) =>
        {
            if (AutomationProperties.GetName(button) is null && button.Content is not string && ToolTip.GetTip(button) is string tip) AutomationProperties.SetName(button, tip);
        });
    }

    public override void OnFrameworkInitializationCompleted()
    {
        if (PlatformSettings is { } platform) platform.ColorValuesChanged += (_, _) => AppThemes.Apply(this, AppHost.Settings);
        Dispatcher.UIThread.UnhandledException += OnUnhandledException;

        if (ApplicationLifetime is IClassicDesktopStyleApplicationLifetime desktop)
        {
            var shell = new ShellViewModel();
            var window = new MainWindow { DataContext = shell };
            desktop.MainWindow = window;
            // The entries of Avalonia exist as soon as the window is open.
            if (macMenu is { } menu) window.Opened += (_, _) => menu.Translate();
            var closing = new CancellationTokenSource();
            _ = new RunningInstance().ListenAsync(files => Dispatcher.UIThread.Post(() => { ShowWindow(window); OpenArguments(files); }), closing.Token);
            desktop.Exit += (_, _) =>
            {
                closing.Cancel();
                // The page ends what it has started, for example the server that adb leaves in the background.
                AppHost.Navigator.Current?.OnHidden();
                AppHost.Sound.Dispose();
            };
            OpenArguments(desktop.Args ?? []);
            // Files from Finder arrive as an event, not as arguments.
            if (this.TryGetFeature<IActivatableLifetime>() is { } activatable) activatable.Activated += OnActivated;
            _ = Task.Run(() =>
            {
                ObsoleteFiles.RemoveOnce(AppPaths.Base);
                if (UpdateService.CleanUp() is { } reason) Dispatcher.UIThread.Post(() => _ = AppHost.Dialogs.ErrorAsync(T("Update"), new UserException(T($"The update could not be installed. This is still version {AppInfo.VersionText}. {reason}"))));
            });
            if (AppPaths.IsTemporaryCopy) AppHost.Toasts.Error(T("macOS has started PS Multi Tools from a temporary folder. Quit it, move PSMultiTools.app into the Applications folder and start it there."));
            else if (AppHost.Settings.CheckForUpdates) DispatcherTimer.RunOnce(() => _ = shell.About.CheckAsync(silent: true), TimeSpan.FromSeconds(4));
        }
        base.OnFrameworkInitializationCompleted();
    }

    /// <summary>Opens a page from the menu of macOS.</summary>
    private void OpenPage(string page)
    {
        if ((ApplicationLifetime as IClassicDesktopStyleApplicationLifetime)?.MainWindow is not MainWindow { DataContext: ShellViewModel shell } window) return;
        ShowWindow(window);
        if (!shell.Dialogs.IsOpen) shell.BottomItems.First(i => i.Key == page).OpenCommand.Execute(null);
    }

    /// <summary>Switches the language of the running program. All pages are created again, only jobs that run continue.</summary>
    /// <returns>False when the user keeps changes that are not saved yet.</returns>
    internal static async Task<bool> ChangeLanguageAsync(string code)
    {
        var unsaved = AppHost.Navigator.OpenTools.Where(t => t.HasUnsavedChanges).Select(t => t.Title).ToList();
        if (unsaved.Count > 0 && !await AppHost.Dialogs.ConfirmAsync(T("Unsaved changes"), T($"There are unsaved changes in: {ListOf(unsaved)}."), T("Discard changes"), dangerous: true)) return false;
        AppHost.SettingsStore.Update(s => s.Language = code);
        Texts.Use(code);
        if (Current is not App app) return true;
        // The window thread keeps its own formats for numbers and dates. Only a call from its queue changes them for good, and the new pages already need them.
        await Dispatcher.UIThread.InvokeAsync(() =>
        {
            (CultureInfo.CurrentCulture, CultureInfo.CurrentUICulture) = (CultureInfo.DefaultThreadCurrentCulture!, CultureInfo.DefaultThreadCurrentUICulture!);
            AppLanguage.Apply(app);
            app.macMenu?.Translate();
            AppHost.Sound.Stop();
            AppHost.Navigator.Forget();
            if ((app.ApplicationLifetime as IClassicDesktopStyleApplicationLifetime)?.MainWindow is MainWindow window) window.ShowAgain();
        });
        return true;
    }

    private static void ShowWindow(MainWindow window)
    {
        if (window.WindowState == WindowState.Minimized) window.WindowState = WindowState.Normal;
        window.Activate();
    }

    private static void OnActivated(object? sender, ActivatedEventArgs e)
    {
        if (e is FileActivatedEventArgs files) OpenArguments([.. files.Files.Select(f => f.Path.LocalPath)]);
    }

    /// <summary>Opens the matching tool for files given on the command line or dropped on the program icon.</summary>
    private static void OpenArguments(IReadOnlyList<string> arguments)
    {
        var paths = new List<string>();
        foreach (string argument in arguments)
        {
            // Windows leaves a quote behind when a quoted path ends with a backslash. Elsewhere quotes belong to the name.
            string path = OperatingSystem.IsWindows() ? argument.Trim('"') : argument;
            if (path.StartsWith("file://", StringComparison.OrdinalIgnoreCase) && Uri.TryCreate(path, UriKind.Absolute, out var uri)) path = uri.LocalPath;
            if (File.Exists(path) || Directory.Exists(path)) paths.Add(Path.GetFullPath(path));
        }
        if (paths.Count > 0) Dispatcher.UIThread.Post(() => _ = HomePageViewModel.OpenAsync(paths));
    }

    /// <summary>An error in one page must not close the program.</summary>
    private static void OnUnhandledException(object sender, DispatcherUnhandledExceptionEventArgs e)
    {
        AppLog.Error("Unexpected error", e.Exception);
        AppHost.Toasts.Error(T($"Unexpected error: {UserException.Describe(e.Exception)}"));
        e.Handled = true;
    }
}
