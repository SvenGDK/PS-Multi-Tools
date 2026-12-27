using Avalonia.Controls;
using Avalonia.Input;
using PSMultiTools.Controls;
using PSMultiTools.Core.Ps5;

namespace PSMultiTools.Features.Ps5Network;

public sealed partial class UpdatesView : UserControl
{
    public UpdatesView()
    {
        InitializeComponent();
        BackButton.Click += (_, _) => Web.Back();
        ReloadButton.Click += (_, _) => Web.Reload();
        // The user clicks the download buttons of the site. Their packages go into the list instead of the browser.
        Web.Navigating += (_, e) => { if (Tool?.AddAddress(e.Uri) == true) e.Cancel = true; };
        Web.PageLoaded += (_, worked) => { if (worked) _ = Web.RunScriptAsync(UpdateSite.LayoutScript); };
        List.SelectionChanged += (_, _) => TakeSelection();
        DownloadsPage.AddHandler(DragDrop.DragOverEvent, OnDragOver);
        DownloadsPage.AddHandler(DragDrop.DropEvent, OnDrop);
    }

    private UpdatesTool? Tool => DataContext as UpdatesTool;

    private void TakeSelection()
    {
        if (Tool is not { } tool) return;
        tool.SelectedItems.Clear();
        foreach (var item in SelectedRows.Of<UpdateItem>(List)) tool.SelectedItems.Add(item);
    }

    /// <summary>A link that is dragged from a browser arrives as text. Files are handled by the window.</summary>
    private static void OnDragOver(object? sender, DragEventArgs e)
    {
        if (e.DataTransfer.Contains(DataFormat.File) || !e.DataTransfer.Contains(DataFormat.Text)) return;
        e.DragEffects = DragDropEffects.Copy | DragDropEffects.Link;
        e.Handled = true;
    }

    private void OnDrop(object? sender, DragEventArgs e)
    {
        if (e.DataTransfer.Contains(DataFormat.File) || e.DataTransfer.TryGetText() is not { } text) return;
        e.Handled = true;
        if (Tool?.AddText(text) == 0) AppHost.Toasts.Error(T("The dropped text contains no address of a .pkg file."));
    }
}
