using System.Collections.Specialized;
using CommunityToolkit.Mvvm.ComponentModel;
using PSMultiTools.Services;
using PSMultiTools.Shell;

namespace PSMultiTools.Pages;

/// <summary>List of downloads, uploads, copies and tool runs.</summary>
public sealed partial class ActivityPageViewModel : PageViewModel
{
    public ActivityPageViewModel() => Center.Items.CollectionChanged += OnChanged;

    public override string Title => T("Activity");

    public override string? NavigationKey => "Activity";

    public ActivityCenter Center => AppHost.Activity;

    [ObservableProperty]
    public partial bool IsEmpty { get; private set; } = true;

    private void OnChanged(object? sender, NotifyCollectionChangedEventArgs e) => IsEmpty = Center.Items.Count == 0;
}
