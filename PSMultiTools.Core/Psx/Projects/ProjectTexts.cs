using System.Security;
using System.Text;

namespace PSMultiTools.Core.Psx.Projects;

/// <summary>The small files of a project that have a fixed content.</summary>
public static class ProjectTexts
{
    /// <summary>SYSTEM.CNF: the PSX starts EXECUTE.KELF from the partition.</summary>
    public static byte[] SystemCnf { get; } = "BOOT2 = pfs:/EXECUTE.KELF\r\nVER = 1.01\r\nVMODE = NTSC\r\nHDDUNITPOWER = NICHDD\r\n"u8.ToArray();

    /// <summary>DISCS.TXT for POPSTARTER: always four lines, empty ones for discs that do not exist. The last line has no end.</summary>
    public static byte[] DiscsTxt(int discs)
    {
        var lines = Enumerable.Range(0, PsxProject.MaxDiscs).Select(i => i < discs ? PsxProject.DiscName(i) : "");
        return Encoding.UTF8.GetBytes(string.Join("\r\n", lines));
    }

    /// <summary>
    /// man.xml: the manual with a background and one page for each screenshot. Every page has its own id, otherwise the menu finds only the first.
    /// </summary>
    /// <param name="pages">Names of the pictures in res\image, for example "1.png".</param>
    public static byte[] Manual(string title, IReadOnlyList<string> pages)
    {
        var text = new StringBuilder();
        void Line(string line = "") => text.Append(line).Append("\r\n");
        Line("""<?xml version="1.0" encoding="UTF-8"?>""");
        Line();
        Line("""<MANUAL version="1.0">""");
        Line();
        Line("""<IMG id="bg" src="./image/0.png" />""");
        Line();
        Line("""<MENUGROUP id="TOP">""");
        Line($"""<TITLE id="TOP-TITLE" label="{SecurityElement.Escape(TextLines.Clean(title))}" />""");
        Line("<ITEM id=\"M00\" label=\"Screenshots\"\tpage=\"PIC0000\" />");
        Line("</MENUGROUP>");
        Line();
        Line("<PAGEGROUP>");
        for (int i = 0; i < pages.Count; i++) Line($"""<PAGE id="PIC{i:0000}" src="./image/{SecurityElement.Escape(pages[i])}" retitem="M00" retgroup="TOP" />""");
        Line("</PAGEGROUP>");
        Line("</MANUAL>");
        Line();
        return Encoding.UTF8.GetBytes(text.ToString());
    }
}
