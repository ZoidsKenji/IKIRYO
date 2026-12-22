# Build IKIRYO-ASCII-STARTUP.exe (Tauri) on Windows.
# First run installs Rust + Tauri CLI automatically if they are missing.
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
$env:Path = "$env:USERPROFILE\.cargo\bin;$env:Path"
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
  Write-Host 'Rust not found - installing via winget...'
  winget install --id Rustlang.Rustup -e --accept-source-agreements --accept-package-agreements
  $env:Path = "$env:USERPROFILE\.cargo\bin;$env:Path"
}
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
  throw 'Rust still not found. Close PowerShell, reopen it, and run this file again.'
}
rustup default stable | Out-Null
cargo tauri --version | Out-Null
if ($LASTEXITCODE -ne 0) {
  Write-Host 'Tauri CLI not found - installing (one time, takes a while)...'
  cargo install tauri-cli --version "^2" --locked
  if ($LASTEXITCODE -ne 0) { throw 'Tauri CLI install failed (see output above).' }
}
cargo tauri build --no-bundle
if ($LASTEXITCODE -ne 0) { throw 'Tauri build failed (see output above).' }
Copy-Item 'src-tauri\target\release\ascii-boot.exe' '..\IKIRYO-ASCII-STARTUP.exe' -Force
Write-Host 'Done: ..\IKIRYO-ASCII-STARTUP.exe - double-click it. Keep the core folder next to it.'
