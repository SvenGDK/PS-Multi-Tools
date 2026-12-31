using PSMultiTools.Core.Mobile;
using PSMultiTools.Core.Mobile.Apple;

namespace PSMultiTools.Features.Mobile;

/// <summary>A connected iPhone, iPad or Android device in the list. A new object takes its place when something has changed.</summary>
/// <param name="Installed">Version of the app on the device, or null.</param>
public sealed record MobileDeviceRow(AppleDevice? Apple, AndroidDevice? Android, string? Installed)
{
    /// <summary>The same for all rows of one device.</summary>
    public string Key => Apple?.Connection.Udid ?? Android!.Serial;

    public string Name => Apple?.Name ?? Android!.Name;

    public string Icon => Apple?.Kind == "iPad" ? "Icon.Tablet" : "Icon.Smartphone";

    /// <summary>True when the version of the app on the device can be read.</summary>
    internal bool IsReadable => Apple is { IsTrusted: true } || Android is { State: AndroidState.Ready };

    private bool IsTooOld => Apple is { System.Major: < 17 } || (Android is { State: AndroidState.Ready } android && int.TryParse(android.System.Split('.')[0], out int version) && version < 8);

    public bool CanInstall => !IsTooOld && Android?.State is null or AndroidState.Ready;

    /// <summary>For example "iOS 27.3.1".</summary>
    public string System => Apple?.SystemName ?? $"Android {Android!.System}".TrimEnd();

    /// <summary>What the user has to do first, or the version of the app on the device.</summary>
    public string Details => IsTooOld ? Apple is not null ? T("The app needs iOS 17 or newer.") : T("The app needs Android 8 or newer.") : Android?.State switch
    {
        AndroidState.NotAllowed => T("Allow USB debugging on the device."),
        AndroidState.NoPermission => T("Your user has no rights for this device. Install the package with the udev rules for Android of your system and connect it again."),
        AndroidState.Offline => T("The device does not answer. Unlock it or connect it again."),
        _ => Installed is null ? T("The app is not installed yet.") : T($"Version {Installed} of the app is installed."),
    };

    public string ButtonLabel => Installed is null ? T("Install") : T("Install again");
}
