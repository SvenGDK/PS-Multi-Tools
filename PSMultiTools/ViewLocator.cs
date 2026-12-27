using System.Runtime.CompilerServices;
using Avalonia.Controls;
using Avalonia.Controls.Templates;
using Avalonia.VisualTree;

namespace PSMultiTools;

/// <summary>
/// Finds the view of a view model. Every view model type is registered once, without reflection.
/// A view is kept as long as its view model, so a page looks the same after going back to it.
/// </summary>
public sealed class ViewLocator : IDataTemplate
{
    private static readonly Dictionary<Type, Func<Control>> Factories = [];
    private static readonly ConditionalWeakTable<object, Control> Kept = [];

    /// <summary>Connects a view model with its view. Derived view models use the view of their base class when they have none.</summary>
    public static void Register<TViewModel, TView>() where TView : Control, new() => Factories[typeof(TViewModel)] = static () => new TView();

    public static bool Has(Type viewModel) => Find(viewModel) is not null;

    public bool Match(object? data) => data is not null && Find(data.GetType()) is not null;

    public Control? Build(object? data)
    {
        if (data is null) return null;
        if (Kept.TryGetValue(data, out var known) && known.Parent is null && known.GetVisualParent() is null) return known;
        if (Find(data.GetType()) is not { } create) return null;
        var view = create();
        // An own data context, so the bindings do not lose their source while the view is not shown.
        view.DataContext = data;
        Kept.AddOrUpdate(data, view);
        return view;
    }

    private static Func<Control>? Find(Type? type)
    {
        for (; type is not null && type != typeof(object); type = type.BaseType)
            if (Factories.TryGetValue(type, out var create)) return create;
        return null;
    }
}
