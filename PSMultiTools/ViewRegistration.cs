using PSMultiTools.Catalog;
using PSMultiTools.Dialogs;
using PSMultiTools.Library;
using PSMultiTools.Pages;
using PSMultiTools.Tools;

namespace PSMultiTools;

/// <summary>Views that all consoles share.</summary>
internal static class ViewRegistration
{
    public static void RegisterShared()
    {
        ViewLocator.Register<HomePageViewModel, HomePageView>();
        ViewLocator.Register<ActivityPageViewModel, ActivityPageView>();
        ViewLocator.Register<SettingsPageViewModel, SettingsPageView>();
        ViewLocator.Register<AboutPageViewModel, AboutPageView>();
        ViewLocator.Register<ConsolePageViewModel, ConsolePageView>();
        ViewLocator.Register<ToolListViewModel, ToolListView>();
        ViewLocator.Register<ConnectionViewModel, ConnectionView>();
        ViewLocator.Register<CatalogViewModel, CatalogView>();
        ViewLocator.Register<GuidesViewModel, GuidesView>();
        ViewLocator.Register<LibraryViewModel, LibraryView>();
        ViewLocator.Register<FormTool, FormToolView>();
        ViewLocator.Register<ChoiceDialog, ChoiceDialogView>();
        ViewLocator.Register<PromptDialog, PromptDialogView>();
        ViewLocator.Register<ToolChoiceDialog, ToolChoiceDialogView>();
    }
}
