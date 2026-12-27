using System.ComponentModel;
using Avalonia.Controls;
using PSMultiTools.Controls;

namespace PSMultiTools.Features.Ps3;

/// <summary>View of <see cref="Ps3WebManTool"/>. The browser is created when the web interface is shown for the first time.</summary>
public sealed partial class Ps3WebManView : UserControl
{
    private WebPanel? browser;

    public Ps3WebManView()
    {
        InitializeComponent();
        BackButton.Click += (_, _) => browser?.Back();
        ReloadButton.Click += (_, _) => browser?.Reload();
        DataContextChanged += (_, _) => { if (DataContext is Ps3WebManTool tool) tool.PropertyChanged += OnToolChanged; };
    }

    private void OnToolChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (sender is not Ps3WebManTool { ShowsPages: true } tool || e.PropertyName is not (nameof(Ps3WebManTool.ShowsPages) or nameof(Ps3WebManTool.PageAddress))) return;
        if (browser is null) Host.Content = browser = new WebPanel();
        browser.Address = tool.PageAddress;
    }
}
