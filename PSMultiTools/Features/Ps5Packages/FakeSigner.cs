using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Runs the bundled program make_fself_ps5 for one file.</summary>
internal static class FakeSigner
{
    public static ExternalTool Program => ExternalTool.Bundled("make_fself_ps5");

    /// <summary>Signs a decrypted program into a new file. An existing target is only replaced by a complete result.</summary>
    public static async Task SignAsync(string source, string target, Operation operation)
    {
        string part = Path.Combine(Path.GetDirectoryName(Path.GetFullPath(target))!, $".{Path.GetFileName(target)}.{Guid.NewGuid():N}.part");
        try
        {
            var run = await Program.RunAsync([source, part], operation, new ToolRunOptions { LogOutput = false });
            if (!run.Succeeded || !File.Exists(part) || Ps5Executables.Identify(part) != Ps5ExecutableKind.Signed)
                throw new UserException(Sentences(T($"{Path.GetFileName(source)} could not be signed."), run.LastLine));
            File.Move(part, target, overwrite: true);
        }
        finally { File.Delete(part); }
    }
}
