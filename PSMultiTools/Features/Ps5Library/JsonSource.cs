using System.Text;
using PSMultiTools.Core.App;
using PSMultiTools.Core.Common;
using PSMultiTools.Core.Library;
using PSMultiTools.Core.Net;
using PSMultiTools.Core.Packages;

namespace PSMultiTools.Features.Ps5Library;

/// <summary>Where a JSON file of the editors comes from and where it is saved.</summary>
/// <param name="Name">File name.</param>
/// <param name="Place">Full path as shown on the page.</param>
public abstract record JsonSource(string Name, string Place)
{
    /// <summary>True for files inside of packages, which can only be saved somewhere else.</summary>
    public virtual bool IsReadOnly => false;

    public abstract Task<byte[]> ReadAsync(Operation operation);

    public abstract Task SaveAsync(byte[] data, Operation operation);

    /// <summary>True when this is the param.json of a backup.</summary>
    public abstract bool IsParamOf(string backup);
}

/// <summary>A file on the computer.</summary>
public sealed record JsonFileSource(string Path) : JsonSource(System.IO.Path.GetFileName(Path), Path)
{
    public override async Task<byte[]> ReadAsync(Operation operation) => await File.ReadAllBytesAsync(Path, operation.Token);

    public override Task SaveAsync(byte[] data, Operation operation)
    {
        OutputFile.WriteAllBytes(Path, data);
        return Task.CompletedTask;
    }

    public override bool IsParamOf(string backup)
        => System.IO.Path.GetFullPath(Path).Equals(System.IO.Path.GetFullPath(System.IO.Path.Combine(backup, "sce_sys", "param.json")),
            OperatingSystem.IsWindows() ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal);
}

/// <summary>A file on the console.</summary>
public sealed record JsonConsoleSource : JsonSource
{
    private readonly ConsoleAddress address;

    public JsonConsoleSource(ConsoleAddress address, string path) : base(RemotePath.NameOf(path), $"{address.Host}: {RemotePath.Clean(path)}")
    {
        // A copy: when the settings change while the file is open it still belongs to the same console.
        this.address = new ConsoleAddress { Host = address.Host, FtpPort = address.FtpPort, FtpUser = address.FtpUser, FtpPassword = address.FtpPassword };
        Path = RemotePath.Clean(path);
    }

    public string Path { get; }

    public override async Task<byte[]> ReadAsync(Operation operation)
    {
        await using var ftp = await Ps5Console.ConnectAsync(address, operation.Token);
        return await ftp.ReadAsync(Path, operation.Token) ?? throw new UserException(T($"{Path} does not exist on the console."));
    }

    public override async Task SaveAsync(byte[] data, Operation operation)
    {
        await using var ftp = await Ps5Console.ConnectAsync(address, operation.Token);
        await ftp.WriteAsync(Path, data, operation.Token);
    }

    public override bool IsParamOf(string backup) => Path == RemotePath.Combine(backup, "sce_sys/param.json");
}

/// <summary>The param.json of a package.</summary>
public sealed record JsonPackageSource(string Path) : JsonSource("param.json", Path)
{
    public override bool IsReadOnly => true;

    public override Task<byte[]> ReadAsync(Operation operation)
    {
        using var package = Ps5Package.Open(Path);
        return Task.FromResult(Encoding.UTF8.GetBytes(package.ParamJson ?? throw new UserException(T($"{System.IO.Path.GetFileName(Path)} contains no readable param.json."))));
    }

    public override Task SaveAsync(byte[] data, Operation operation) => throw new UserException(T("Files inside of a package cannot be changed."));

    public override bool IsParamOf(string backup) => false;
}
