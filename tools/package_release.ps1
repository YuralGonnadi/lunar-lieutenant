param(
    [string]$Version = "v0.2.1",
    [string]$GodotExe = "C:\Users\owenw\Downloads\Godot_v4.5.1-stable_win64.exe\Godot_v4.5.1-stable_win64_console.exe",
    [switch]$SkipExport
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$DistDir = Join-Path $RepoRoot "dist"
$StageDir = Join-Path $DistDir "_stage_win64"
$ZipPath = Join-Path $DistDir "LunarLieutenant-win64.zip"

New-Item -ItemType Directory -Force -Path $DistDir | Out-Null

if (-not $SkipExport) {
    if (-not (Test-Path $GodotExe)) {
        throw "Godot console executable not found at: $GodotExe"
    }
    Write-Host "[1/4] Exporting Windows Desktop release via Godot 4.5.1..." -ForegroundColor Cyan
    $outExe = Join-Path $DistDir "LunarLieutenant.exe"
    & $GodotExe --headless --path $RepoRoot --export-release "Windows Desktop" $outExe
    if ($LASTEXITCODE -ne 0) {
        throw "Godot export failed with exit code $LASTEXITCODE"
    }
}

Write-Host "[2/4] Syncing native GDExtension + Steam runtime DLLs into dist/..." -ForegroundColor Cyan
$simDllSrc = Join-Path $RepoRoot "bin\libll_sim.windows.release.x86_64.dll"
if (-not (Test-Path $simDllSrc)) {
    throw "Missing built GDExtension DLL: $simDllSrc (run gdext/build.ps1 first)"
}
Copy-Item $simDllSrc (Join-Path $DistDir "libll_sim.windows.release.x86_64.dll") -Force

$steamDllCandidates = @(
    (Join-Path $RepoRoot "addons\godotsteam\win64\libgodotsteam.windows.template_release.x86_64.dll"),
    (Join-Path $RepoRoot "addons\godotsteam\libgodotsteam.windows.template_release.x86_64.dll"),
    (Join-Path $DistDir "libgodotsteam.windows.template_release.x86_64.dll")
)
foreach ($c in $steamDllCandidates) {
    if (Test-Path $c) {
        if ($c -ne (Join-Path $DistDir "libgodotsteam.windows.template_release.x86_64.dll")) {
            Copy-Item $c (Join-Path $DistDir "libgodotsteam.windows.template_release.x86_64.dll") -Force
        }
        break
    }
}

$steamApiCandidates = @(
    (Join-Path $RepoRoot "addons\godotsteam\win64\steam_api64.dll"),
    (Join-Path $RepoRoot "addons\godotsteam\steam_api64.dll"),
    (Join-Path $DistDir "steam_api64.dll")
)
foreach ($c in $steamApiCandidates) {
    if (Test-Path $c) {
        if ($c -ne (Join-Path $DistDir "steam_api64.dll")) {
            Copy-Item $c (Join-Path $DistDir "steam_api64.dll") -Force
        }
        break
    }
}

Set-Content -Path (Join-Path $DistDir "steam_appid.txt") -Value "480" -NoNewline -Encoding ASCII
Set-Content -Path (Join-Path $DistDir "version.txt") -Value $Version -NoNewline -Encoding ASCII

$requiredFiles = @(
    "LunarLieutenant.exe",
    "LunarLieutenant.pck",
    "libll_sim.windows.release.x86_64.dll",
    "libgodotsteam.windows.template_release.x86_64.dll",
    "steam_api64.dll",
    "steam_appid.txt",
    "version.txt"
)
foreach ($rf in $requiredFiles) {
    $fp = Join-Path $DistDir $rf
    if (-not (Test-Path $fp)) {
        throw "Missing required release file in dist/: $rf"
    }
}

Write-Host "[3/4] Packaging clean dist/LunarLieutenant-win64.zip..." -ForegroundColor Cyan
if (Test-Path $StageDir) { Remove-Item $StageDir -Recurse -Force }
if (Test-Path $ZipPath) { Remove-Item $ZipPath -Force }
New-Item -ItemType Directory -Force -Path $StageDir | Out-Null
foreach ($rf in $requiredFiles) {
    Copy-Item (Join-Path $DistDir $rf) (Join-Path $StageDir $rf) -Force
}
Compress-Archive -Path (Join-Path $StageDir "*") -DestinationPath $ZipPath -CompressionLevel Optimal
Remove-Item $StageDir -Recurse -Force

Write-Host "[4/4] Writing SHA256SUMS.txt..." -ForegroundColor Cyan
$hashTargets = @($ZipPath)
$launcherExe = Join-Path $DistDir "LunarLieutenantLauncher.exe"
if (Test-Path $launcherExe) { $hashTargets += $launcherExe }
$sumLines = @()
foreach ($ht in $hashTargets) {
    $h = (Get-FileHash -Path $ht -Algorithm SHA256).Hash.ToLowerInvariant()
    $sumLines += ("{0}  {1}" -f $h, (Split-Path -Leaf $ht))
}
Set-Content -Path (Join-Path $DistDir "SHA256SUMS.txt") -Value $sumLines -Encoding ASCII

$pckSize = (Get-Item (Join-Path $DistDir "LunarLieutenant.pck")).Length
$zipSize = (Get-Item $ZipPath).Length
Write-Host ""
Write-Host ("PACKAGE READY ({0})" -f $Version) -ForegroundColor Green
Write-Host ("  LunarLieutenant.pck       : {0:N2} MB" -f ($pckSize / 1MB))
Write-Host ("  LunarLieutenant-win64.zip : {0:N2} MB" -f ($zipSize / 1MB))
Write-Host ("  SHA256SUMS.txt            : {0}" -f (Join-Path $DistDir "SHA256SUMS.txt"))
