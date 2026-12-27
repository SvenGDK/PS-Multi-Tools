using PSMultiTools.Core.Common;
using PSMultiTools.Core.Imaging;

namespace PSMultiTools.Core.Packages;

/// <summary>Details of a PS5 app that lies in a folder.</summary>
public sealed record Ps5AppFolder(string Path, Ps5ParamInfo Param, byte[]? Icon)
{
    /// <summary>Reads sce_sys/param.json and the icon. Null when the folder is not an app.</summary>
    public static Ps5AppFolder? TryOpen(string folder)
    {
        string system = System.IO.Path.Combine(folder, "sce_sys"), param = System.IO.Path.Combine(system, "param.json");
        if (!File.Exists(param)) return null;
        return new Ps5AppFolder(folder, Ps5ParamInfo.Parse(File.ReadAllText(param)), ReadPicture(system, "icon0.png", "icon0.dds"));
    }

    /// <summary>The first readable picture as PNG.</summary>
    private static byte[]? ReadPicture(string folder, params ReadOnlySpan<string> names)
    {
        foreach (string name in names)
        {
            string path = System.IO.Path.Combine(folder, name);
            if (!File.Exists(path) || ByteSize.OfFile(path) > 64 << 20) continue;
            try { return Pictures.ToPng(File.ReadAllBytes(path)); }
            catch (Exception ex) when (ex is UserException or IOException or UnauthorizedAccessException) { /* The next one may be readable. */ }
        }
        return null;
    }
}
