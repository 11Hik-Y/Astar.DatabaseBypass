[CmdletBinding(DefaultParameterSetName = "Archive")]
param(
    [Parameter(Mandatory, ParameterSetName = "Archive")][string]$SptArchiveRoot,
    [Parameter(Mandatory, ParameterSetName = "Installations")][string]$SptInstallationsRoot,
    [string[]]$SptVersions = @(),
    [ValidateSet("Debug", "Release")]
    [string]$Configuration = "Release",
    [string]$DotnetCommand = "dotnet"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$PSNativeCommandUseErrorActionPreference = $true

$RepoRoot = Split-Path $PSScriptRoot -Parent
$Project = Join-Path $RepoRoot "src\Astar.DatabaseBypass\Astar.DatabaseBypass.csproj"
$BuildScript = Join-Path $PSScriptRoot "Build.ps1"
$UninstallScriptSource = Join-Path $PSScriptRoot "Uninstall-Astar.DatabaseBypass.cmd"
$DisclaimerSource = Join-Path $RepoRoot "DISCLAIMER.md"
$ReferenceCacheRoot = Join-Path $RepoRoot "artifacts\spt-refs"
$PackageStage = Join-Path $RepoRoot "artifacts\package"
$PackageRoot = Join-Path $RepoRoot "artifacts\packages"

if (-not (Test-Path -LiteralPath $BuildScript -PathType Leaf)) { throw "未找到构建脚本：$BuildScript" }
if (-not (Test-Path -LiteralPath $UninstallScriptSource -PathType Leaf)) { throw "未找到卸载脚本：$UninstallScriptSource" }
if (-not (Test-Path -LiteralPath $DisclaimerSource -PathType Leaf)) { throw "未找到免责声明：$DisclaimerSource" }

if ($PSCmdlet.ParameterSetName -eq "Archive") {
    $SptArchiveRoot = [System.IO.Path]::GetFullPath($SptArchiveRoot)
    if (-not (Test-Path -LiteralPath $SptArchiveRoot -PathType Container)) { throw "SPT 版本包目录不存在：$SptArchiveRoot" }
}
else {
    $SptInstallationsRoot = [System.IO.Path]::GetFullPath($SptInstallationsRoot)
    if (-not (Test-Path -LiteralPath $SptInstallationsRoot -PathType Container)) { throw "SPT 多版本安装目录不存在：$SptInstallationsRoot" }
}

$ProjectText = Get-Content -LiteralPath $Project -Raw
$VersionMatch = [regex]::Match($ProjectText, '<Version>(?<version>[^<]+)</Version>')
if (-not $VersionMatch.Success) { throw "无法从项目文件读取 Mod 版本号。" }
$ModVersion = $VersionMatch.Groups['version'].Value

Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
$Utf8NoBom = [System.Text.UTF8Encoding]::new($false)

$SourceCandidates = @(
    if ($PSCmdlet.ParameterSetName -eq "Archive") {
        Get-ChildItem -LiteralPath $SptArchiveRoot -File -Filter "SPT-*.zip" |
            ForEach-Object {
                $match = [regex]::Match($_.Name, '^SPT-(?<version>(?:4\.1|5\.0)\.\d+)-.+\.zip$')
                if ($match.Success) {
                    [pscustomobject]@{
                        VersionText = $match.Groups['version'].Value
                        Version = [version]$match.Groups['version'].Value
                        SourceKind = "Archive"
                        Source = $_
                    }
                }
            }
    }
    else {
        Get-ChildItem -LiteralPath $SptInstallationsRoot -Directory -Filter "SPT-*" |
            ForEach-Object {
                $match = [regex]::Match($_.Name, '^SPT-(?<version>(?:4\.1|5\.0)\.\d+)(?:-.+)?$')
                if ($match.Success) {
                    [pscustomobject]@{
                        VersionText = $match.Groups['version'].Value
                        Version = [version]$match.Groups['version'].Value
                        SourceKind = "Installation"
                        Source = $_
                    }
                }
            }
    }
)

if ($SourceCandidates.Count -eq 0) {
    $sourceDescription = if ($PSCmdlet.ParameterSetName -eq "Archive") { "SPT 4.1.x / 5.0.x ZIP" } else { "SPT 4.1.x / 5.0.x 安装目录" }
    throw "没有找到 $sourceDescription。"
}

$SelectedTargets = @(
    $SourceCandidates |
        Group-Object VersionText |
        ForEach-Object {
            $selected = $_.Group |
                Sort-Object @{ Expression = { $_.Source.LastWriteTimeUtc }; Descending = $true }, @{ Expression = { $_.Source.Name }; Descending = $true } |
                Select-Object -First 1

            if ($_.Count -gt 1) {
                $skipped = @($_.Group | Where-Object { $_.Source.FullName -ne $selected.Source.FullName } | ForEach-Object { $_.Source.Name }) -join ', '
                Write-Host "SPT $($_.Name) 存在多个候选源；使用 $($selected.Source.Name)，其余不重复产包：$skipped" -ForegroundColor Yellow
            }

            $selected
        } |
        Sort-Object Version
)

if ($SptVersions.Count -gt 0) {
    $wanted = [System.Collections.Generic.HashSet[string]]::new([string[]]$SptVersions, [System.StringComparer]::OrdinalIgnoreCase)
    $SelectedTargets = @($SelectedTargets | Where-Object { $wanted.Contains($_.VersionText) })
    $found = @($SelectedTargets.VersionText)
    $missing = @($SptVersions | Where-Object { $_ -notin $found })
    if ($missing.Count -gt 0) { throw "未找到请求的 SPT 版本：$($missing -join ', ')" }
}

if ($SelectedTargets.Count -eq 0) { throw "没有可构建的 SPT 4.1.x 目标版本。" }

$RequiredAssemblies = @(
    "SPT.Server.dll",
    "SPTarkov.Server.Core.dll",
    "SPTarkov.Reflection.dll",
    "SPTarkov.Common.dll",
    "SPTarkov.DI.dll",
    "SemanticVersioning.dll",
    "0Harmony.dll"
)

$StartupHookConfigFiles = @(
    "SPT.Server.runtimeconfig.json",
    "SPT.Server.deps.json"
)

if (Test-Path -LiteralPath $PackageRoot -PathType Container) { Remove-Item -LiteralPath $PackageRoot -Recurse -Force }
if (Test-Path -LiteralPath $ReferenceCacheRoot -PathType Container) { Remove-Item -LiteralPath $ReferenceCacheRoot -Recurse -Force }
New-Item -ItemType Directory -Path $PackageRoot -Force | Out-Null
New-Item -ItemType Directory -Path $ReferenceCacheRoot -Force | Out-Null

$Results = [System.Collections.Generic.List[object]]::new()

foreach ($target in $SelectedTargets) {
    $SptVersion = $target.VersionText
    $ServerDirectoryName = "SPT_Runtime"
    $Framework = "net10.0"
    $UsesStartupHook = $target.Version -ge [version]"4.1.7"
    $FilesToExtract = if ($UsesStartupHook) { $RequiredAssemblies + $StartupHookConfigFiles } else { $RequiredAssemblies }

    Write-Host "`n=== SPT $SptVersion / $Framework ===" -ForegroundColor Cyan
    Write-Host "$($target.SourceKind): $($target.Source.Name)"
    Write-Host "dotnet: $DotnetCommand"
    Write-Host "Mode: $(if ($UsesStartupHook) { 'StartupHook (4.1.7+)' } else { 'ModuleInitializer (4.1.0-4.1.6)' })"

    $ReferenceInstallRoot = Join-Path $ReferenceCacheRoot "SPT-$SptVersion"
    $ReferenceServerRoot = Join-Path $ReferenceInstallRoot $ServerDirectoryName
    New-Item -ItemType Directory -Path $ReferenceServerRoot -Force | Out-Null

    if ($target.SourceKind -eq "Archive") {
        $zip = [System.IO.Compression.ZipFile]::OpenRead($target.Source.FullName)
        try {
            foreach ($fileName in $FilesToExtract) {
                $entryName = "$ServerDirectoryName/$fileName"
                $entry = $zip.Entries |
                    Where-Object { $_.FullName.Replace('\', '/') -eq $entryName } |
                    Select-Object -First 1
                if ($null -eq $entry) { throw "$($target.Source.Name) 缺少 $entryName" }
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $ReferenceServerRoot $fileName), $true)
            }
        }
        finally { $zip.Dispose() }
    }
    else {
        $InstalledServerRoot = Join-Path $target.Source.FullName $ServerDirectoryName
        foreach ($fileName in $FilesToExtract) {
            $sourceFile = Join-Path $InstalledServerRoot $fileName
            if (-not (Test-Path -LiteralPath $sourceFile -PathType Leaf)) { throw "$($target.Source.Name) 缺少 $ServerDirectoryName/$fileName" }
            Copy-Item -LiteralPath $sourceFile -Destination (Join-Path $ReferenceServerRoot $fileName) -Force
        }
    }

    $ServerDll = Join-Path $ReferenceServerRoot "SPT.Server.dll"
    $ServerAssemblyVersion = [Reflection.AssemblyName]::GetAssemblyName($ServerDll).Version
    $AssemblySemVer = "$($ServerAssemblyVersion.Major).$($ServerAssemblyVersion.Minor).$($ServerAssemblyVersion.Build)"
    if ($AssemblySemVer -ne $SptVersion) {
        throw "归档名版本 $SptVersion 与 SPT.Server.dll AssemblyVersion $AssemblySemVer 不一致。"
    }

    & $BuildScript -SptInstallRoot $ReferenceInstallRoot -Configuration $Configuration -DotnetCommand $DotnetCommand

    $RuntimeStage = Join-Path $PackageStage $ServerDirectoryName
    $ModStage = Join-Path $RuntimeStage "user\mods\Astar.DatabaseBypass"
    $DllPath = Join-Path $ModStage "Astar.DatabaseBypass.dll"
    $DisclaimerPath = Join-Path $ModStage "DISCLAIMER.txt"
    Copy-Item -LiteralPath $DisclaimerSource -Destination $DisclaimerPath -Force

    if ($UsesStartupHook) {
        Copy-Item -LiteralPath $DllPath -Destination (Join-Path $RuntimeStage "Astar.DatabaseBypass.dll") -Force
        Copy-Item -LiteralPath $UninstallScriptSource -Destination (Join-Path $RuntimeStage "Uninstall-Astar.DatabaseBypass.cmd") -Force

        $RcSource = Join-Path $ReferenceServerRoot "SPT.Server.runtimeconfig.json"
        $RcTarget = Join-Path $RuntimeStage "SPT.Server.runtimeconfig.json"
        $rcObj = Get-Content -LiteralPath $RcSource -Raw -Encoding UTF8 | ConvertFrom-Json
        $rcObj.runtimeOptions.configProperties | Add-Member -NotePropertyName "STARTUP_HOOKS" -NotePropertyValue "Astar.DatabaseBypass" -Force
        [System.IO.File]::WriteAllText($RcTarget, ($rcObj | ConvertTo-Json -Depth 10) + [Environment]::NewLine, $Utf8NoBom)

        $DepsSource = Join-Path $ReferenceServerRoot "SPT.Server.deps.json"
        $DepsTarget = Join-Path $RuntimeStage "SPT.Server.deps.json"
        $depsText = [System.IO.File]::ReadAllText($DepsSource, [System.Text.Encoding]::UTF8)
        $marker = '"SPT.Server.dll": {}'
        if (-not $depsText.Contains($marker)) {
            throw "SPT $SptVersion 的 SPT.Server.deps.json 中未找到 $marker。"
        }
        $depsPatched = $depsText.Replace($marker, '"SPT.Server.dll": {}, "Astar.DatabaseBypass.dll": {}')
        [System.IO.File]::WriteAllText($DepsTarget, $depsPatched, $Utf8NoBom)
    }

    $ExpectedStageNames = @("Astar.DatabaseBypass.dll", "DISCLAIMER.txt") | Sort-Object
    $ActualStageNames = @(Get-ChildItem -LiteralPath $ModStage -File -Recurse | Select-Object -ExpandProperty Name) | Sort-Object
    if (@(Compare-Object -ReferenceObject $ExpectedStageNames -DifferenceObject $ActualStageNames).Count -gt 0) {
        throw "SPT $SptVersion 的打包暂存目录白名单验证失败。"
    }

    $PackageName = "Astar.DatabaseBypass_v${ModVersion}_SPT-${SptVersion}.zip"
    $ZipPath = Join-Path $PackageRoot $PackageName
    [System.IO.Compression.ZipFile]::CreateFromDirectory($PackageStage, $ZipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)

    $ExpectedZipEntries = if ($UsesStartupHook) {
        @(
            "SPT_Runtime/Astar.DatabaseBypass.dll",
            "SPT_Runtime/SPT.Server.deps.json",
            "SPT_Runtime/SPT.Server.runtimeconfig.json",
            "SPT_Runtime/Uninstall-Astar.DatabaseBypass.cmd",
            "SPT_Runtime/user/mods/Astar.DatabaseBypass/Astar.DatabaseBypass.dll",
            "SPT_Runtime/user/mods/Astar.DatabaseBypass/DISCLAIMER.txt"
        ) | Sort-Object
    }
    else {
        @(
            "SPT_Runtime/user/mods/Astar.DatabaseBypass/Astar.DatabaseBypass.dll",
            "SPT_Runtime/user/mods/Astar.DatabaseBypass/DISCLAIMER.txt"
        ) | Sort-Object
    }

    $roundTrip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        $ActualZipEntries = @($roundTrip.Entries | Where-Object { -not [string]::IsNullOrEmpty($_.Name) } | ForEach-Object { $_.FullName.Replace('\', '/') }) | Sort-Object
        if (@(Compare-Object -ReferenceObject $ExpectedZipEntries -DifferenceObject $ActualZipEntries).Count -gt 0) {
            throw "SPT $SptVersion 的 ZIP 内容白名单验证失败。实际：$($ActualZipEntries -join ', ')"
        }
    }
    finally { $roundTrip.Dispose() }

    $DllHash = (Get-FileHash -LiteralPath $DllPath -Algorithm SHA256).Hash
    $ZipHash = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash

    $Results.Add([pscustomobject]@{
        SptVersion = $SptVersion
        Framework = $Framework
        Dotnet = $DotnetCommand
        SourceKind = $target.SourceKind
        Source = $target.Source.Name
        AssemblyVersion = $ServerAssemblyVersion.ToString()
        DllSha256 = $DllHash
        Package = $PackageName
        ZipSha256 = $ZipHash
    })

    Write-Host "Package: $ZipPath" -ForegroundColor Green
    Write-Host "DLL SHA-256: $DllHash"
    Write-Host "ZIP SHA-256: $ZipHash"
}

$ShaPath = Join-Path $PackageRoot "SHA256.txt"
[System.IO.File]::WriteAllLines($ShaPath, @($Results | ForEach-Object { "$($_.ZipSha256)  $($_.Package)" }), $Utf8NoBom)

$MatrixPath = Join-Path $PackageRoot "BUILD-MATRIX.txt"
$MatrixLines = [System.Collections.Generic.List[string]]::new()
$MatrixLines.Add("Astar.DatabaseBypass SPT 4.1.x / 5.0.x package matrix")
$MatrixLines.Add("Mod version: $ModVersion")
$MatrixLines.Add("")
foreach ($result in $Results) {
    $MatrixLines.Add("SPT $($result.SptVersion)")
    $MatrixLines.Add("  Framework: $($result.Framework)")
    $MatrixLines.Add("  Source: [$($result.SourceKind)] $($result.Source)")
    $MatrixLines.Add("  SPT.Server AssemblyVersion: $($result.AssemblyVersion)")
    $MatrixLines.Add("  DLL SHA-256: $($result.DllSha256)")
    $MatrixLines.Add("  Package: $($result.Package)")
    $MatrixLines.Add("  ZIP SHA-256: $($result.ZipSha256)")
    $MatrixLines.Add("")
}
[System.IO.File]::WriteAllLines($MatrixPath, $MatrixLines, $Utf8NoBom)

Write-Host "`nSPT 4.1.x 精确版本包全部构建完成。" -ForegroundColor Green
Write-Host "Packages: $PackageRoot"
Write-Host "SHA-256: $ShaPath"
Write-Host "Matrix: $MatrixPath"
