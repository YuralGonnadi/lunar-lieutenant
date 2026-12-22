$ErrorActionPreference = "Stop"
if (-not (Get-Command g++ -ErrorAction SilentlyContinue)) {
    if (Test-Path "C:\msys64\ucrt64\bin\g++.exe") {
        $env:PATH = "C:\msys64\ucrt64\bin;C:\msys64\usr\bin;" + $env:PATH
    } elseif (Test-Path "C:\msys64\mingw64\bin\g++.exe") {
        $env:PATH = "C:\msys64\mingw64\bin;C:\msys64\usr\bin;" + $env:PATH
    }
}
if (-not (Get-Command g++ -ErrorAction SilentlyContinue)) {
    throw "g++ not found on PATH (nor in C:\msys64\ucrt64\bin or C:\msys64\mingw64\bin). Install MinGW/MSYS2 g++ or add it to PATH."
}

$root = Split-Path -Parent $PSScriptRoot
$outDll = Join-Path $root "bin\libll_sim.windows.release.x86_64.dll"
$tmpDll = Join-Path $root "bin\libll_sim.windows.release.x86_64.new.dll"
$oldDll = Join-Path $root "bin\libll_sim.windows.release.x86_64.old.dll"

$sources = @(
    (Join-Path $PSScriptRoot "sim\GameData.cpp"),
    (Join-Path $PSScriptRoot "sim\Terrain.cpp"),
    (Join-Path $PSScriptRoot "sim\GameState.cpp"),
    (Join-Path $PSScriptRoot "sim\BotAI.cpp"),
    (Join-Path $PSScriptRoot "src\ll_sim_bridge.cpp"),
    (Join-Path $PSScriptRoot "src\register_types.cpp")
)

$compileFlags = @(
    "-std=c++20",
    "-O3",
    "-flto=auto",
    "-ffp-contract=off",
    "-fno-math-errno",
    "-msse4.1",
    "-shared",
    "-Wall",
    "-Wno-unused-function",
    "-I", (Join-Path $PSScriptRoot "godot_headers"),
    "-I", $PSScriptRoot
)

$linkFlags = @(
    "-O3",
    "-flto=auto",
    "-static-libgcc",
    "-static-libstdc++",
    "-Wl,-Bstatic",
    "-lstdc++",
    "-lpthread",
    "-Wl,-Bdynamic",
    "-o", $tmpDll
)

Write-Host "Building $outDll ..."
& g++ @compileFlags @sources @linkFlags
if ($LASTEXITCODE -ne 0) {
    throw "g++ build failed with exit code $LASTEXITCODE"
}
if (Test-Path $oldDll) {
    try { Remove-Item $oldDll -Force -ErrorAction Stop } catch {}
}
if (Test-Path $outDll) {
    try {
        Remove-Item $outDll -Force -ErrorAction Stop
    } catch {
        $bak = Join-Path $root ("bin\libll_sim.windows.release.x86_64.old." + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + ".dll")
        Move-Item $outDll $bak -Force
        Write-Host "Moved locked DLL to $bak"
    }
}
Move-Item $tmpDll $outDll -Force
Write-Host "Built successfully:" (Get-Item $outDll).Length "bytes"
