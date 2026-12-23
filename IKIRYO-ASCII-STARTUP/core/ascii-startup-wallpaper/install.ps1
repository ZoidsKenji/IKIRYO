# Run once in PowerShell (normal user). Creates two scheduled tasks:
#  AsciiStartup -> at logon (a no-password account auto-logs in and
#                  skips the lock screen, so this IS the startup one)
#  AsciiUnlock  -> on workstation unlock (lock -> home animation)
param([bool]$Startup = $true, [bool]$Unlock = $true)
$dir = $PSScriptRoot; if ($dir[2] -eq '?') { $dir = $dir.Substring(4) }

# Remove task names from older versions so nothing plays twice.
foreach ($old in @('Cyberpunk-startup','Cyberpunk-unlock')) {
  Unregister-ScheduledTask -TaskName $old -Confirm:$false -ErrorAction SilentlyContinue
}

foreach ($mode in @('startup','unlock')) {
  $enabled = if ($mode -eq 'startup') { $Startup -or $Unlock } else { $Unlock }
  $taskName = if ($mode -eq 'startup') { 'AsciiStartup' } else { 'AsciiUnlock' }
  if (-not $enabled) { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue; continue }
  $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$(Join-Path $dir 'Play.ps1')`" -Mode $mode"
  if ($mode -eq 'startup') { $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME }
  else {
    $class = Get-CimClass -ClassName MSFT_TaskSessionStateChangeTrigger -Namespace Root/Microsoft/Windows/TaskScheduler
    $trigger = New-CimInstance -CimClass $class -ClientOnly
    $trigger.StateChange = 8  # session unlock
    $trigger.UserId = "$env:USERDOMAIN\$env:USERNAME"
  }
  $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries -Priority 4 `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
  Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Force | Out-Null
}

# No blackout task: the app window itself opens black fullscreen
# and covers the desktop. Remove the old task from earlier versions.
Unregister-ScheduledTask -TaskName 'AsciiBlackout' -Confirm:$false -ErrorAction SilentlyContinue
# Hold other startup apps back until the animation has finished.
# Windows delays Run-key and Startup-folder apps by this many ms
# after logon; 45s covers the sequence plus a slow boot hold.
# Services and scheduled tasks are not delayed by this.
$serialize = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Serialize'
if ($Startup -or $Unlock) {
  if (-not (Test-Path $serialize)) { New-Item $serialize -Force | Out-Null }
  Set-ItemProperty $serialize -Name StartupDelayInMSec -Value 45000
} else {
  Remove-ItemProperty $serialize -Name StartupDelayInMSec -ErrorAction SilentlyContinue
}

Write-Host "Done. Wallpaper and brand are auto-detected on every run; nothing to pick."
Write-Host "Optional live drift underneath: in Lively Wallpaper add live.html from this folder."
Write-Host "Test now: powershell -ExecutionPolicy Bypass -File `"$dir\Play.ps1`" -Mode startup"
