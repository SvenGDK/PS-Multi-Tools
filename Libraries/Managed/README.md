# Libraries for packages

Both files are built from public source code, without changes:

| File | Source | License |
| --- | --- | --- |
| LibOrbisPkg.Core.dll | https://github.com/OpenOrbis/LibOrbisPkg (project LibOrbisPkg.Core) | LGPL-3.0 |
| LibProsperoPkg.dll | https://github.com/SvenGDK/LibProsperoPKG (project LibProsperoPkg 3.0.0) | GPL-3.0 |

Build them again with the .NET 10 SDK:

```
dotnet build LibOrbisPkg.Core -c Release -p:DebugType=none
dotnet build src/LibProsperoPkg -c Release -p:DebugType=none
```

LibOrbisPkg sets net8.0 in `Directory.Build.props`. Change it to net10.0 first.
