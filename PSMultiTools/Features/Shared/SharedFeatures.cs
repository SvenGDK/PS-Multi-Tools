namespace PSMultiTools.Features.Shared;

/// <summary>Views of the shared fields. Every module that uses them calls <see cref="Register"/>; more than one call does no harm.</summary>
internal static class SharedFeatures
{
    public static void Register()
    {
        ViewLocator.Register<ConsoleAddressField, ConsoleAddressFieldView>();
        ViewLocator.Register<ConsoleSearchDialog, ConsoleSearchDialogView>();
        ViewLocator.Register<FindConsolesTool, FindConsolesView>();
    }
}
