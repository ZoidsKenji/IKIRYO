# Plays one animation fullscreen in the app itself, then closes it
# for certain. This launcher owns the process and closes it after
# the sequence.
param([ValidateSet('startup','unlock')][string]$Mode = 'startup', [switch]$Preview)
$dir = $PSScriptRoot; if ($dir[2] -eq '?') { $dir = $dir.Substring(4) }

# Timing log, so a slow start can be measured instead of guessed.
$cache = Join-Path $dir 'cache'
New-Item -ItemType Directory -Force $cache | Out-Null
$logFile = Join-Path $cache 'timing.log'
function Log-Time($what) {
  try { Add-Content $logFile ("{0:HH:mm:ss.fff} {1}" -f (Get-Date), $what) } catch {}
}
Log-Time "play.ps1 started ($Mode)"

# Toggle off means do not play, even if an old scheduled task fires.
# Preview always plays.
if (-not $Preview) {
  try {
    $cfg = Get-Content (Join-Path $cache 'config.js') -Raw
    # BOOTUP toggle = sign-in within 5 min of power-on. Later sign-in
    # counts as manual login and follows the LOGIN/UNLOCK toggle.
    $booted = [Environment]::TickCount64 -lt 300000
    $key = if ($Mode -eq 'startup' -and $booted) { 'startup' } else { 'home' }
    if ($cfg -match ('"' + $key + '"\s*:\s*false')) {
      Log-Time "$Mode toggle off ($key), exiting"
      exit 0
    }
  } catch {}
}

# No MinimizeAll: it also minimised the animation window itself,
# so the sequence ran hidden and only the wallpaper was seen.
# The fullscreen window is always on top and kept there instead.

# App window first, before any detection work: it opens black and
# fullscreen at once, so the desktop wallpaper is never seen after
# logon. The animation waits inside it for the visible signal,
# written below once prep is done.
$exe = @(
  (Join-Path $dir '..\..\IKIRYO-ASCII-STARTUP.exe'),
  (Join-Path $dir '..\IKIRYO-ASCII-STARTUP.exe')
) | Where-Object { Test-Path $_ } | Select-Object -First 1
Remove-Item (Join-Path $cache 'visible.js') -ErrorAction SilentlyContinue
$started = Get-Date
$playArgs = @('--play', $Mode)
if ($Preview) { $playArgs += '--preview' }
if (-not $exe) { Log-Time 'exe not found, exiting'; exit 1 }
$p = Start-Process $exe -ArgumentList $playArgs -PassThru
$script:animProc = $p
Log-Time 'app window launched'

# No toast notifications over the animation; restored at the end.
$toastKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\PushNotifications'
$toastOld = $null
try {
  $toastOld = (Get-ItemProperty $toastKey -Name ToastEnabled -ErrorAction SilentlyContinue).ToastEnabled
  Set-ItemProperty $toastKey -Name ToastEnabled -Value 0 -ErrorAction SilentlyContinue
} catch {}
function Restore-Toasts {
  try {
    if ($null -eq $toastOld) { Remove-ItemProperty $toastKey -Name ToastEnabled -ErrorAction SilentlyContinue }
    else { Set-ItemProperty $toastKey -Name ToastEnabled -Value $toastOld -ErrorAction SilentlyContinue }
  } catch {}
}

# Keep the animation on top: if a startup app pops a window or a
# permission dialog over it, push the animation back in front. The
# dialog is still there underneath, waiting, once the animation ends.
# (UAC prompts use the secure desktop and cannot be covered.)

function Keep-AnimationOnTop {
  try {
    if ($script:animProc -and -not $script:animProc.HasExited) {
      [IkiryoWin]::KeepOnTop(@([int]$script:animProc.Id))
    }
  } catch {}
}

function Stop-Animation($proc) {
  if ($proc -and -not $proc.HasExited) {
    Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
  }
}

# Auto-detect the current Windows wallpaper; nothing to pick by hand, seperate from the custom image.
# Registry path first, then the transcoded copy Windows actually renders
# (covers slideshow / solid-colour setups where the registry is empty).
try {
  $wp = (Get-ItemProperty 'HKCU:\Control Panel\Desktop' -Name Wallpaper -ErrorAction SilentlyContinue).Wallpaper
  if (-not $wp -or -not (Test-Path $wp)) {
    $wp = Join-Path $env:APPDATA 'Microsoft\Windows\Themes\TranscodedWallpaper'
  }
  if ($wp -and (Test-Path $wp)) {
    Copy-Item $wp (Join-Path $cache 'wallpaper.jpg') -Force
  } elseif (Test-Path (Join-Path $cache 'custom-wallpaper.jpg')) {
    # Fetch failed: user custom home-screen image.
    Copy-Item (Join-Path $cache 'custom-wallpaper.jpg') (Join-Path $cache 'wallpaper.jpg') -Force
  } elseif (Test-Path "$env:WINDIR\Web\Wallpaper\Windows\img0.jpg") {
    # Last fallback: the real Windows default home-screen wallpaper.
    Copy-Item "$env:WINDIR\Web\Wallpaper\Windows\img0.jpg" (Join-Path $cache 'wallpaper.jpg') -Force
  }
} catch {}

# A file:// page cannot read image pixels (canvas taint), so the ASCII
# builds were blank or dark. Data: URIs are readable, so write them out.
function Write-DataJs($file, $name, $outFile) {
  Add-Type -AssemblyName System.Drawing
  $img = [System.Drawing.Image]::FromFile($file)
  $scale = [Math]::Min(1.0, 1920.0 / $img.Width)
  $w = [int]($img.Width * $scale); $h = [int]($img.Height * $scale)
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.DrawImage($img, 0, 0, $w, $h)
  $ms = New-Object System.IO.MemoryStream
  $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Jpeg)
  $g.Dispose(); $bmp.Dispose(); $img.Dispose()
  $b64 = [Convert]::ToBase64String($ms.ToArray())
  Set-Content $outFile ("window.$name='data:image/jpeg;base64,$b64';") -Encoding ASCII
}
$wallJpg = Join-Path $cache 'wallpaper.jpg'
if (Test-Path $wallJpg) { try { Write-DataJs $wallJpg 'WALL_DATA' (Join-Path $cache 'wallpaper.js') } catch {} }

$logosJs = Join-Path $cache 'logos.js'
if (-not (Test-Path $logosJs)) {
  $parts = Get-ChildItem (Join-Path $dir 'logos') -File | ForEach-Object {
    $mime = if ($_.Extension -eq '.svg') { 'image/svg+xml' } else { 'image/png' }
    '"{0}":"data:{1};base64,{2}"' -f $_.BaseName, $mime, [Convert]::ToBase64String([IO.File]::ReadAllBytes($_.FullName))
  }
  Set-Content $logosJs ('window.LOGOS={' + ($parts -join ',') + '};') -Encoding ASCII
}

# Detect brand from the system (manufacturer + model, so gaming lines
# like ROG / Predator / Alienware are caught too).
# Cached after the first run: hardware does not change, and the CIM
# query is slow while Windows is still booting.
$brandCache = Join-Path $cache 'brand.js'
$brandOk = (Test-Path $brandCache) -and ((Get-Content $brandCache -Raw) -match 'acer|predator|asus|rog|alienware|dell|hp|lenovo|msi|razer|gigabyte|aorus|samsung|lg|microsoft|huawei|xiaomi|dynabook|toshiba|sony|medion|framework|hasee|mechrevo|thunderobot')
if (-not $brandOk) {
  $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
  $brand = "$($cs.Manufacturer) $($cs.Model)".Trim()
  Set-Content (Join-Path $cache 'brand.js') ("window.BRAND=" + ($brand | ConvertTo-Json -Compress) + ";")
}

# Reset progress before release, so a stale BOOT_READY from the last
# run can never make this run skip straight to the end.
if ($Mode -eq 'startup') {
  Set-Content (Join-Path $cache 'progress.js') 'window.BOOT_READY=false;window.BOOT_LINES=["[    0.000000] Booting system ...","[    0.012483] ACPI: firmware tables loaded","[ .... ] Starting kernel ...","[ .... ] Starting display driver ...","[ .... ] Starting audio ...","[ .... ] Starting network ...","[ .... ] Starting user profile ...","[ .... ] Starting desktop shell ...","[ .... ] Starting startup apps ..."];'
}

# Prep done: release the animation inside the black window.
$released = Get-Date
Set-Content (Join-Path $cache 'visible.js') 'window.__VISIBLE=true;'
Log-Time 'animation released'

# Compiled only now the animation is released: Add-Type takes
# seconds and must not delay the window appearing.
Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class IkiryoWin {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  public static void KeepOnTop(int[] pids) {
    var set = new HashSet<int>(pids);
    EnumWindows((h, l) => {
      uint pid; GetWindowThreadProcessId(h, out pid);
      var title = new System.Text.StringBuilder(64);
      GetWindowText(h, title, 64);
      if (set.Contains((int)pid) && title.ToString().Contains("IKIRYO-ANIMATION")) {
        ShowWindow(h, 9); // animation window only, never the config app
        SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0040);
        BringWindowToTop(h);
        SetForegroundWindow(h);
      }
      return true;
    }, IntPtr.Zero);
  }
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  public static void MinimizeOthers(int animPid) {
    EnumWindows((h, l) => {
      uint pid; GetWindowThreadProcessId(h, out pid);
      if ((int)pid == animPid || !IsWindowVisible(h)) return true;
      var c = new System.Text.StringBuilder(64); GetClassName(h, c, 64);
      var cls = c.ToString();
      if (cls == "Shell_TrayWnd" || cls == "Shell_SecondaryTrayWnd" || cls == "Progman" || cls == "WorkerW") return true;
      ShowWindow(h, 6); // SW_MINIMIZE
      return true;
    }, IntPtr.Zero);
  }
}
'@

# Watchdog: closes the animation app after a hard limit, even if
# this launcher dies first. Normal close happens well before this.
$watchdogSecs = if ($Mode -eq 'unlock') { 40 } else { 60 }
$watchdog = "Start-Sleep -Seconds $watchdogSecs; " +
  "Stop-Process -Id $($p.Id) -Force -ErrorAction SilentlyContinue"
Start-Process conhost.exe -WindowStyle Hidden -ArgumentList @(
  '--headless','powershell.exe','-NoProfile','-ExecutionPolicy','Bypass','-Command',$watchdog) -ErrorAction SilentlyContinue

$ikiryo = $false
$skip = $false
try {
  $cfgText = Get-Content (Join-Path $cache 'config.js') -Raw
  $ikiryo = $cfgText -match '"ikiryoBoot"\s*:\s*true'
  $skip = $cfgText -match '"skipBrand"\s*:\s*true'
} catch {}
$skipMs = if ($skip) { 6200 } else { 0 }
if ($Mode -eq 'unlock') {
  # Logo -> [ikiryo] -> rain drain -> blank -> wallpaper -> image.
  # Full image ~19.4s, or ~25.6s with ikiryo boot; hold briefly.
  $until = $released.AddMilliseconds($(if ($ikiryo) { 27400 } else { 21200 }) - $skipMs)
  while ((Get-Date) -lt $until -and -not $p.HasExited) {
    Keep-AnimationOnTop
    Start-Sleep -Milliseconds 500
  }
  # Minimise apps as the animation closes, so the wallpaper
  # reveal lands on a clean desktop instead of the tabs.
  try { [IkiryoWin]::MinimizeOthers([int]$p.Id) } catch {}
  if (-not $p.HasExited) { Stop-Animation $p }
  Restore-Toasts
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
  Set-Content (Join-Path $cache 'progress.js') $js
  if ($ready) { $readyAt = Get-Date; break }
  Keep-AnimationOnTop
  Start-Sleep -Milliseconds 500
}
if (-not $readyAt) {
  # Timed out: release the animation so it finishes and closes.
  Set-Content (Join-Path $cache 'progress.js') 'window.BOOT_READY=true;'
  $readyAt = Get-Date
}
# Keep the window up until the sequence has had time to finish.
# Full image lands at 27.6s of wall time with ikiryo (19.4 wallpaper
# + 8.2 build) after release;
# closing at the old 31.5s cut the wallpaper tail. If boot held the
# second terminal, ~9.7s of sequence remains after ready.
$closeAt = $released.AddSeconds($(if ($Preview) { 29.5 } elseif ($ikiryo) { 34 } else { 27.5 }) - ($skipMs / 1000))
if ($readyAt.AddSeconds(11) -gt $closeAt) { $closeAt = $readyAt.AddSeconds(11) }
while ((Get-Date) -lt $closeAt -and -not $p.HasExited) {
  Keep-AnimationOnTop
  Start-Sleep -Milliseconds 500
}
# Minimise apps as the animation closes, so the wallpaper
  # reveal lands on a clean desktop instead of the tabs.
  try { [IkiryoWin]::MinimizeOthers([int]$p.Id) } catch {}
  if (-not $p.HasExited) { Stop-Animation $p }
Restore-Toasts
