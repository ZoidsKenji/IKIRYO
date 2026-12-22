# Plays one animation fullscreen in Edge, then closes it for certain.
# window.close() does not work in a kiosk window Edge opened itself,
# so this launcher owns the process and closes it after the sequence.
param([ValidateSet('startup','unlock')][string]$Mode = 'startup')
$dir = $PSScriptRoot; if ($dir[2] -eq '?') { $dir = $dir.Substring(4) }
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
if (-not (Test-Path $edge)) { $edge = "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe" }

function Stop-AnimationEdge($proc) {
  # Close the main process plus any child still holding our profile.
  Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -like "*$dir\.edge-profile*" } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
  if ($proc -and -not $proc.HasExited) {
    Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
  }
}

# Auto-detect the current Windows wallpaper; nothing to pick by hand.
# Registry path first, then the transcoded copy Windows actually renders
# (covers slideshow / solid-colour setups where the registry is empty).
try {
  $wp = (Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper
  if (-not $wp -or -not (Test-Path $wp)) {
    $wp = Join-Path $env:APPDATA 'Microsoft\Windows\Themes\TranscodedWallpaper'
  }
  if ($wp -and (Test-Path $wp)) {
    Copy-Item $wp (Join-Path $dir 'wallpaper.jpg') -Force
  } elseif (Test-Path (Join-Path $dir 'custom-wallpaper.jpg')) {
    # Fetch failed: user custom home-screen image.
    Copy-Item (Join-Path $dir 'custom-wallpaper.jpg') (Join-Path $dir 'wallpaper.jpg') -Force
  } elseif (Test-Path "$env:WINDIR\Web\Wallpaper\Windows\img0.jpg") {
    # Last fallback: the real Windows default home-screen wallpaper.
    Copy-Item "$env:WINDIR\Web\Wallpaper\Windows\img0.jpg" (Join-Path $dir 'wallpaper.jpg') -Force
  }
} catch {}

# Detect brand from the system (manufacturer + model, so gaming lines
# like ROG / Predator / Alienware are caught too).
$cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
$brand = "$($cs.Manufacturer) $($cs.Model)".Trim()
Set-Content (Join-Path $dir 'brand.js') ("window.BRAND=" + ($brand | ConvertTo-Json -Compress) + ";")

# Reset progress BEFORE Edge opens, so a stale BOOT_READY from the last
# run can never make this run skip straight to the end.
if ($Mode -eq 'startup') {
  Set-Content (Join-Path $dir 'progress.js') 'window.BOOT_READY=false;window.BOOT_LINES=["[    0.000000] Booting system ...","[    0.012483] ACPI: firmware tables loaded","[ .... ] Starting kernel ...","[ .... ] Starting display driver ...","[ .... ] Starting audio ...","[ .... ] Starting network ...","[ .... ] Starting user profile ...","[ .... ] Starting desktop shell ...","[ .... ] Starting startup apps ..."];'
}

$url = ([Uri](Join-Path $dir 'index.html')).AbsoluteUri + "?mode=$Mode"
$edgeArgs = @('--kiosk', $url, '--edge-kiosk-type=fullscreen', '--no-first-run',
          '--disable-extensions',
          '--allow-file-access-from-files',
          '--disable-session-crashed-bubble', '--hide-crash-restore-bubble',
          "--user-data-dir=$(Join-Path $dir '.edge-profile')")
$started = Get-Date
$p = Start-Process $edge -ArgumentList $edgeArgs -PassThru

$ikiryo = $false
try { $ikiryo = (Get-Content (Join-Path $dir 'config.js') -Raw) -match '"ikiryoBoot"\s*:\s*true' } catch {}
if ($Mode -eq 'unlock') {
  # Logo -> [ikiryo] -> rain drain -> blank -> wallpaper -> image.
  # Full image ~19.4s, or ~25.6s with ikiryo boot; hold briefly.
  if (-not $p.WaitForExit($(if ($ikiryo) { 27400 } else { 21200 }))) { Stop-AnimationEdge $p }
  exit
}

# Startup: terminal lines are real checks. The animation always plays
# its full sequence; the wallpaper build only finishes once the shell
# is up and startup CPU load has settled. Audio/network are shown for
# real but never block (a PC booting offline must not hang here).
$cpuSettled = 0
$readyAt = $null
$deadline = $started.AddSeconds(35)
while ((Get-Date) -lt $deadline -and -not $p.HasExited) {
  $checks = [ordered]@{}
  $checks['kernel']         = $true
  $checks['display driver'] = [bool](Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)
  $checks['audio']          = (Get-Service Audiosrv -ErrorAction SilentlyContinue).Status -eq 'Running'
  $checks['network']        = [bool](Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object Status -eq 'Up')
  $checks['user profile']   = Test-Path $env:USERPROFILE
  $checks['desktop shell']  = [bool](Get-Process explorer -ErrorAction SilentlyContinue)
  $cpu = (Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue |
          Measure-Object -Property LoadPercentage -Average).Average
  if ($null -ne $cpu -and $cpu -lt 40) { $cpuSettled++ } else { $cpuSettled = 0 }
  $checks['startup apps']   = ($cpuSettled -ge 3)
  $ready = $checks['display driver'] -and $checks['user profile'] -and
           $checks['desktop shell'] -and $checks['startup apps']
  $title = '[    0.000000] Booting system ...'
  $lines = @($title) + ($checks.GetEnumerator() | ForEach-Object {
    if ($_.Value) { '[  OK  ] Started {0}.' -f $_.Key }
    else { '[ .... ] Starting {0} ...' -f $_.Key } })
  $readyJs = if ($ready) { 'true' } else { 'false' }
  $js = "window.BOOT_READY=$readyJs;window.BOOT_LINES=" + ($lines | ConvertTo-Json -Compress) + ";"
  Set-Content (Join-Path $dir 'progress.js') $js
  if ($ready) { $readyAt = Get-Date; break }
  Start-Sleep -Milliseconds 500
}
if (-not $readyAt) {
  # Timed out: release the animation so it finishes and closes.
  Set-Content (Join-Path $dir 'progress.js') 'window.BOOT_READY=true;'
  $readyAt = Get-Date
}
# Keep the window up until the sequence has had time to finish.
# Full image lands at 21.4s on the animation timeline; if boot held
# the second terminal, ~9.7s of sequence remains after ready.
$closeAt = $started.AddSeconds($(if ($ikiryo) { 29.5 } else { 23 }))
if ($readyAt.AddSeconds(11) -gt $closeAt) { $closeAt = $readyAt.AddSeconds(11) }
while ((Get-Date) -lt $closeAt -and -not $p.HasExited) { Start-Sleep -Milliseconds 250 }
if (-not $p.HasExited) { Stop-AnimationEdge $p }
