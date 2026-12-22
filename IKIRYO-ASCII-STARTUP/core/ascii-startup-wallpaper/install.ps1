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
  $enabled = if ($mode -eq 'startup') { $Startup } else { $Unlock }
  $taskName = if ($mode -eq 'startup') { 'AsciiStartup' } else { 'AsciiUnlock' }
  if (-not $enabled) { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue; continue }
  $name = if ($mode -eq 'startup') { 'AsciiStartup' } else { 'AsciiUnlock' }
  $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-WindowStyle Hidden -ExecutionPolicy Bypass -File `"$(Join-Path $dir 'play.ps1')`" -Mode $mode"
  if ($mode -eq 'startup') { $trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME }
  else {
    $class = Get-CimClass -ClassName MSFT_TaskSessionStateChangeTrigger -Namespace Root/Microsoft/Windows/TaskScheduler
    $trigger = New-CimInstance -CimClass $class -ClientOnly
    $trigger.StateChange = 8  # session unlock
    $trigger.UserId = "$env:USERDOMAIN\$env:USERNAME"
  }
  Register-ScheduledTask -TaskName $name -Action $action -Trigger $trigger -Force | Out-Null
}
Write-Host "Done. Wallpaper and brand are auto-detected on every run; nothing to pick."
Write-Host "Optional live drift underneath: in Lively Wallpaper add live.html from this folder."
Write-Host "Test now: powershell -ExecutionPolicy Bypass -File `"$dir\play.ps1`" -Mode startup"
