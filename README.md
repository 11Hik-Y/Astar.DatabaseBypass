# Astar.DatabaseBypass

[English](README.md) | [简体中文](README.zh-CN.md)

A minimal **SPT 4.1.x / 5.0.x** server mod that bypasses the official database hash verification before import.

- Only disables in-memory hash verification for the current server process.
- Does **not** modify or delete database or player profile files.
- Normal JSON parsing, deserialization, and server error handling remain intact.

## Compatibility

Supported versions: **SPT 4.1.0 – 4.1.7, 5.0.0 – 5.0.1**

Each release ZIP is compiled against an exact SPT patch version. Download the ZIP whose `SPT-x.y.z` suffix matches your installed SPT version.

## Installation

1. Stop the SPT server.
2. Extract `SPT_Runtime` from the matching ZIP into your SPT root directory (overwrite when prompted on SPT 4.1.7+).
3. Start the SPT server as usual (`SPT.Server.exe`).

**Uninstall:**
- **SPT 4.1.0 – 4.1.6:** Stop the server and delete `SPT_Runtime\user\mods\Astar.DatabaseBypass`.
- **SPT 4.1.7+:** Stop the server and run `SPT_Runtime\Uninstall-Astar.DatabaseBypass.cmd` to remove the mod and restore `SPT.Server.runtimeconfig.json` and `SPT.Server.deps.json` to their original state.

## Building

Requires **.NET 10 SDK** and a local SPT 4.1.x installation.

```powershell
dotnet build src/Astar.DatabaseBypass/Astar.DatabaseBypass.csproj -c Release -p:SptInstallRoot="D:\path\to\SPT"
```

Helper scripts in `scripts/` (`Build.ps1` and `Package-VersionMatrix.ps1`) are available for staging and multi-version release packaging.

## Disclaimer & License

- Use custom or third-party database edits at your own risk. See [DISCLAIMER.md](DISCLAIMER.md).
- Licensed under [CC-BY-NC-SA-4.0](LICENSE.md). Copyright © 2026 Astar.
- Independent community project; not affiliated with Battlestate Games or SPT.
