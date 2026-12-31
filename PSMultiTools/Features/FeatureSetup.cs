using PSMultiTools.Features.Burner;
using PSMultiTools.Features.Classics;
using PSMultiTools.Features.Emulators;
using PSMultiTools.Features.Files;
using PSMultiTools.Features.Mobile;
using PSMultiTools.Features.Packages;
using PSMultiTools.Features.Ps1Ps2;
using PSMultiTools.Features.Ps3;
using PSMultiTools.Features.Ps4;
using PSMultiTools.Features.Ps5Library;
using PSMultiTools.Features.Ps5Network;
using PSMultiTools.Features.Ps5Packages;
using PSMultiTools.Features.Psp;
using PSMultiTools.Features.Psx;
using PSMultiTools.Features.Vita;

namespace PSMultiTools.Features;

/// <summary>Registers the tools, libraries and pages of all consoles. One line per module.</summary>
public static class FeatureSetup
{
    public static void RegisterAll()
    {
        PackagesModule.Register();
        EmulatorsModule.Register();
        Ps1Ps2Module.Register();
        Ps3Module.Register();
        Ps4Module.Register();
        Ps5LibraryModule.Register();
        Ps5NetworkModule.Register();
        Ps5PackagesModule.Register();
        PspModule.Register();
        VitaModule.Register();
        PsxModule.Register();
        ClassicsModule.Register();
        FilesModule.Register();
        BurnerModule.Register();
        MobileModule.Register();
    }
}
