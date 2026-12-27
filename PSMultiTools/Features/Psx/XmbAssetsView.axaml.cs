using System.ComponentModel;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.VisualTree;

namespace PSMultiTools.Features.Psx;

public sealed partial class XmbAssetsView : UserControl
{
    private XmbAssetsTool? page;

    public XmbAssetsView()
    {
        InitializeComponent();
        PlayButton.Click += (_, _) => PlayOrPause();
        ActualThemeVariantChanged += (_, _) => page?.OnThemeChanged();
        List.DoubleTapped += (_, e) => { if ((e.Source as Control)?.FindAncestorOfType<ListBoxItem>(includeSelf: true) is not null) OpenSelected(); };
        List.KeyDown += (_, e) => { if (e.Key == Key.Enter) OpenSelected(); };
    }

    protected override void OnDataContextChanged(EventArgs e)
    {
        base.OnDataContextChanged(e);
        page?.PropertyChanged -= OnPageChanged;
        page = DataContext as XmbAssetsTool;
        page?.PropertyChanged += OnPageChanged;
    }

    /// <summary>Texts and pictures open in their editor, videos and sounds play.</summary>
    private void OpenSelected()
    {
        if (page is null) return;
        if (page.IsMedia) PlayOrPause();
        else page.EditCommand.Execute(null);
    }

    private void PlayOrPause()
    {
        if (page is not { } current) return;
        if (current.IsStopped) current.PlayCommand.Execute(null);
        else Player.Toggle();
    }

    private void OnPageChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName != nameof(XmbAssetsTool.IsLarge)) return;
        // A hidden list needs no column.
        Parts.ColumnDefinitions[0].Width = page!.IsLarge ? new GridLength(0) : new GridLength(300);
        Parts.ColumnSpacing = page.IsLarge ? 0 : 16;
    }
}
