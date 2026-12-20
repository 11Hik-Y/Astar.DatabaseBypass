@echo off
setlocal
chcp 65001 >nul
set "RUNTIME_DIR=%~dp0"
set "NO_PAUSE=0"
if /I "%~1"=="--no-pause" set "NO_PAUSE=1"

echo [Astar.DatabaseBypass] Uninstalling and restoring SPT runtime configuration...

powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ErrorActionPreference = 'Stop';" ^
  "$runtimeDir = $env:RUNTIME_DIR.TrimEnd('\');" ^
  "$running = Get-Process -Name 'SPT.Server' -ErrorAction SilentlyContinue;" ^
  "if ($running) { throw 'SPT.Server.exe is currently running. Please stop the SPT server first, then run this uninstaller again.' };" ^
  "$utf8NoBom = [System.Text.UTF8Encoding]::new($false);" ^
  "$rcPath = Join-Path $runtimeDir 'SPT.Server.runtimeconfig.json';" ^
  "if (Test-Path -LiteralPath $rcPath -PathType Leaf) {" ^
  "  $rc = Get-Content -LiteralPath $rcPath -Raw -Encoding UTF8 | ConvertFrom-Json;" ^
  "  if ($rc.runtimeOptions -and $rc.runtimeOptions.configProperties -and $rc.runtimeOptions.configProperties.PSObject.Properties['STARTUP_HOOKS']) {" ^
  "    $parts = @($rc.runtimeOptions.configProperties.STARTUP_HOOKS -split ';' | Where-Object { $_ -and $_ -ne 'Astar.DatabaseBypass' });" ^
  "    if ($parts.Count -eq 0) { $rc.runtimeOptions.configProperties.PSObject.Properties.Remove('STARTUP_HOOKS') }" ^
  "    else { $rc.runtimeOptions.configProperties.STARTUP_HOOKS = ($parts -join ';') };" ^
  "    [System.IO.File]::WriteAllText($rcPath, ($rc | ConvertTo-Json -Depth 10) + [Environment]::NewLine, $utf8NoBom);" ^
  "    Write-Host '  Restored SPT.Server.runtimeconfig.json';" ^
  "  }" ^
  "};" ^
  "$depsPath = Join-Path $runtimeDir 'SPT.Server.deps.json';" ^
  "if (Test-Path -LiteralPath $depsPath -PathType Leaf) {" ^
  "  $depsText = [System.IO.File]::ReadAllText($depsPath, [System.Text.Encoding]::UTF8);" ^
  "  $updatedDeps = [regex]::Replace($depsText, ',\s*\"Astar\.DatabaseBypass\.dll\"\s*:\s*\{\s*\}', '');" ^
  "  $updatedDeps = [regex]::Replace($updatedDeps, '\"Astar\.DatabaseBypass\.dll\"\s*:\s*\{\s*\}\s*,\s*', '');" ^
  "  if ($updatedDeps -ne $depsText) {" ^
  "    [System.IO.File]::WriteAllText($depsPath, $updatedDeps, $utf8NoBom);" ^
  "    Write-Host '  Restored SPT.Server.deps.json';" ^
  "  }" ^
  "};" ^
  "$rootDll = Join-Path $runtimeDir 'Astar.DatabaseBypass.dll';" ^
  "if (Test-Path -LiteralPath $rootDll -PathType Leaf) { Remove-Item -LiteralPath $rootDll -Force; Write-Host '  Removed SPT_Runtime\Astar.DatabaseBypass.dll' };" ^
  "$modDir = Join-Path $runtimeDir 'user\mods\Astar.DatabaseBypass';" ^
  "if (Test-Path -LiteralPath $modDir -PathType Container) { Remove-Item -LiteralPath $modDir -Recurse -Force; Write-Host '  Removed SPT_Runtime\user\mods\Astar.DatabaseBypass' };" ^
  "Write-Host '[Astar.DatabaseBypass] Uninstall complete. SPT runtime files have been restored.' -ForegroundColor Green;"

if errorlevel 1 (
    echo.
    echo [Astar.DatabaseBypass] Uninstall failed. Please check the message above.
    if "%NO_PAUSE%"=="0" pause
    exit /b 1
)

if "%NO_PAUSE%"=="0" pause
start "" /b cmd /c "ping 127.0.0.1 -n 2 >nul & del /f /q ""%~f0"""
exit /b 0
