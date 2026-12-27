using System.ComponentModel;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Selection;
using Avalonia.Data.Converters;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Platform.Storage;
using Avalonia.Threading;
using Avalonia.VisualTree;
using PSMultiTools.Controls;
using PSMultiTools.Core.App;
using PSMultiTools.Shell;

namespace PSMultiTools.Features.Packages;

/// <summary>Both file lists with double click, keys, context menus and drag and drop between the lists and from the desktop.</summary>
public sealed partial class FtpBrowserView : UserControl
{
    private const double DragDistance = 6;

    /// <summary>Entries that are dragged from one list to the other. They never leave the program.</summary>
    internal static readonly DataFormat<PaneDrag> DragFormat = DataFormat.CreateInProcessFormat<PaneDrag>("psmt-file-pane");

    private PointerPressedEventArgs? press;
    private PaneEntry? pressedEntry;
    private bool isDragging;

    /// <summary>The list that had the keyboard last. It gets it back in a new folder and after a dialog.</summary>
    private TableView? keyboardTable;
    private bool isKeyboardUsed;

    public FtpBrowserView()
    {
        InitializeComponent();
        foreach (var table in new[] { LocalTable, RemoteTable })
        {
            // Before the list handles the press: otherwise it drops a selection of several files as soon as a drag starts.
            table.AddHandler(PointerPressedEvent, OnPointerPressed, RoutingStrategies.Tunnel);
            table.AddHandler(PointerMovedEvent, OnPointerMoved, RoutingStrategies.Bubble | RoutingStrategies.Tunnel, handledEventsToo: true);
            table.AddHandler(PointerReleasedEvent, OnPointerReleased, RoutingStrategies.Tunnel);
            // The list uses Enter to select a row.
            table.AddHandler(KeyDownEvent, OnTableKeyDown, RoutingStrategies.Tunnel);
            table.PropertyChanged += (_, e) => { if (e.Property == ItemsControl.ItemsSourceProperty) Dispatcher.UIThread.Post(() => OnListShown(table), DispatcherPriority.Loaded); };
        }
        AddHandler(GotFocusEvent, (_, e) => keyboardTable = (e.Source as Visual)?.FindAncestorOfType<TableView>(includeSelf: true));
        RemoteCard.AddHandler(DragDrop.DragOverEvent, OnRemoteDragOver);
        RemoteCard.AddHandler(DragDrop.DragLeaveEvent, (_, _) => RemoteCard.Classes.Set("target", false));
        RemoteCard.AddHandler(DragDrop.DropEvent, OnRemoteDrop);
        DragDrop.SetAllowDrop(LocalTable, true);
        LocalTable.AddHandler(DragDrop.DragOverEvent, OnLocalDragOver);
        LocalTable.AddHandler(DragDrop.DropEvent, OnLocalDrop);
        foreach (var box in new[] { HostBox, PortBox }) box.KeyDown += (_, e) => { if (e.Key == Key.Enter && Tool is { IsDisconnected: true } tool) { tool.ConnectCommand.Execute(null); e.Handled = true; } };
    }

    private FtpBrowserTool? Tool => DataContext as FtpBrowserTool;

    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        AppHost.Dialogs.PropertyChanged += OnDialogChanged;
    }

    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e)
    {
        AppHost.Dialogs.PropertyChanged -= OnDialogChanged;
        base.OnDetachedFromVisualTree(e);
    }

    private static PaneEntry? EntryOf(object? source) => (source as Visual)?.FindAncestorOfType<TableViewRow>(includeSelf: true)?.DataContext as PaneEntry;

    private FilePane? PaneOf(object? table) => ReferenceEquals(table, LocalTable) ? Tool?.Local : Tool?.Remote;

    /// <summary>Selects again what was selected, or the folder that was left.</summary>
    private void OnListShown(TableView table)
    {
        if (PaneOf(table) is not { } pane) return;
        var marked = Enumerable.Range(0, pane.Entries.Count).Where(i => pane.IsMarked(pane.Entries[i])).ToList();
        if (marked.Count > 0)
        {
            using (table.Selection.BatchUpdate())
            {
                table.Selection.Clear();
                foreach (int index in marked) table.Selection.Select(index);
            }
        }
        if (table.SelectedIndex >= 0) table.ScrollIntoView(table.SelectedIndex);
        RestoreKeyboard();
    }

    private void OnDialogChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (!AppHost.Dialogs.IsOpen) Dispatcher.UIThread.Post(RestoreKeyboard, DispatcherPriority.Loaded);
    }

    private void RestoreKeyboard()
    {
        if (keyboardTable is not { ItemCount: > 0 } table || AppHost.Dialogs.IsOpen || TopLevel.GetTopLevel(this)?.FocusManager?.GetFocusedElement() is Control { IsEffectivelyVisible: true } and not TopLevel) return;
        if (isKeyboardUsed && table.SelectedIndex < 0) table.SelectedIndex = 0;
        int index = Math.Max(table.SelectedIndex, 0);
        table.ScrollIntoView(index);
        table.ContainerFromIndex(index)?.Focus();
    }

    private void OnSelectionChanged(object? sender, SelectionChangedEventArgs e)
    {
        if (sender is TableView table) PaneOf(table)?.Select(SelectedRows.Of<PaneEntry>(table));
    }

    private void OnDoubleTapped(object? sender, TappedEventArgs e)
    {
        if (EntryOf(e.Source) is { } entry) Open(sender, entry);
    }

    private void Open(object? table, PaneEntry entry)
    {
        if (Tool is { } tool) _ = ReferenceEquals(table, LocalTable) ? tool.OpenLocalAsync(entry) : tool.OpenRemoteAsync(entry);
    }

    private void OnTableKeyDown(object? sender, KeyEventArgs e)
    {
        if (sender is not TableView table || Tool is not { } tool || PaneOf(table) is not { } pane) return;
        isKeyboardUsed = true;
        bool isRemote = ReferenceEquals(table, RemoteTable);
        switch (e.Key)
        {
            case Key.Delete or Key.Back when Shortcuts.IsDelete(e):
                if (!isRemote || !tool.DeleteCommand.CanExecute(null)) return;
                tool.DeleteCommand.Execute(null);
                break;
            case Key.Enter when table.SelectedItem is PaneEntry entry: Open(table, entry); break;
            case Key.Back: pane.UpCommand.Execute(null); break;
            case Key.F5: pane.RefreshCommand.Execute(null); break;
            case Key.F2 when isRemote && tool.RenameCommand.CanExecute(null): tool.RenameCommand.Execute(null); break;
            default: return;
        }
        e.Handled = true;
    }

    private void OnPointerPressed(object? sender, PointerPressedEventArgs e)
    {
        (press, pressedEntry, isKeyboardUsed) = (null, null, false);
        if (sender is not TableView table || !e.GetCurrentPoint(table).Properties.IsLeftButtonPressed || EntryOf(e.Source) is not { IsParent: false } entry) return;
        press = e;
        // A press on one of several selected files may start a drag, so the selection stays until the button is released.
        if (e.KeyModifiers == KeyModifiers.None && e.ClickCount == 1 && table.SelectedItems is { Count: > 1 } selected && selected.Contains(entry))
        {
            pressedEntry = entry;
            e.Handled = true;
        }
    }

    private void OnPointerReleased(object? sender, PointerReleasedEventArgs e)
    {
        if (pressedEntry is { } entry && !isDragging && sender is TableView table) table.SelectedItem = entry;
        (press, pressedEntry) = (null, null);
    }

    private void OnPointerMoved(object? sender, PointerEventArgs e)
    {
        if (press is not { } start || isDragging || sender is not TableView table || Tool is not { CanWork: true }) return;
        if (!e.GetCurrentPoint(table).Properties.IsLeftButtonPressed) { press = null; return; }
        var distance = e.GetPosition(table) - start.GetPosition(table);
        if (Math.Abs(distance.X) < DragDistance && Math.Abs(distance.Y) < DragDistance) return;
        press = null;
        _ = DragAsync(table, start);
    }

    private async Task DragAsync(TableView table, PointerPressedEventArgs start)
    {
        if (PaneOf(table) is not { Selected.Count: > 0 } pane) return;
        isDragging = true;
        try
        {
            var entries = pane.Selected.ToList();
            bool isLocal = ReferenceEquals(table, LocalTable);
            using var data = new DataTransfer();
            data.Add(DataTransferItem.Create(DragFormat, new PaneDrag(entries, isLocal)));
            // Local files can also be dropped into other programs.
            if (isLocal && TopLevel.GetTopLevel(this)?.StorageProvider is { } storage)
                foreach (var entry in entries)
                    if ((entry.IsFolder ? (IStorageItem?)await storage.TryGetFolderFromPathAsync(entry.Path) : await storage.TryGetFileFromPathAsync(entry.Path)) is { } file) data.Add(DataTransferItem.CreateFile(file));
            await DragDrop.DoDragDropAsync(start, data, DragDropEffects.Copy);
        }
        catch (Exception ex) when (ex is InvalidOperationException or NotSupportedException or System.Runtime.InteropServices.COMException) { AppLog.Error("The drag could not be started", ex); }
        finally
        {
            isDragging = false;
            pressedEntry = null;
        }
    }

    /// <summary>The folder under the pointer, else the folder that is shown.</summary>
    private string RemoteFolderAt(DragEventArgs e) => EntryOf(e.Source) is { IsFolder: true } entry ? entry.Path : Tool!.Remote.Path;

    private static bool IsFromConsole(DragEventArgs e) => e.DataTransfer.TryGetValue(DragFormat) is { IsLocal: false };

    private void OnRemoteDragOver(object? sender, DragEventArgs e)
    {
        bool accept = Tool is { CanWork: true } && !IsFromConsole(e) && (e.DataTransfer.Contains(DragFormat) || e.DataTransfer.Contains(DataFormat.File));
        RemoteCard.Classes.Set("target", accept);
        // Without a connection the window shows its own hint and the page explains what to do.
        if (!accept && !e.DataTransfer.Contains(DragFormat)) return;
        e.DragEffects = accept ? DragDropEffects.Copy : DragDropEffects.None;
        e.Handled = true;
    }

    private void OnRemoteDrop(object? sender, DragEventArgs e)
    {
        RemoteCard.Classes.Set("target", false);
        if (Tool is not { CanWork: true } tool || IsFromConsole(e)) return;
        var paths = e.DataTransfer.TryGetValue(DragFormat) is { } drag ? [.. drag.Entries.Select(x => x.Path)] : MainWindow.DroppedPaths(e);
        if (paths.Count == 0) return;
        e.Handled = true;
        _ = tool.UploadAsync(paths, RemoteFolderAt(e));
    }

    private void OnLocalDragOver(object? sender, DragEventArgs e)
    {
        if (!e.DataTransfer.Contains(DragFormat)) return;
        e.DragEffects = IsFromConsole(e) && Tool is { CanWork: true } ? DragDropEffects.Copy : DragDropEffects.None;
        e.Handled = true;
    }

    private void OnLocalDrop(object? sender, DragEventArgs e)
    {
        if (e.DataTransfer.TryGetValue(DragFormat) is not { IsLocal: false } drag || Tool is not { CanWork: true } tool) return;
        e.Handled = true;
        _ = tool.DownloadAsync(drag.Entries, EntryOf(e.Source) is { IsFolder: true, IsParent: false } folder ? folder.Path : tool.Local.Path);
    }
}

/// <summary>Name and sort arrow of a column. Values for the arrow: column, sorted column, true for descending.</summary>
internal static class PaneConverters
{
    public static FuncValueConverter<PaneSort, string> Title { get; } = new(column => column switch
    {
        PaneSort.Size => T("Size"),
        PaneSort.Modified => T("Modified"),
        PaneSort.Type => T("Type"),
        PaneSort.Permissions => T("Permissions"),
        PaneSort.Owner => T("Owner"),
        _ => T("Name"),
    });

    public static FuncMultiValueConverter<object?, bool> IsAscending { get; } = new(v => v.ToList() is [PaneSort column, PaneSort sorted, false] && column == sorted);

    public static FuncMultiValueConverter<object?, bool> IsDescending { get; } = new(v => v.ToList() is [PaneSort column, PaneSort sorted, true] && column == sorted);
}

/// <summary>What is dragged out of one of the lists.</summary>
internal sealed record PaneDrag(IReadOnlyList<PaneEntry> Entries, bool IsLocal);
