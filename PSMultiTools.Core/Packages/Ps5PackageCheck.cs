using LibProsperoPkg.PKG;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.Packages;

/// <summary>Checks a PS5 package before it goes to a console. Built on LibProsperoPkg, which knows the rules of kstuff.</summary>
public static class Ps5PackageCheck
{
    /// <param name="contentId">The content ID that the package has to have, or "".</param>
    /// <param name="withContent">Reads the complete package and compares it with its checksums.</param>
    public static CheckReport Run(string path, string contentId, bool withContent, Operation operation)
    {
        operation.Begin(T("Reading the package"));
        using var package = Ps5Package.Open(path);
        operation.Log(ListOf([package.Title, package.ContentId]));

        List<CheckLine> lines = [];
        bool isAccepted = Add(ProsperoPkgValidator.Validate(path, contentId.Length > 0 ? contentId : null), withPassed: false);
        // The library only looks whether there is a content ID and whether it is the expected one.
        if (package.ContentIdProblem is { } problem)
        {
            isAccepted = false;
            string name = T("Content ID");
            operation.Log(Titled(name, problem));
            lines.RemoveAll(l => l.Name == name);
            lines.Add(new CheckLine(CheckState.Wrong, name, problem));
        }
        if (isAccepted) lines.Insert(0, new CheckLine(CheckState.Right, T("Structure"), T($"The package is complete ({ByteSize.Format(package.Size)}).")));
        if (package.IsFakeSigned) lines.Add(new CheckLine(CheckState.Right, T("Image"), T("It is fake-signed, so kstuff can read it.")));

        int start = lines.Count;
        if (package.IsFakeSigned && package.IsComplete) lines.AddRange(CheckPrograms(package, operation));
        bool canStart = lines.Skip(start).All(l => l.State != CheckState.Wrong);

        bool isUndamaged = !withContent || !package.IsComplete || Add(ProsperoPkgValidator.VerifyChecksums(path,
            new DirectProgress<long>(done => operation.Report(done, package.Size, T("Comparing the checksums"))), operation.Token), withPassed: true);

        var (state, summary) = Judge(package, isAccepted, canStart, isUndamaged, withContent);
        return new CheckReport(state, summary, lines);

        // The log has everything, the page only what is of interest.
        bool Add(ProsperoAcceptanceReport report, bool withPassed)
        {
            foreach (var check in report.Checks)
            {
                string name = FromLibrary(check.Name), detail = FromLibrary(check.Detail);
                operation.Log(Titled(name, detail));
                if (withPassed || check.Status != ProsperoCheckStatus.Pass) lines.Add(new CheckLine(StateOf(check.Status), name, detail));
            }
            return report.Accepted;
        }
    }

    private static (CheckState State, string Summary) Judge(Ps5Package package, bool isAccepted, bool canStart, bool isUndamaged, bool withContent)
    {
        if (!isUndamaged) return (CheckState.Wrong, T("The package is damaged. Download or copy it again."));
        if (package.MetadataPath != package.Path || (!package.IsImage && package.Path.EndsWith("_sc.pkg", StringComparison.OrdinalIgnoreCase)))
            return (CheckState.Wrong, T("This is a part of a split package. Merge all parts and check the result."));
        if (!package.IsImage) return (CheckState.Wrong, T("This file only has the details of a package. A console cannot install it."));
        if (!isAccepted) return (CheckState.Wrong, T("A console cannot install this package."));
        if (package.Type == Ps5PackageType.Retail) return (CheckState.Warning, T("The package comes from the store. Only a console with a license for it can use it."));
        if (!package.IsFakeSigned) return (CheckState.Warning, T("kstuff refuses this package. Only consoles for developers can install it."));
        if (!canStart) return (CheckState.Warning, T("kstuff accepts this package, but the app in it cannot start."));
        return (CheckState.Right, withContent ? T("kstuff accepts this package, and the file is undamaged.") : T("kstuff accepts this package."));
    }

    private static IReadOnlyList<CheckLine> CheckPrograms(Ps5Package package, Operation operation)
    {
        operation.Begin(T("Reading the programs"));
        try
        {
            // Fake-signed packages can be opened without their passcode.
            using var image = Ps5Image.Open(package.Path, Ps5Project.DefaultPasscode, Operation.None);
            var report = image.InspectPrograms();
            return [.. Ps5LaunchCheck.DescribeStart(report, package.Param, package.IsAddOn), .. Ps5LaunchCheck.DescribePrograms(report.Modules, operation)];
        }
        catch (UserException ex) { return [new CheckLine(CheckState.Wrong, T("Programs"), ex.Message)]; }
    }

    private static CheckState StateOf(ProsperoCheckStatus status) => status switch
    {
        ProsperoCheckStatus.Pass => CheckState.Right, ProsperoCheckStatus.Warning => CheckState.Warning, ProsperoCheckStatus.Fail => CheckState.Wrong, _ => CheckState.Unknown,
    };
}
