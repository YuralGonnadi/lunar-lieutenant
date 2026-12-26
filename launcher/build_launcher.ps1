$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$SrcFile = Join-Path $PSScriptRoot "Launcher.cs"
$DistDir = Join-Path $RepoRoot "dist"
$OutExe = Join-Path $DistDir "LunarLieutenantLauncher.exe"
$Csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

if (-not (Test-Path $Csc)) {
    throw "Microsoft.NET 4.x C# compiler not found at: $Csc"
}

New-Item -ItemType Directory -Force -Path $DistDir | Out-Null

Write-Host "[Launcher] Compiling $SrcFile -> $OutExe..." -ForegroundColor Cyan
& $Csc `
    /nologo `
    /optimize+ `
    /target:winexe `
    /platform:x64 `
    /out:$OutExe `
    /r:System.dll `
    /r:System.Drawing.dll `
    /r:System.Windows.Forms.dll `
    /r:System.IO.Compression.dll `
    /r:System.IO.Compression.FileSystem.dll `
    /r:System.Web.Extensions.dll `
    $SrcFile

if ($LASTEXITCODE -ne 0) {
    throw "csc.exe failed with exit code $LASTEXITCODE"
}

$sz = (Get-Item $OutExe).Length
Write-Host ("[Launcher] Built cleanly: {0} ({1:N0} bytes)" -f $OutExe, $sz) -ForegroundColor Green
