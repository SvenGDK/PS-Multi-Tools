using System.Text.Json.Serialization;

namespace PSMultiTools.Core.Updates;

/// <summary>Package of one operating system in LatestBuild.json.</summary>
public sealed record UpdatePackage(string Url, string Sha256, long Size);

/// <summary>Content of LatestBuild.json. The keys of the packages are win-x64, linux-x64, osx-x64, osx-arm64, android and ios.</summary>
public sealed record UpdateManifest(string Version, string? Notes, Dictionary<string, UpdatePackage> Packages);

[JsonSourceGenerationOptions(PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase, WriteIndented = true)]
[JsonSerializable(typeof(UpdateManifest))]
public sealed partial class UpdateJson : JsonSerializerContext;
