using System.Globalization;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Ps5;

/// <summary>Allows a console to reach a port of this computer, and takes the permission back.</summary>
public static class FirewallRule
{
    private const string Name = "PS Multi Tools PKG server";
    private const string MacFirewall = "/usr/libexec/ApplicationFirewall/socketfilterfw";

    /// <summary>What will be changed, for the question before it.</summary>
    public static string Describe(int port) => OperatingSystem.IsMacOS()
        ? T("PS Multi Tools will be added to the allowed programs of the macOS firewall.")
        : OperatingSystem.IsWindows() ? T($"Incoming connections to TCP port {port} will be allowed with the rule \"{Name}\" in the Windows firewall.") : T($"Incoming connections to TCP port {port} will be allowed.");

    /// <summary>The program and its arguments for this system. Fails when no known firewall program is installed.</summary>
    public static (string Program, IReadOnlyList<string> Arguments) Command(int port, bool allow)
    {
        string number = port.ToString(CultureInfo.InvariantCulture);
        if (OperatingSystem.IsWindows())
        {
            string netsh = Path.Combine(Environment.SystemDirectory, "netsh.exe");
            return allow ? (netsh, ["advfirewall", "firewall", "add", "rule", $"name={Name}", "dir=in", "action=allow", "protocol=TCP", $"localport={number}"])
                : (netsh, ["advfirewall", "firewall", "delete", "rule", $"name={Name}"]);
        }
        if (OperatingSystem.IsMacOS())
        {
            string app = Environment.ProcessPath ?? throw new UserException(T("The path of the program is unknown."));
            return (MacFirewall, allow ? ["--add", app] : ["--remove", app]);
        }
        if (ExternalTool.OnSystem("ufw") is { } ufw) return (ufw.Path, allow ? ["allow", $"{number}/tcp"] : ["delete", "allow", $"{number}/tcp"]);
        if (ExternalTool.OnSystem("firewall-cmd") is { } firewalld) return (firewalld.Path, [allow ? $"--add-port={number}/tcp" : $"--remove-port={number}/tcp"]);
        throw new UserException(T($"No known firewall program (ufw, firewalld) was found. If a firewall is running on this computer, allow incoming connections to TCP port {number} in its settings."));
    }

    public static Task ApplyAsync(int port, bool allow, Operation operation)
    {
        var (program, arguments) = Command(port, allow);
        operation.Begin(T("Waiting for administrator rights"));
        return ElevatedCommand.RunAsync(program, arguments, operation);
    }
}
