using Avalonia.Controls;
using Avalonia.Data.Converters;
using Avalonia.Input;
using Avalonia.VisualTree;

namespace PSMultiTools.Features.Psx;

public sealed partial class ProjectsView : UserControl
{
    public ProjectsView()
    {
        InitializeComponent();
        AttachedToVisualTree += (_, _) => (DataContext as ProjectsViewModel)?.OnShown();
        List.DoubleTapped += (_, e) => { if ((e.Source as Control)?.FindAncestorOfType<ListBoxItem>(includeSelf: true) is not null) Edit(); };
        List.KeyDown += (_, e) => { if (e.Key == Key.Enter) Edit(); };
    }

    /// <summary>Text of the large button for prepared projects.</summary>
    public static FuncValueConverter<bool, string> InstallLabel { get; } = new(isInstalled => isInstalled ? T("Update on the drive") : T("Install on the drive"));

    private void Edit()
    {
        if (DataContext is ProjectsViewModel { HasSelection: true } projects) projects.EditCommand.Execute(null);
    }
}
