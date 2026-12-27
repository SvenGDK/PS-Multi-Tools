using System.Runtime.InteropServices;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using Avalonia.Threading;
using LibVLCSharp.Shared;
using PSMultiTools.Core.App;
using PSMultiTools.Services;

namespace PSMultiTools.Controls;

/// <summary>
/// Plays a video file inside of a page. VLC decodes into memory and the panel draws the pictures, so it behaves like every other
/// control: it scrolls, is clipped and can have other controls on top. A click pauses and continues.
/// </summary>
public sealed class VideoPanel : Control
{
    /// <summary>Larger videos are scaled down by VLC, which costs less than copying the full pictures.</summary>
    private const uint MaxPictureWidth = 1920;

    public static readonly StyledProperty<string?> SourceProperty = AvaloniaProperty.Register<VideoPanel, string?>(nameof(Source));
    public static readonly StyledProperty<bool> IsLoopingProperty = AvaloniaProperty.Register<VideoPanel, bool>(nameof(IsLooping));
    public static readonly DirectProperty<VideoPanel, bool> IsPlayingProperty = AvaloniaProperty.RegisterDirect<VideoPanel, bool>(nameof(IsPlaying), p => p.IsPlaying);
    public static readonly DirectProperty<VideoPanel, double> PositionProperty = AvaloniaProperty.RegisterDirect<VideoPanel, double>(nameof(Position), p => p.Position, (p, v) => p.Position = v);

    private Session? session;
    private bool isPlaying;
    private double position;

    /// <summary>Path of the file. Null or empty stops.</summary>
    public string? Source { get => GetValue(SourceProperty); set => SetValue(SourceProperty, value); }

    /// <summary>Starts again at the end.</summary>
    public bool IsLooping { get => GetValue(IsLoopingProperty); set => SetValue(IsLoopingProperty, value); }

    public bool IsPlaying { get => isPlaying; private set => SetAndRaise(IsPlayingProperty, ref isPlaying, value); }

    /// <summary>0 to 1. Setting it jumps to the place.</summary>
    public double Position
    {
        get => position;
        set
        {
            if (Math.Abs(value - position) < 0.001) return;
            SetAndRaise(PositionProperty, ref position, Math.Clamp(value, 0, 1));
            session?.Player.Position = (float)position;
        }
    }

    /// <summary>True as soon as the first picture is shown.</summary>
    internal bool HasPicture => session?.Picture is not null;

    /// <summary>Pauses or continues, and starts again after the end.</summary>
    public void Toggle()
    {
        if (session is not { } current) { Start(); return; }
        current.Player.SetPause(IsPlaying);
        IsPlaying = !IsPlaying;
    }

    public override void Render(DrawingContext context)
    {
        // A transparent area, so clicks beside the picture count as well.
        context.FillRectangle(Brushes.Transparent, new Rect(Bounds.Size));
        if (session?.Picture is not { } picture || picture.Size.Width < 1) return;
        double scale = Math.Min(Bounds.Width / picture.Size.Width, Bounds.Height / picture.Size.Height);
        var size = picture.Size * scale;
        context.DrawImage(picture, new Rect(picture.Size), new Rect(new Point((Bounds.Width - size.Width) / 2, (Bounds.Height - size.Height) / 2), size));
    }

    protected override Size MeasureOverride(Size availableSize)
    {
        double width = double.IsFinite(availableSize.Width) ? availableSize.Width : 640;
        double height = width * 9 / 16;
        return new Size(width, double.IsFinite(availableSize.Height) ? Math.Min(availableSize.Height, height) : height);
    }

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property == SourceProperty && VisualRoot is not null) Start();
    }

    protected override void OnAttachedToVisualTree(VisualTreeAttachmentEventArgs e)
    {
        base.OnAttachedToVisualTree(e);
        Start();
    }

    protected override void OnDetachedFromVisualTree(VisualTreeAttachmentEventArgs e)
    {
        Stop();
        base.OnDetachedFromVisualTree(e);
    }

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        if (!e.GetCurrentPoint(this).Properties.IsLeftButtonPressed) return;
        Toggle();
        e.Handled = true;
    }

    private async void Start()
    {
        Stop();
        if (Source is not { Length: > 0 } file || !File.Exists(file)) return;
        AppHost.Sound.Stop();
        if (await Task.Run(() => AppHost.Sound.Library) is not { } library) { AppHost.Toasts.Error(SoundPlayer.MissingText); return; }
        if (file != Source || VisualRoot is null) return;
        var current = session = new Session(library, this);
        current.Player.Volume = AppHost.Settings.SoundVolume;
        current.Player.EndReached += (_, _) => Dispatcher.UIThread.Post(() => OnEnd(current));
        current.Player.EncounteredError += (_, _) => Dispatcher.UIThread.Post(() =>
        {
            if (!ReferenceEquals(session, current)) return;
            Stop();
            AppHost.Toasts.Error(T($"{Path.GetFileName(file)} could not be played."));
        });
        current.Player.PositionChanged += (_, e) => Dispatcher.UIThread.Post(() => { if (ReferenceEquals(session, current)) SetAndRaise(PositionProperty, ref position, e.Position); });
        using var media = new Media(library, file);
        IsPlaying = current.Player.Play(media);
    }

    private void OnEnd(Session finished)
    {
        if (!ReferenceEquals(session, finished)) return;
        if (IsLooping) Start();
        else Stop();
    }

    private void Stop()
    {
        var old = session;
        session = null;
        IsPlaying = false;
        SetAndRaise(PositionProperty, ref position, 0);
        InvalidateVisual();
        // VLC waits for its own threads when it stops, so this must not happen on the window thread.
        if (old is not null) Task.Run(old.Dispose);
    }

    /// <summary>One playing file with its picture memory.</summary>
    private sealed class Session : IDisposable
    {
        private readonly Lock gate = new();
        private readonly VideoPanel panel;
        // VLC keeps pointers to these methods, so they must stay referenced.
        private readonly MediaPlayer.LibVLCVideoFormatCb onFormat;
        private readonly MediaPlayer.LibVLCVideoCleanupCb onCleanup;
        private readonly MediaPlayer.LibVLCVideoLockCb onLock;
        private readonly MediaPlayer.LibVLCVideoDisplayCb onDisplay;
        private nint buffer;
        private int width;
        private int height;
        private bool scheduled;

        public Session(LibVLC library, VideoPanel panel)
        {
            this.panel = panel;
            Player = new MediaPlayer(library);
            (onFormat, onCleanup, onLock, onDisplay) = (OnFormat, OnCleanup, OnLock, OnDisplay);
            Player.SetVideoFormatCallbacks(onFormat, onCleanup);
            Player.SetVideoCallbacks(onLock, null, onDisplay);
        }

        public MediaPlayer Player { get; }

        public WriteableBitmap? Picture { get; private set; }

        public void Dispose()
        {
            try { Player.Stop(); Player.Dispose(); }
            catch (Exception ex) when (ex is VLCException or ObjectDisposedException) { AppLog.Error("The video could not be stopped", ex); }
            OnCleanup(ref buffer);
            Dispatcher.UIThread.Post(() => { Picture?.Dispose(); Picture = null; });
        }

        /// <summary>Asks for 32 bit pictures, not larger than Full HD.</summary>
        private uint OnFormat(ref nint opaque, nint chroma, ref uint videoWidth, ref uint videoHeight, ref uint pitches, ref uint lines)
        {
            if (videoWidth > MaxPictureWidth) { videoHeight = videoHeight * MaxPictureWidth / videoWidth; videoWidth = MaxPictureWidth; }
            Marshal.Copy("RV32"u8.ToArray(), 0, chroma, 4);
            pitches = videoWidth * 4;
            lines = videoHeight;
            lock (gate)
            {
                (width, height) = ((int)videoWidth, (int)videoHeight);
                buffer = Marshal.AllocHGlobal(width * 4 * height);
            }
            return 1;
        }

        private void OnCleanup(ref nint opaque)
        {
            lock (gate)
            {
                if (buffer != 0) Marshal.FreeHGlobal(buffer);
                buffer = 0;
            }
        }

        private nint OnLock(nint opaque, nint planes)
        {
            Marshal.WriteIntPtr(planes, buffer);
            return 0;
        }

        private void OnDisplay(nint opaque, nint picture)
        {
            lock (gate)
            {
                if (scheduled) return;
                scheduled = true;
            }
            Dispatcher.UIThread.Post(Show, DispatcherPriority.Render);
        }

        private unsafe void Show()
        {
            lock (gate)
            {
                scheduled = false;
                if (buffer == 0 || !ReferenceEquals(panel.session, this)) return;
                if (Picture is null || Picture.PixelSize != new PixelSize(width, height))
                {
                    Picture?.Dispose();
                    Picture = new WriteableBitmap(new PixelSize(width, height), new Vector(96, 96), PixelFormat.Bgra8888, AlphaFormat.Opaque);
                }
                using var target = Picture.Lock();
                int row = width * 4;
                for (int y = 0; y < height; y++) Buffer.MemoryCopy((void*)(buffer + (y * row)), (void*)(target.Address + (y * target.RowBytes)), target.RowBytes, row);
            }
            panel.InvalidateVisual();
        }
    }
}
