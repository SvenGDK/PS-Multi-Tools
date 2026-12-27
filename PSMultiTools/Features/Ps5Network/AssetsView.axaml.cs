using Avalonia.Controls;

namespace PSMultiTools.Features.Ps5Network;

public sealed partial class AssetsView : UserControl
{
    public AssetsView()
    {
        InitializeComponent();
        PlayButton.Click += (_, _) => Player.Toggle();
        StopButton.Click += (_, _) =>
        {
            Player.Position = 0;
            if (Player.IsPlaying) Player.Toggle();
        };
    }
}
