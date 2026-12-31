using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Layout;
using Avalonia.VisualTree;
using PSMultiTools.Controls;
using PSMultiTools.Shell;

namespace PSMultiTools.Library;

public sealed partial class LibraryView : UserControl
{
    private readonly MenuFlyout menu = new() { Placement = PlacementMode.Pointer };
    private double loadLabelWidth;

    public LibraryView()
    {
        InitializeComponent();
        DragDrop.SetAllowDrop(this, true);
        AddHandler(DragDrop.DragOverEvent, OnDragOver);
        AddHandler(DragDrop.DropEvent, OnDrop);
        Tiles.ContextRequested += OnContextRequested;
        Tiles.DoubleTapped += OnDoubleTapped;
        Tiles.KeyDown += (_, e) => { if (e.Key == Key.Enter) RunPrimary(); };
        MoreButton.Click += (_, _) => OpenMenu(MoreButton, PlacementMode.BottomEdgeAlignedRight);
        AttachedToVisualTree += (_, _) => Library?.OnShown();
        Toolbar.SizeChanged += (_, e) => ArrangeToolbar(e.NewSize.Width);
    }

    private LibraryViewModel? Library => DataContext as LibraryViewModel;

    /// <summary>
    /// Sort list and filter are at the right of the buttons, or below them when there is not enough space. In long languages even the buttons do not fit
    /// into a small window, then one of them only has its icon.
    /// </summary>
    private void ArrangeToolbar(double width)
    {
        const double Gap = 8, IconGap = 7, FiltersWidth = 160 + Gap + 220;
        if (LoadLabel.IsVisible) loadLabelWidth = LoadLabel.DesiredSize.Width + IconGap;
        double buttons = Toolbar.Children.Where(c => c != Filters && c.IsVisible).Sum(c => c.DesiredSize.Width + Gap) + (LoadLabel.IsVisible ? 0 : loadLabelWidth);
        bool isBelow = width < buttons + FiltersWidth;
        LoadLabel.IsVisible = buttons - Gap <= width;
        ToolTip.SetTip(LoadButton, LoadLabel.IsVisible ? null : LoadLabel.Text);
        Grid.SetRow(Filters, isBelow ? 1 : 0);
        Grid.SetColumn(Filters, isBelow ? 0 : 3);
        Grid.SetColumnSpan(Filters, isBelow ? 4 : 1);
        Filters.HorizontalAlignment = isBelow ? HorizontalAlignment.Stretch : HorizontalAlignment.Right;
        Filters.ColumnDefinitions = new ColumnDefinitions(isBelow ? "140,*" : "160,220");
        Toolbar.RowSpacing = isBelow ? Gap : 0;
    }

    private static void OnDragOver(object? sender, DragEventArgs e)
    {
        if (!e.DataTransfer.Contains(DataFormat.File)) return;
        e.DragEffects = DragDropEffects.Copy;
    }

    /// <summary>Folders dropped on the library are added to it. Files are left to the window.</summary>
    private void OnDrop(object? sender, DragEventArgs e)
    {
        var folders = MainWindow.DroppedPaths(e).Where(Directory.Exists).ToList();
        if (folders.Count == 0 || Library is not { } library) return;
        e.Handled = true;
        _ = library.AddFoldersAsync(folders);
    }

    private void OnContextRequested(object? sender, ContextRequestedEventArgs e)
    {
        if ((e.Source as Control)?.FindAncestorOfType<ListBoxItem>(includeSelf: true)?.DataContext is LibraryEntry entry && Library is { } library) library.Selected = entry;
        if (Library?.Selected is null) return;
        OpenMenu(Tiles, PlacementMode.Pointer);
        e.Handled = true;
    }

    private void OnDoubleTapped(object? sender, TappedEventArgs e)
    {
        if ((e.Source as Control)?.FindAncestorOfType<ListBoxItem>(includeSelf: true) is not null) RunPrimary();
    }

    private void RunPrimary()
    {
        if (Library is { PrimaryAction: { } action } library) library.RunActionCommand.Execute(action);
    }

    private void OpenMenu(Control target, PlacementMode placement)
    {
        if (Library is not { } library) return;
        menu.Items.Clear();
        AddItems(menu.Items, library.AllActions, library);
        menu.Placement = placement;
        menu.ShowAt(target, placement == PlacementMode.Pointer);
    }

    private static void AddItems(ItemCollection items, IEnumerable<LibraryAction> actions, LibraryViewModel library)
    {
        foreach (var action in actions)
        {
            if (action.StartsGroup && items.Count > 0) items.Add(new Separator());
            var item = new MenuItem { Header = action.Label, Icon = action.Icon.Length > 0 ? new Icon { Key = action.Icon, Size = 16 } : null };
            if (action.Children.Count > 0) AddItems(item.Items, action.Children, library);
            else item.Click += (_, _) => library.RunActionCommand.Execute(action);
            items.Add(item);
        }
    }
}
