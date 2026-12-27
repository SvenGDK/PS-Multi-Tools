using PSMultiTools.Core.Common;
using PSMultiTools.Core.Consoles;
using PSMultiTools.Core.Net;
using PSMultiTools.Features.Shared;
using PSMultiTools.Services;
using PSMultiTools.Tools;
using PSMultiTools.Tools.Fields;

namespace PSMultiTools.Features.Ps5Packages;

/// <summary>Sends a decrypter or dumper payload to the PS5 and shows what it prints.</summary>
public sealed class SelfDecrypterTool : FormTool
{
    private const string Finished = "Dump Complete!";
    private readonly ConsoleAddressField address = ConsoleAddressField.Payload(ConsoleId.PS5);
    private readonly FileField payload = new(T("Payload"), new FileType(T("Payloads"), "*.elf", "*.bin"))
    {
        IsRequired = true, DialogKey = "ps5.payload", Help = T("For example ps5-self-decrypter.elf. It saves its files on the console or on a USB drive."),
    };

    public SelfDecrypterTool()
    {
        RunLabel = T("Send and show output");
        AddSection(null, address, payload, new NoteField(T("Start a payload loader on the console first. The page listens until the payload ends. \"Cancel\" closes the connection.")));
    }

    protected override string JobTitle => T("Running the payload");

    public override void UseFiles(IReadOnlyList<string> files) => payload.TryDrop(files[0]);

    public override void OnShown()
    {
        base.OnShown();
        if (IsIdle) address.Refresh();
    }

    protected override async Task<ToolResult?> ExecuteAsync(Operation operation)
    {
        string text = await PayloadSession.RunAsync(address.Host.Trim(), address.PortNumber, payload.Value, operation.Log, operation);
        if (text.Contains(Finished, StringComparison.OrdinalIgnoreCase)) return new ToolResult(T("The dump is complete. The files are on the console or on its USB drive."));
        return text.Trim().Length == 0
            ? new ToolResult(T("The payload was sent and ended without output.")) { IsWarning = true }
            : new ToolResult(T("The payload ended without reporting a complete dump. See the log.")) { IsWarning = true };
    }
}
