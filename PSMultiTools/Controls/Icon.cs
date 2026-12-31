using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Documents;
using Avalonia.Media;

namespace PSMultiTools.Controls;

/// <summary>Draws one icon of the 24x24 stroke set (Theme/Icons.axaml) in the current text color.</summary>
public sealed class Icon : Control
{
    public static readonly StyledProperty<Geometry?> DataProperty = AvaloniaProperty.Register<Icon, Geometry?>(nameof(Data));
    public static readonly StyledProperty<string?> KeyProperty = AvaloniaProperty.Register<Icon, string?>(nameof(Key));
    public static readonly StyledProperty<double> SizeProperty = AvaloniaProperty.Register<Icon, double>(nameof(Size), 18);
    public static readonly StyledProperty<double> WeightProperty = AvaloniaProperty.Register<Icon, double>(nameof(Weight), 1.75);
    public static readonly StyledProperty<IBrush?> ForegroundProperty = TextElement.ForegroundProperty.AddOwner<Icon>();

    static Icon()
    {
        AffectsRender<Icon>(DataProperty, KeyProperty, ForegroundProperty, WeightProperty);
        AffectsMeasure<Icon>(SizeProperty);
    }

    /// <summary>The names of all icon resources start with it.</summary>
    private const string Prefix = "Icon.";

    /// <summary>Icons that point to the start or end of a line. They are turned around for languages that are written from right to left, all others stay.</summary>
    private static readonly string[] Directional =
    [
        "ArrowLeft", "ArrowRight", "ChevronLeft", "ChevronRight", "FileInput", "FileOutput", "FolderInput", "FolderOutput", "FolderTree", "List", "ListChecks", "ListMusic", "ListTree", "LogOut", "PanelLeft",
        "Redo2", "Send", "Undo2", "Volume2", "VolumeX",
    ];

    private bool isDirectional;

    protected override bool BypassFlowDirectionPolicies => !isDirectional;

    public Geometry? Data { get => GetValue(DataProperty); set => SetValue(DataProperty, value); }

    /// <summary>Name of the icon resource, for example "Icon.Download". Used where the icon comes from data. An empty or unknown name draws nothing.</summary>
    public string? Key { get => GetValue(KeyProperty); set => SetValue(KeyProperty, value); }

    public double Size { get => GetValue(SizeProperty); set => SetValue(SizeProperty, value); }

    /// <summary>Stroke width on the 24x24 grid.</summary>
    public double Weight { get => GetValue(WeightProperty); set => SetValue(WeightProperty, value); }

    public IBrush? Foreground { get => GetValue(ForegroundProperty); set => SetValue(ForegroundProperty, value); }

    protected override Size MeasureOverride(Size availableSize) => new(Size, Size);

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property != DataProperty && change.Property != KeyProperty) return;
        bool points = Data is { } data ? Directional.Any(name => ReferenceEquals(Find(Prefix + name), data))
            : Key is { } key && key.StartsWith(Prefix, StringComparison.Ordinal) && Directional.Contains(key[Prefix.Length..]);
        if (points == isDirectional) return;
        isDirectional = points;
        InvalidateMirrorTransform();
    }

    private static Geometry? Find(string key) => Application.Current?.TryGetResource(key, null, out object? found) == true ? found as Geometry : null;

    public override void Render(DrawingContext context)
    {
        var geometry = Data ?? (Key is { } key ? Find(key) : null);
        if (geometry is null || Foreground is not { } brush) return;
        double scale = Size / 24;
        var transform = Matrix.CreateScale(scale, scale) * Matrix.CreateTranslation((Bounds.Width - Size) / 2, (Bounds.Height - Size) / 2);
        using (context.PushTransform(transform))
            context.DrawGeometry(null, new Pen(brush, Weight, lineCap: PenLineCap.Round, lineJoin: PenLineJoin.Round), geometry);
    }
}
