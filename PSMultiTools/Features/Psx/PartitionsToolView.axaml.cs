using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.VisualTree;
using PSMultiTools.Controls;
using PSMultiTools.Shell;

namespace PSMultiTools.Features.Psx;

public sealed partial class PartitionsToolView : UserControl
{
    public PartitionsToolView()
    {
        InitializeComponent();
        PartitionList.DoubleTapped += (_, e) => { if (IsOnItem(e) && Page?.OpenFilesCommand.CanExecute(null) == true) Page.OpenFilesCommand.Execute(null); };
        GameList.DoubleTapped += (_, e) => { if (IsOnItem(e) && Page?.ChangeGameCommand.CanExecute(null) == true) Page.ChangeGameCommand.Execute(null); };
    }

    private PartitionsTool? Page => DataContext as PartitionsTool;

    private static bool IsOnItem(TappedEventArgs e) => (e.Source as Control)?.FindAncestorOfType<ListBoxItem>(includeSelf: true) is not null;
}

/// <summary>List of the files in a partition: passes on the selection, opens folders and takes dropped files.</summary>
public sealed class FileListBox : ListBox
{
    public FileListBox()
    {
        SelectionChanged += (_, _) => Files?.Select(SelectedRows.Of<PfsRow>(this));
        DoubleTapped += (_, e) => { if ((e.Source as Control)?.FindAncestorOfType<ListBoxItem>(includeSelf: true)?.DataContext is PfsRow row) Files?.Open(row); };
        AddHandler(DragDrop.DragOverEvent, (_, e) => { if (e.DataTransfer.Contains(DataFormat.File)) { e.DragEffects = DragDropEffects.Copy; e.Handled = true; } });
        AddHandler(DragDrop.DropEvent, OnDrop);
    }

    protected override Type StyleKeyOverride => typeof(ListBox);

    private PartitionFiles? Files => DataContext as PartitionFiles;

    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.Key == Key.Enter && SelectedItem is PfsRow row) { Files?.Open(row); e.Handled = true; }
        if (e.Key == Key.Back && Files?.UpCommand.CanExecute(null) == true) { Files.UpCommand.Execute(null); e.Handled = true; }
        base.OnKeyDown(e);
    }

    private void OnDrop(object? sender, DragEventArgs e)
    {
        if (MainWindow.DroppedPaths(e) is not { Count: > 0 } paths || Files is not { } files) return;
        e.Handled = true;
        _ = files.AddAsync(paths);
    }
}
