using System.ComponentModel;

namespace PSMultiTools.Services;

/// <summary>
/// Lets a page listen to a part of the program that lives longer than the page. Pages are created again when the language changes, and the old
/// ones must not stay in memory because of their handlers. So the handler gets the page as argument and does not hold it.
/// </summary>
internal static class WeakListener
{
    public static void Listen<TPage>(this INotifyPropertyChanged source, TPage page, Action<TPage, string?> changed) where TPage : class
    {
        var reference = new WeakReference<TPage>(page);
        source.PropertyChanged += OnChanged;

        void OnChanged(object? sender, PropertyChangedEventArgs e)
        {
            if (reference.TryGetTarget(out var target)) changed(target, e.PropertyName); else source.PropertyChanged -= OnChanged;
        }
    }
}

/// <summary>An event for all pages that does not keep them in memory.</summary>
internal sealed class PageEvent<TValue>
{
    private readonly List<Func<TValue, bool>> handlers = [];

    public void Listen<TPage>(TPage page, Action<TPage, TValue> handler) where TPage : class
    {
        var reference = new WeakReference<TPage>(page);
        handlers.Add(value =>
        {
            if (!reference.TryGetTarget(out var target)) return false;
            handler(target, value);
            return true;
        });
    }

    public void Raise(TValue value)
    {
        foreach (var handler in handlers.ToList()) if (!handler(value)) handlers.Remove(handler);
    }
}
