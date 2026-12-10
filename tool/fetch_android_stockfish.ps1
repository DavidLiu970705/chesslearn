# Downloads the official Stockfish Android (arm64) build and places it where
# the APK build bundles it as an executable (android/app/src/main/jniLibs).
param([string]$Tag = 'sf_19')
$ErrorActionPreference = 'Stop'
$tmp = Join-Path ([IO.Path]::GetTempPath()) "sf-android-$Tag"
New-Item -ItemType Directory -Force $tmp | Out-Null
$url = "https://github.com/official-stockfish/Stockfish/releases/download/$Tag/stockfish-android-arm64-universal.tar.gz"
Invoke-WebRequest $url -OutFile "$tmp\sf.tar.gz"
tar -xzf "$tmp\sf.tar.gz" -C $tmp
$dest = Join-Path $PSScriptRoot '..\android\app\src\main\jniLibs\arm64-v8a'
New-Item -ItemType Directory -Force $dest | Out-Null
Copy-Item "$tmp\stockfish\stockfish-android-arm64-universal" "$dest\libstockfish.so" -Force
Write-Host "Stockfish ($Tag) placed in $dest"
