using System.Diagnostics;
using System.Text;
using System.Text.RegularExpressions;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;

namespace PSMultiTools.Core.External;

/// <summary>Result of an external program.</summary>
public sealed record ToolRun(int ExitCode, string Output, string Errors)
{
    public bool Succeeded => ExitCode == 0;

    /// <summary>The last line that is not empty, useful for error messages.</summary>
    public string LastLine => (Errors + "\n" + Output).Split('\n').Select(l => l.Trim()).LastOrDefault(l => l.Length > 0) ?? "";
}

/// <summary>Options of one start of an external program.</summary>
public sealed class ToolRunOptions
{
    /// <summary>Defaults to the folder of the program.</summary>
    public string? WorkingDirectory { get; init; }

    /// <summary>Text written to the program after the start.</summary>
    public string? Input { get; init; }

    /// <summary>Called for every line of output, on a worker thread.</summary>
    public Action<string>? OnLine { get; init; }

    /// <summary>Shows each line in the log of the page.</summary>
    public bool LogOutput { get; init; } = true;

    /// <summary>Starts a Windows program through Wine on other systems.</summary>
    public bool UseWine { get; init; }

    public Encoding? Encoding { get; init; }

    public IReadOnlyDictionary<string, string>? Environment { get; init; }

    /// <summary>Takes the raw output of a program that writes data instead of text. The program is stopped when this fails.</summary>
    public Func<Stream, Task>? ReadOutput { get; init; }

    /// <summary>
    /// Asks the program to end by itself after a cancellation, for programs that must finish a step first. Returns false when that is
    /// not possible. Without an answer within <see cref="StopTimeout"/> the program is stopped the hard way.
    /// </summary>
    public Func<Process, bool>? RequestStop { get; init; }

    public TimeSpan StopTimeout { get; init; } = TimeSpan.FromSeconds(20);

    /// <summary>Stops with a message when a library is missing and the system cannot start the program. Off for callers that explain it themselves.</summary>
    public bool ExplainStartProblems { get; init; } = true;

    /// <summary>Called with the running program, for example to measure how much it has written.</summary>
    public Action<Process>? OnStarted { get; init; }
}

/// <summary>A program in the Tools folder or on the system.</summary>
public sealed partial class ExternalTool
{
    private ExternalTool(string name, string path) => (Name, Path) = (name, path);

    public string Name { get; }

    public string Path { get; }

    public bool Exists => File.Exists(Path);

    /// <summary>
    /// A bundled program by name without extension, for example "hdl_dump" or "ps3netsrv/ps3netsrv".
    /// </summary>
    public static ExternalTool Bundled(string name)
    {
        string path = AppPaths.Tool([.. name.Split('/')]);
        if (OperatingSystem.IsWindows() && !System.IO.Path.HasExtension(path)) path += ".exe";
        return new ExternalTool(name, path);
    }

    /// <summary>A Windows program that keeps its .exe name on every system and runs through Wine there.</summary>
    public static ExternalTool WindowsOnly(string relativePath) => new(relativePath, AppPaths.Tool([.. relativePath.Split('/')]));

    /// <summary>A program at a fixed place.</summary>
    public static ExternalTool At(string path) => new(System.IO.Path.GetFileNameWithoutExtension(path), path);

    /// <summary>A program of the operating system, searched in PATH. Null when it is not installed.</summary>
    public static ExternalTool? OnSystem(string name)
    {
        string[] extensions = OperatingSystem.IsWindows() ? [".exe", ".cmd", ".bat"] : [""];
        IEnumerable<string> folders = (System.Environment.GetEnvironmentVariable("PATH") ?? "").Split(System.IO.Path.PathSeparator, StringSplitOptions.RemoveEmptyEntries);
        if (!OperatingSystem.IsWindows()) folders = folders.Concat(["/usr/bin", "/usr/local/bin", "/opt/homebrew/bin", "/usr/sbin", "/sbin"]);
        foreach (string folder in folders)
            foreach (string extension in extensions)
            {
                string candidate = System.IO.Path.Combine(folder.Trim('"'), name + extension);
                if (File.Exists(candidate)) return new ExternalTool(name, candidate);
            }
        return null;
    }

    /// <summary>
    /// The program that runs Windows programs, or null. On FreeBSD "wine" stops when the packages for 32-bit programs are missing. All
    /// programs that are used here have 64 bits.
    /// </summary>
    public static ExternalTool? Wine => (FreeBsd.IsHost ? OnSystem("wine64.bin") : null) ?? OnSystem("wine") ?? OnSystem("wine64");

    /// <summary>Stops with a message that names the missing file.</summary>
    public void Require()
    {
        if (!Exists) throw new UserException(T($"The program {System.IO.Path.GetFileName(Path)} is missing. Put it into {System.IO.Path.GetDirectoryName(Path)}."));
    }

    /// <summary>Runs the program and waits for its end. Cancelling stops it with all programs it started.</summary>
    public async Task<ToolRun> RunAsync(IEnumerable<string> arguments, Operation operation, ToolRunOptions? options = null)
    {
        options ??= new ToolRunOptions();
        using var process = Create(arguments, options);
        var output = new StringBuilder();
        var errors = new StringBuilder();

        void Receive(StringBuilder target, string line)
        {
            line = line.TrimEnd('\r', '\n');
            lock (target) target.Append(line).Append('\n');
            if (line.Length == 0) return;
            options.OnLine?.Invoke(line);
            if (options.LogOutput) operation.Log(line);
        }

        Start(process);
        options.OnStarted?.Invoke(process);
        using var registration = operation.Token.Register(() => Stop(process, options));
        var reading = Task.WhenAll(options.ReadOutput is { } read ? ReadDataAsync(process, options, read) : ReadLinesAsync(process.StandardOutput, l => Receive(output, l)), ReadLinesAsync(process.StandardError, l => Receive(errors, l)));
        try
        {
            if (options.Input is { } input) await process.StandardInput.WriteAsync(input).ConfigureAwait(false);
            process.StandardInput.Close();
        }
        catch (IOException) { /* The program ended before it read its input. */ }

        await process.WaitForExitAsync(CancellationToken.None).ConfigureAwait(false);
        await reading.ConfigureAwait(false);
        operation.ThrowIfCancelled();
        if (options.ExplainStartProblems && DescribeStartProblem(process.ExitCode, errors.ToString()) is { } problem) throw new UserException(T($"{Name} cannot start. {problem}"));
        return new ToolRun(process.ExitCode, output.ToString(), errors.ToString());
    }

    /// <summary>Names the library that a program needs and the system does not have. Null when the program has started.</summary>
    internal static string? DescribeStartProblem(int exitCode, string errors)
    {
        const uint LibraryNotFound = 0xC0000135, FunctionNotFound = 0xC0000139, WrongFormat = 0xC000007B;
        if (unchecked((uint)exitCode) is LibraryNotFound or FunctionNotFound or WrongFormat)
            return T("This computer has no suitable Visual C++ runtime. The Installation page of the documentation has the links.");
        if (MissingOnLinux().Match(errors) is { Success: true } linux)
            return T($"The library {linux.Groups[1].Value} is missing. Run the installer script for your system in the Installers folder, or install the package that contains it.");
        if (NewerLinux().Match(errors) is { Success: true } newer)
            return FreeBsd.IsHost ? T("It needs a newer Linux than the one in the Linux layer of FreeBSD.")
                : T($"It needs a newer Linux with glibc {newer.Groups[1].Value}, for example Debian 13, Ubuntu 24.04 or Fedora 39.");
        if (MissingOnMac().Match(errors) is { Success: true } mac) return T($"The library {System.IO.Path.GetFileName(mac.Groups[1].Value)} is missing. Install its package with Homebrew.");
        return null;
    }

    [GeneratedRegex(@"error while loading shared libraries: ([^:\s]+)")]
    private static partial Regex MissingOnLinux();

    [GeneratedRegex(@"version .GLIBC_([\d.]+)' not found")]
    private static partial Regex NewerLinux();

    [GeneratedRegex(@"Library not loaded: (\S+)")]
    private static partial Regex MissingOnMac();

    /// <summary>Runs the program and stops with its last message when it reports an error.</summary>
    public async Task<ToolRun> RunCheckedAsync(IEnumerable<string> arguments, Operation operation, ToolRunOptions? options = null)
    {
        var run = await RunAsync(arguments, operation, options).ConfigureAwait(false);
        if (!run.Succeeded) throw new UserException(Sentences(T($"{Name} stopped with error {run.ExitCode}."), run.LastLine));
        return run;
    }

    /// <summary>Starts a program with its own window, such as an emulator, and does not wait for it.</summary>
    /// <param name="hideWindow">For programs that have a window, but are only used through their arguments.</param>
    public Process Launch(IEnumerable<string> arguments, string? workingDirectory = null, bool hideWindow = false, IReadOnlyDictionary<string, string>? environment = null)
    {
        Require();
        MakeExecutable(Path);
        var start = new ProcessStartInfo(Path) { UseShellExecute = false, WorkingDirectory = workingDirectory ?? System.IO.Path.GetDirectoryName(Path)! };
        if (hideWindow) start.WindowStyle = ProcessWindowStyle.Hidden;
        foreach (string argument in arguments) start.ArgumentList.Add(argument);
        AddLibraryFolders(start);
        HelpAppImage(start);
        if (environment is not null) foreach (var (key, value) in environment) start.Environment[key] = value;
        try { return Process.Start(start) ?? throw new UserException(T($"{Name} could not be started.")); }
        catch (System.ComponentModel.Win32Exception ex) { throw NotStarted(ex); }
    }

    private UserException NotStarted(System.ComponentModel.Win32Exception error)
    {
        const int WrongProcessor = 86;
        return new UserException(OperatingSystem.IsMacOS() && error.NativeErrorCode == WrongProcessor
            ? T($"{Name} is a program for Intel processors and needs Rosetta. Install it once in the terminal with this command: softwareupdate --install-rosetta")
            : T($"{Name} could not be started. {error.Message}"), error);
    }

    /// <summary>Runs a Windows program with administrator rights, for example a driver installer. Windows asks the user first.</summary>
    /// <returns>Exit code, or null when the user refused.</returns>
    public async Task<int?> RunElevatedAsync(IEnumerable<string> arguments, CancellationToken token)
    {
        Require();
        var start = new ProcessStartInfo(Path) { UseShellExecute = true, Verb = "runas", WorkingDirectory = System.IO.Path.GetDirectoryName(Path)! };
        foreach (string argument in arguments) start.ArgumentList.Add(argument);
        const int RefusedByUser = 1223;
        try
        {
            using var process = Process.Start(start) ?? throw new UserException(T($"{Name} could not be started."));
            await process.WaitForExitAsync(token).ConfigureAwait(false);
            return process.ExitCode;
        }
        catch (System.ComponentModel.Win32Exception ex) when (ex.NativeErrorCode == RefusedByUser) { return null; }
        catch (System.ComponentModel.Win32Exception ex) { throw new UserException(T($"{Name} could not be started. {ex.Message}"), ex); }
    }

    private Process Create(IEnumerable<string> arguments, ToolRunOptions options)
    {
        Require();
        string program = Path;
        var list = new List<string>();
        if (options.UseWine && !OperatingSystem.IsWindows())
        {
            program = Wine?.Path ?? throw new UserException(T($"{Name} is a Windows program and needs Wine. Install Wine first."));
            list.Add(Path);
        }
        else MakeExecutable(Path);
        list.AddRange(arguments);

        var start = new ProcessStartInfo(program)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardInputEncoding = options.Encoding,
            StandardOutputEncoding = options.Encoding ?? Encoding.UTF8,
            StandardErrorEncoding = options.Encoding ?? Encoding.UTF8,
            WorkingDirectory = options.WorkingDirectory ?? System.IO.Path.GetDirectoryName(Path)!,
        };
        foreach (string argument in list) start.ArgumentList.Add(argument);
        AddLibraryFolders(start);
        HelpAppImage(start);
        if (options.UseWine) KeepDesktop(start);
        if (options.Environment is { } environment) foreach (var (key, value) in environment) start.Environment[key] = value;
        return new Process { StartInfo = start };
    }

    /// <summary>
    /// At its first start Wine adds file types and menu entries to the desktop of the user. Nobody needs them for programs without a
    /// window. Its notes for developers do not belong into the log either.
    /// </summary>
    private static void KeepDesktop(ProcessStartInfo start)
    {
        const string Overrides = "WINEDLLOVERRIDES", NoMenus = "winemenubuilder.exe=d";
        start.Environment[Overrides] = start.Environment.TryGetValue(Overrides, out string? own) && !string.IsNullOrEmpty(own) ? $"{own};{NoMenus}" : NoMenus;
        start.Environment.TryAdd("WINEDEBUG", "fixme-all");
    }

    /// <summary>The programs look for libraries where Homebrew keeps them on Intel processors. On Apple processors it uses another folder.</summary>
    private static void AddLibraryFolders(ProcessStartInfo start)
    {
        if (!OperatingSystem.IsMacOS()) return;
        const string Homebrew = "/opt/homebrew";
        start.Environment.TryAdd("DYLD_FALLBACK_LIBRARY_PATH", $"{Homebrew}/lib:{Homebrew}/opt/openssl@3/lib:{Homebrew}/opt/libusb-compat/lib:{Homebrew}/opt/libusb/lib:/usr/local/lib:/usr/lib");
    }

    /// <summary>An AppImage opens its files with FUSE. On systems without it, the AppImage has to extract them at every start.</summary>
    private static void HelpAppImage(ProcessStartInfo start)
    {
        if (OperatingSystem.IsLinux() && IsAppImage(start.FileName) && OnSystem("fusermount3") is null && OnSystem("fusermount") is null)
            start.Environment.TryAdd("APPIMAGE_EXTRACT_AND_RUN", "1");
    }

    /// <summary>An AppImage is a program with the letters AI and its type behind the first eight bytes.</summary>
    internal static bool IsAppImage(string path)
    {
        Span<byte> head = stackalloc byte[11];
        try
        {
            using var file = File.OpenRead(path);
            return file.ReadAtLeast(head, head.Length, throwOnEndOfStream: false) == head.Length && head.StartsWith("\u007FELF"u8) && head[8..10].SequenceEqual("AI"u8);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { return false; }
    }

    private void Start(Process process)
    {
        try { process.Start(); }
        catch (System.ComponentModel.Win32Exception ex) { throw NotStarted(ex); }
    }

    /// <summary>Splits at line feeds and at carriage returns, because many tools redraw their progress line.</summary>
    private static async Task ReadLinesAsync(StreamReader reader, Action<string> receive)
    {
        char[] buffer = new char[4096];
        var line = new StringBuilder();
        for (int read; (read = await reader.ReadAsync(buffer).ConfigureAwait(false)) > 0;)
        {
            foreach (char c in buffer.AsSpan(0, read))
            {
                if (c is '\n' or '\r') { if (line.Length > 0) receive(line.ToString()); line.Clear(); }
                else if (c == '\b') { if (line.Length > 0) line.Length--; }
                else line.Append(c);
            }
        }
        if (line.Length > 0) receive(line.ToString());
    }

    private static async Task ReadDataAsync(Process process, ToolRunOptions options, Func<Stream, Task> read)
    {
        try { await read(process.StandardOutput.BaseStream).ConfigureAwait(false); }
        catch (Exception ex) when (ex is not OperationCanceledException)
        {
            // Nobody takes the output any more, so the program would wait forever. After a cancellation it was asked to stop already.
            Stop(process, options);
            throw;
        }
    }

    private static void Stop(Process process, ToolRunOptions options)
    {
        if (options.RequestStop is null || !options.RequestStop(process)) { Kill(process); return; }
        _ = Task.Delay(options.StopTimeout).ContinueWith(_ => Kill(process), TaskScheduler.Default);
    }

    private static void Kill(Process process)
    {
        try { process.Kill(entireProcessTree: true); }
        catch (Exception ex) when (ex is InvalidOperationException or System.ComponentModel.Win32Exception or AggregateException) { /* Already ended. */ }
    }

    /// <summary>Archives created on Windows lose the execute permission, so it is set before the start.</summary>
    public static void MakeExecutable(string path)
    {
        if (OperatingSystem.IsWindows()) return;
        const UnixFileMode Execute = UnixFileMode.UserExecute | UnixFileMode.GroupExecute | UnixFileMode.OtherExecute;
        try
        {
            var mode = File.GetUnixFileMode(path);
            if ((mode & UnixFileMode.UserExecute) == 0) File.SetUnixFileMode(path, mode | Execute);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { AppLog.Error($"{path} could not be made executable", ex); }
    }
}
