<#
.SYNOPSIS
    Resumable Lyria neural music generator for Lunar Lieutenant's 45-track Moonbase Commander-inspired OST.
.DESCRIPTION
    Reads data/music_manifest.json and generates high-craft instrumental MP3 tracks into assets/audio/music/
    using the authenticated gemini-api CLI (lyria-4, lyria-3.5, or lyria-3-clip-preview).
    Already-generated tracks are automatically skipped so interrupted batches resume cleanly at zero extra cost.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File tools/generate_soundtrack_45.ps1
    powershell -ExecutionPolicy Bypass -File tools/generate_soundtrack_45.ps1 -Compact
    powershell -ExecutionPolicy Bypass -File tools/generate_soundtrack_45.ps1 -Context menu -Limit 3
#>
param(
    [ValidateSet("lyria-4", "lyria-3.5", "lyria-3-clip-preview")]
    [string]$Model = "lyria-4",
    [switch]$Compact,
    [ValidateSet("all", "menu", "map")]
    [string]$Context = "all",
    [int]$StartIndex = 1,
    [int]$Limit = 45,
    [switch]$Force,
    [switch]$SkipImport
)

$ErrorActionPreference = "Continue"

if ($Compact) {
    $Model = "lyria-3-clip-preview"
}

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$ManifestPath = Join-Path $RepoRoot "data\music_manifest.json"
$OutDir = Join-Path $RepoRoot "assets\audio\music"
$GeminiCli = "C:\Users\owenw\AppData\Local\Programs\gemini-api\gemini-api.exe"
$GodotConsole = "C:\Users\owenw\Downloads\Godot_v4.5.1-stable_win64.exe\Godot_v4.5.1-stable_win64_console.exe"

if (-not (Test-Path $GeminiCli)) {
    $cmd = Get-Command gemini-api -ErrorAction SilentlyContinue
    if ($cmd) { $GeminiCli = $cmd.Source }
    else {
        Write-Error "gemini-api CLI not found. Install or verify C:\Users\owenw\AppData\Local\Programs\gemini-api\gemini-api.exe."
        exit 1
    }
}

if (-not (Test-Path $ManifestPath)) {
    Write-Error "Music manifest missing: $ManifestPath"
    exit 1
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$Manifest = Get-Content -Raw -Path $ManifestPath | ConvertFrom-Json
$Tracks = $Manifest.tracks | Where-Object {
    ($Context -eq "all" -or $_.context -eq $Context) -and ($_.index -ge $StartIndex)
} | Select-Object -First $Limit

Write-Host "=== Lunar Lieutenant 45-Track OST Generator ===" -ForegroundColor Cyan
Write-Host ("Model: {0} | Selected tracks: {1} | Output: {2}" -f $Model, $Tracks.Count, $OutDir) -ForegroundColor Gray

$Generated = 0
$Skipped = 0
$Failed = 0

foreach ($t in $Tracks) {
    $outFile = Join-Path $OutDir ($t.id + ".mp3")
    if ((Test-Path $outFile) -and (-not $Force) -and ((Get-Item $outFile).Length -gt 8192)) {
        Write-Host ("[{0:D2}/45] SKIP (exists): {1}" -f $t.index, $t.id) -ForegroundColor DarkGray
        $Skipped++
        continue
    }

    Write-Host ("[{0:D2}/45] GENERATING ({1}): {2} — {3}..." -f $t.index, $Model, $t.id, $t.title) -ForegroundColor Yellow
    $rawOut = & $GeminiCli music $t.prompt -m $Model --out $outFile 2>&1 | Out-String
    $code = $LASTEXITCODE

    if ($code -eq 0 -and (Test-Path $outFile) -and ((Get-Item $outFile).Length -gt 8192)) {
        $kb = [Math]::Round((Get-Item $outFile).Length / 1024.0, 1)
        Write-Host ("  -> OK ({0} KB): {1}" -f $kb, $outFile) -ForegroundColor Green
        $Generated++
    } else {
        $Failed++
        Write-Warning ("  -> FAILED (exit {0}) on {1}" -f $code, $t.id)
        if ($rawOut -match "429|RESOURCE_EXHAUSTED|free_tier|limit:\s*0|quota") {
            Write-Host ""
            Write-Host "STOPPED: Google Gemini API returned HTTP 429 / Free-Tier Quota limit: 0 for Lyria music models." -ForegroundColor Red
            Write-Host "Enable Paid API billing at https://aistudio.google.com/spend, then re-run this script — it will resume cleanly from track #$($t.index)." -ForegroundColor Yellow
            Write-Host "Tip: pass -Compact (lyria-3-clip-preview) for fast 30s loops (~`$0.04/track) or default -Model lyria-4 for full 2-3m tracks." -ForegroundColor Cyan
            exit 2
        } else {
            Write-Host $rawOut -ForegroundColor DarkRed
        }
    }
}

Write-Host ""
Write-Host ("=== Done | Generated: {0} | Skipped: {1} | Failed: {2} ===" -f $Generated, $Skipped, $Failed) -ForegroundColor Cyan

if ($Generated -gt 0 -and (-not $SkipImport) -and (Test-Path $GodotConsole)) {
    Write-Host "Running Godot 4.5.1 headless resource import..." -ForegroundColor Cyan
    & $GodotConsole --headless --path $RepoRoot --import
}
