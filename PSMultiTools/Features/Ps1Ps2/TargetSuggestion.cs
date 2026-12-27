using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps1Ps2;

/// <summary>Fills a target field from the chosen source, as long as the user has not entered another target.</summary>
internal sealed class TargetSuggestion(PathField target)
{
    private string last = "";

    public void Set(string path)
    {
        if (target.IsEmpty || target.Value == last) target.Path = last = path;
    }

    /// <summary>The source with another ending in the same folder: "D:\Game.cue" becomes "D:\Game.VCD".</summary>
    public void SetNextTo(string source, string ending)
    {
        if (File.Exists(source)) Set(Path.Combine(Path.GetDirectoryName(Path.GetFullPath(source))!, Path.GetFileNameWithoutExtension(source) + ending));
    }
}
