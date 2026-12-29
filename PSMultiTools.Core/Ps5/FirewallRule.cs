using System.Globalization;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Ps5;

/// <summary>Allows a console to reach ports of this computer, and takes the permission back.</summary>
public static class FirewallRule
{
    private const string Name = "PS Multi Tools PKG server";
    private const string MacFirewall = "/usr/libexec/ApplicationFirewall/socketfilterfw";

    /// <summary>What will be changed, for the question before it.</summary>
    public static string Describe(int first, int last) => OperatingSystem.IsMacOS()
        ? T("PS Multi Tools will be added to the allowed programs of the macOS firewall.")
        : OperatingSystem.IsWindows() ? T($"Incoming connections to TCP port {Range(first, last)} will be allowed with the rule \"{Name}\" in the Windows firewall.") : T($"Incoming connections to TCP port {Range(first, last)} will be allowed.");

    /// <summary>The program and its arguments for this system. Fails when no known firewall program is installed.</summary>
    public static (string Program, IReadOnlyList<string> Arguments) Command(int first, int last, bool allow)
    {
        string numbers = Range(first, last);
        if (OperatingSystem.IsWindows())
        {
            string netsh = Path.Combine(Environment.SystemDirectory, "netsh.exe");
            return allow ? (netsh, ["advfirewall", "firewall", "add", "rule", $"name={Name}", "dir=in", "action=allow", "protocol=TCP", $"localport={numbers}"])
                : (netsh, ["advfirewall", "firewall", "delete", "rule", $"name={Name}"]);
        }
        if (OperatingSystem.IsMacOS())
        {
            string app = Environment.ProcessPath ?? throw new UserException(T("The path of the program is unknown."));
            return (MacFirewall, allow ? ["--add", app] : ["--remove", app]);
        }
        if (ExternalTool.OnSystem("ufw") is { } ufw)
        {
            string rule = $"{numbers.Replace('-', ':')}/tcp";
            return (ufw.Path, allow ? ["allow", rule] : ["delete", "allow", rule]);
        }
        if (ExternalTool.OnSystem("firewall-cmd") is { } firewalld) return (firewalld.Path, [allow ? $"--add-port={numbers}/tcp" : $"--remove-port={numbers}/tcp"]);
        throw new UserException(T($"No known firewall program (ufw, firewalld) was found. If a firewall is running on this computer, allow incoming connections to TCP port {numbers} in its settings."));
    }

    public static Task ApplyAsync(int first, int last, bool allow, Operation operation)
    {
        var (program, arguments) = Command(first, last, allow);
        operation.Begin(T("Waiting for administrator rights"));
        return ElevatedCommand.RunAsync(program, arguments, operation);
    }

    private static string Range(int first, int last) => first == last ? first.ToString(CultureInfo.InvariantCulture) : string.Create(CultureInfo.InvariantCulture, $"{first}-{last}");
}
