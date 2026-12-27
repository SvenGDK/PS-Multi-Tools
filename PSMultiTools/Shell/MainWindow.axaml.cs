using Avalonia;
using Avalonia.Controls;
using Avalonia.Data.Converters;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Platform;
using Avalonia.Platform.Storage;
using Avalonia.Threading;
using PSMultiTools.Core.App;
using PSMultiTools.Languages;
using PSMultiTools.Pages;
using PSMultiTools.Services;
using PSMultiTools.Tools;

namespace PSMultiTools.Shell;

internal static class ToastKindConverter
{
    public static FuncValueConverter<ToastKind, bool> IsInfo { get; } = new(kind => kind == ToastKind.Info);
}

public sealed partial class MainWindow : Window
{
    /// <summary>Room for the title bar and the frame, which the system adds around the content.</summary>
    private static readonly Size Frame = new(16, 40);
    private bool closeConfirmed;

    public MainWindow()
    {
        InitializeComponent();
        FlowDirection = AppLanguage.Direction;
        AppHost.Files.Owner = this;
        RestorePlacement(AppHost.Settings.Window);
        // Also after a page has taken the event, so the hint disappears over a page that accepts the files itself.
        AddHandler(DragDrop.DragOverEvent, OnDragOver, handledEventsToo: true);
        AddHandler(DragDrop.DragLeaveEvent, (_, _) => DropHint.IsVisible = false);
        AddHandler(DragDrop.DropEvent, OnDrop, handledEventsToo: true);
        AddHandler(KeyDownEvent, OnPreviewKeyDown, RoutingStrategies.Tunnel);
        SearchLayer.PointerPressed += (_, e) => { if (ReferenceEquals(e.Source, SearchLayer)) Shell?.Search.Close(); };
        SearchList.Tapped += (_, _) => Shell?.Search.ChooseCommand.Execute(null);
        SearchLayer.PropertyChanged += (_, e) => { if (e.Property == IsVisibleProperty && SearchLayer.IsVisible) Dispatcher.UIThread.Post(() => SearchBox.Focus()); };
    }

    private ShellViewModel? Shell => DataContext as ShellViewModel;

    /// <summary>Creates all pages again, after the language has changed. The settings stay open.</summary>
    internal void ShowAgain()
    {
        FlowDirection = AppLanguage.Direction;
        var shell = new ShellViewModel();
        DataContext = shell;
        shell.BottomItems[0].OpenCommand.Execute(null);
    }

    protected override async void OnClosing(WindowClosingEventArgs e)
    {
        base.OnClosing(e);
        if (AppHost.ExitBlockers.Select(b => b()).FirstOrDefault(r => r is not null) is { } reason)
        {
            // Also for a shutdown of the system, which then names this program and lets the user decide.
            e.Cancel = true;
            if (!AppHost.Dialogs.IsOpen) await AppHost.Dialogs.MessageAsync(T("PS Multi Tools cannot close now"), reason);
            return;
        }
        var unsaved = AppHost.Navigator.OpenTools.Where(t => t.HasUnsavedChanges).Select(t => t.Title).ToList();
        // A shutdown of the system does not wait for answers.
        if (closeConfirmed || e.CloseReason == WindowCloseReason.OSShutdown || (!AppHost.Activity.HasRunning && unsaved.Count == 0)) { SavePlacement(); return; }
        e.Cancel = true;
        if (AppHost.Dialogs.IsOpen) return;
        if (unsaved.Count > 0 && !await AppHost.Dialogs.ConfirmAsync(T("Unsaved changes"), T($"There are unsaved changes in: {ListOf(unsaved)}."), T("Quit without saving"), dangerous: true)) return;
        int count = AppHost.Activity.RunningCount;
        if (count > 0 && !await AppHost.Dialogs.ConfirmAsync(T("Quit PS Multi Tools"), T(count, $"{count} job is still running. It stops when you quit.", $"{count} jobs are still running. They stop when you quit."), T("Quit"), dangerous: true)) return;
        AppHost.Activity.CancelAll();
        closeConfirmed = true;
        Close();
    }

    private void OnPreviewKeyDown(object? sender, KeyEventArgs e)
    {
        if (Shell is not { } shell) return;
        if (e.Key == Key.Escape && shell.Dialogs.Current is { } dialog) { dialog.Dismiss(); e.Handled = true; return; }
        if (!shell.Search.IsOpen) return;
        switch (e.Key)
        {
            case Key.Escape: shell.Search.Close(); break;
            case Key.Down: shell.Search.MoveSelection(1); break;
            case Key.Up: shell.Search.MoveSelection(-1); break;
            case Key.Enter: shell.Search.ChooseCommand.Execute(null); break;
            default: return;
        }
        if (shell.Search.Selected is { } hit) SearchList.ScrollIntoView(hit);
        e.Handled = true;
    }

    private void OnDragOver(object? sender, DragEventArgs e)
    {
        bool accept = e.DataTransfer.Contains(DataFormat.File) && !AppHost.Dialogs.IsOpen;
        // A page or field that takes the file itself has set the effect already.
        if (e.Handled) { DropHint.IsVisible = false; return; }
        e.DragEffects = accept ? DragDropEffects.Copy : DragDropEffects.None;
        DropHint.IsVisible = accept;
        e.Handled = true;
    }

    private void OnDrop(object? sender, DragEventArgs e)
    {
        DropHint.IsVisible = false;
        if (e.Handled || AppHost.Dialogs.IsOpen) return;
        var paths = DroppedPaths(e);
        if (paths.Count == 0) return;
        e.Handled = true;
        if (Shell?.Navigator.Current is ToolViewModel { IsBusy: false } tool) tool.UseFiles(paths);
        else _ = HomePageViewModel.OpenAsync(paths);
    }

    /// <summary>Local paths of dropped files and folders.</summary>
    internal static IReadOnlyList<string> DroppedPaths(DragEventArgs e) => [.. (e.DataTransfer.TryGetFiles() ?? []).Select(f => f.TryGetLocalPath()).OfType<string>()];

    private void RestorePlacement(WindowPlacement placement)
    {
        Screen? screen = null;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        if (placement is { X: { } x, Y: { } y } && (screen = Screens.All.FirstOrDefault(s => s.WorkingArea.Contains(new PixelPoint(x + 60, y + 20)))) is not null)
        {
            WindowStartupLocation = WindowStartupLocation.Manual;
            Position = new PixelPoint(x, y);
        }
        var room = (screen ?? Screens.Primary ?? Screens.All.FirstOrDefault()) is { } chosen ? RoomOn(chosen.WorkingArea, chosen.Scaling) : new Size(6000, 4000);
        (MinWidth, MinHeight) = (Math.Min(MinWidth, room.Width), Math.Min(MinHeight, room.Height));
        (Width, Height) = (Math.Clamp(placement.Width, MinWidth, room.Width), Math.Clamp(placement.Height, MinHeight, room.Height));
        if (placement.Maximized) WindowState = WindowState.Maximized;
    }

    /// <summary>Largest size of the content on a screen. Notebooks with 1366 x 768 pixels are smaller than the usual size of the window.</summary>
    internal static Size RoomOn(PixelRect workingArea, double scaling)
        => new(Math.Max(480, (workingArea.Width / scaling) - Frame.Width), Math.Max(360, (workingArea.Height / scaling) - Frame.Height));

    private void SavePlacement() => AppHost.SettingsStore.Update(s =>
    {
        s.Window.Maximized = WindowState == WindowState.Maximized;
        if (WindowState != WindowState.Normal) return;
        (s.Window.Width, s.Window.Height) = (Width, Height);
        (s.Window.X, s.Window.Y) = (Position.X, Position.Y);
    });
}
