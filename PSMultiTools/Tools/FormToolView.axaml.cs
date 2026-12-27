using System.ComponentModel;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Threading;
using Avalonia.VisualTree;
using PSMultiTools.Shell;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Tools;

public sealed partial class FormToolView : UserControl
{
    private FormTool? tool;

    public FormToolView()
    {
        InitializeComponent();
        AddHandler(DragDrop.DropEvent, OnDrop);
        AttachedToVisualTree += (_, _) => Watch(DataContext as FormTool);
        DetachedFromVisualTree += (_, _) => Watch(null);
        DataContextChanged += (_, _) => Watch(this.IsAttachedToVisualTree() ? DataContext as FormTool : null);
    }

    private void Watch(FormTool? next)
    {
        if (tool is not null) tool.PropertyChanged -= OnToolChanged;
        tool = next;
        if (tool is not null) tool.PropertyChanged += OnToolChanged;
    }

    /// <summary>
    /// Progress and result are below the form, so in small windows they would stay out of sight. Only jobs of the start button scroll the page,
    /// not those that read a chosen file.
    /// </summary>
    private void OnToolChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName is not (nameof(FormTool.IsBusy) or nameof(FormTool.Result)) || tool is not { HasJobPanel: true, RunCommand.IsRunning: true }) return;
        // After the panel has its size.
        Dispatcher.UIThread.Post(() => this.FindDescendantOfType<ScrollViewer>()?.ScrollToEnd(), DispatcherPriority.Background);
    }

    /// <summary>Shows the first field with an error. Its message can be far above the button.</summary>
    private void OnRun(object? sender, Avalonia.Interactivity.RoutedEventArgs e) => Dispatcher.UIThread.Post(() =>
    {
        if (tool?.Sections.SelectMany(s => s.Fields).FirstOrDefault(f => f.HasError) is { } field) this.GetVisualDescendants().OfType<Control>().FirstOrDefault(c => ReferenceEquals(c.DataContext, field))?.BringIntoView();
    }, DispatcherPriority.Background);

    /// <summary>A file dropped on a field goes into this field. Everything else is handled by the window.</summary>
    private static void OnDrop(object? sender, DragEventArgs e)
    {
        for (var control = e.Source as Control; control is not null; control = control.Parent as Control)
        {
            if (control.DataContext is FileListField list)
            {
                e.Handled = list.Add(MainWindow.DroppedPaths(e)) > 0;
                return;
            }
            if (control.DataContext is not PathField field) continue;
            if (MainWindow.DroppedPaths(e).FirstOrDefault() is { } path) e.Handled = field.TryDrop(path);
            return;
        }
    }
}
