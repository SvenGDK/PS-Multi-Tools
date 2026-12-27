using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.VisualTree;
using PSMultiTools.Shell;

namespace PSMultiTools.Features.Psx;

public sealed partial class ProjectToolView : UserControl
{
    public ProjectToolView()
    {
        InitializeComponent();
        AddHandler(DragDrop.DropEvent, OnDrop);
        AddHandler(DragDrop.DragOverEvent, (_, e) => { if (SlotOf(e) is not null && e.DataTransfer.Contains(DataFormat.File)) { e.DragEffects = DragDropEffects.Copy; e.Handled = true; } });
    }

    /// <summary>Pictures can be dropped on each picture field. Other files are left to the window.</summary>
    private void OnDrop(object? sender, DragEventArgs e)
    {
        if (SlotOf(e) is not { } slot || MainWindow.DroppedPaths(e).FirstOrDefault(ProjectTool.PictureFiles.Matches) is not { } file) return;
        e.Handled = true;
        _ = ((ProjectTool)DataContext!).SetPictureAsync(slot, file);
    }

    private static PictureSlot? SlotOf(DragEventArgs e) => (e.Source as Control)?.GetSelfAndVisualAncestors().OfType<Control>().Select(c => c.DataContext).OfType<PictureSlot>().FirstOrDefault();
}
