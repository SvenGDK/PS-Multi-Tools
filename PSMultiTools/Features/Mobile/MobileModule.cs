using PSMultiTools.Core.Formats;
using PSMultiTools.Tools;

namespace PSMultiTools.Features.Mobile;

/// <summary>Installs the app of PS Multi Tools on phones and tablets.</summary>
internal static class MobileModule
{
    public const string ToolId = "app.mobile";

    public static void Register()
    {
        ViewLocator.Register<MobileAppTool, MobileAppView>();
        ViewLocator.Register<AppleSignInDialog, AppleSignInDialogView>();
        AppHost.Tools.Add(new ToolInfo
        {
            Id = ToolId, Title = Mark("App for phone and tablet"), Description = Mark("Installs PS Multi Tools on your iPhone, iPad or Android device."),
            Icon = "Icon.Smartphone", Group = ToolGroup.Packages, Consoles = [], Accepts = [FileKind.MobileApp],
            Keywords = "mobile iOS iPadOS iPhone iPad Android ipa apk sideload sideloader install QR code adb Apple", Create = () => new MobileAppTool(),
        });
    }
}
