using CommunityToolkit.Mvvm.ComponentModel;

namespace PSMultiTools.Shell;

/// <summary>Everything that can be shown in the content area of the window.</summary>
public abstract class PageViewModel : ObservableObject
{
    public abstract string Title { get; }

    /// <summary>Entry of the side bar that is highlighted while the page is open.</summary>
    public virtual string? NavigationKey => null;

    /// <summary>True for pages that use the whole area and scroll their parts themselves.</summary>
    public virtual bool FillsWindow => false;

    /// <summary>Called when the page becomes visible.</summary>
    public virtual void OnShown() { }

    /// <summary>Called when another page takes its place. Running jobs continue.</summary>
    public virtual void OnHidden() { }
}
