using System.Text.Json;
using System.Text.Json.Serialization;
using PSMultiTools.Core.External;

namespace PSMultiTools.Core.Psx.Drives;

internal enum HelperMethod
{
    FindDrives,
    CheckDrive,
    ReadTable,
    ReadHeader,
    HdlDump,
    PfsShell,
    Rename,
    SetGameTitle,
    ReadNetwork,
    ConnectNetwork,
    DisconnectNetwork,
    InstallNetworkDriver,
    Mount,
    Unmount,
}

/// <summary>A call from the program to its helper. Each method uses only some of the values.</summary>
internal sealed record HelperRequest
{
    public required int Id { get; init; }

    /// <summary>Stops the call with this id instead of starting one.</summary>
    public bool Cancel { get; init; }
    public HelperMethod Method { get; init; }
    public Ps2Drive? Drive { get; init; }
    public string Name { get; init; } = "";
    public string Value { get; init; } = "";
    public string Folder { get; init; } = "";
    public long Start { get; init; }
    public HdlCommand Command { get; init; }
    public IReadOnlyList<string> Arguments { get; init; } = [];
    public IReadOnlyList<ShellStep> Steps { get; init; } = [];
    public NetworkMapping? Mapping { get; init; }
}

internal enum HelperReplyKind
{
    Log,
    Progress,
    Result,

    /// <summary>The text is written for the user.</summary>
    Error,
    Cancelled,
}

internal sealed record HelperReply
{
    public required int Id { get; init; }
    public required HelperReplyKind Kind { get; init; }
    public string? Text { get; init; }

    /// <summary>0 to 1, null for a step without known length.</summary>
    public double? Fraction { get; init; }
    public JsonElement? Result { get; init; }
}

[JsonSourceGenerationOptions(IgnoreReadOnlyProperties = true, DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull, UseStringEnumConverter = true)]
[JsonSerializable(typeof(HelperRequest))]
[JsonSerializable(typeof(HelperReply))]
[JsonSerializable(typeof(IReadOnlyList<DriveCheck>))]
[JsonSerializable(typeof(ApaTable))]
[JsonSerializable(typeof(IReadOnlyList<HeaderFile>))]
[JsonSerializable(typeof(ToolRun))]
[JsonSerializable(typeof(NetworkState))]
[JsonSerializable(typeof(string))]
[JsonSerializable(typeof(bool))]
internal sealed partial class HelperJson : JsonSerializerContext;
