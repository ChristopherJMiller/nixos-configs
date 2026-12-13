#Requires -RunAsAdministrator
<#
  Installs what Windows Update has waiting, drivers included, from an SSH
  session. Windows Update won't install for a remote logon, so this runs
  itself as SYSTEM through a task and shows that run's log until it ends.

    windows-update            everything waiting (drivers, Defender, .NET,
                              cumulative updates)
    windows-update -Drivers   drivers only
    windows-update -List      what's waiting (-List -Drivers: drivers), and
                              whether a restart is

  It doesn't restart. If the updates need a restart, restarts stay in
  Windows until they've finished (boot-switch.ps1).

  ASCII only (Windows PowerShell 5.1 reads a script without a BOM in the ANSI
  code page).
#>
param([switch]$List, [switch]$Drivers, [switch]$AsSystem)
$ErrorActionPreference = 'Stop'
$dir = Join-Path $env:ProgramData 'meloetta'
$log = Join-Path $dir 'windows-update.log'

function Write-Log([string]$message) {
  Add-Content -Path $log -Value ('{0:HH:mm:ss} {1}' -f (Get-Date), $message) -Encoding ASCII
}

if ($List) {
  # Searching works from SSH; only installing needs SYSTEM.
  $criteria = 'IsInstalled=0 and IsHidden=0'
  if ($Drivers) { $criteria += " and Type='Driver'" }
  $found = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher().Search($criteria).Updates
  if ($found.Count -eq 0) { 'Nothing waiting.' }
  foreach ($u in $found) {
    $kind = if ($u.Type -eq 2) { 'driver' } else { 'update' }
    $size = if ($u.MaxDownloadSize -gt 0) { '{0:N0} MB' -f ($u.MaxDownloadSize / 1MB) } else { '' }
    '{0,-7} {1,9}  {2}' -f $kind, $size, $u.Title
  }
  $pending = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
    (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
  if ($pending) { 'A restart is waiting to finish installed updates.' } else { 'No restart waiting.' }
  exit 0
}

if ($AsSystem) {
  try {
    $criteria = 'IsInstalled=0 and IsHidden=0'
    if ($Drivers) { $criteria += " and Type='Driver'" }
    $session = New-Object -ComObject Microsoft.Update.Session
    $session.ClientApplicationID = 'meloetta windows-update.ps1'
    Write-Log "searching ($criteria)"
    $found = $session.CreateUpdateSearcher().Search($criteria).Updates
    $updates = New-Object -ComObject Microsoft.Update.UpdateColl
    foreach ($u in $found) {
      if (-not $u.EulaAccepted) { $u.AcceptEula() }
      $updates.Add($u) | Out-Null
      Write-Log "  $($u.Title)"
    }
    if ($updates.Count -eq 0) { Write-Log 'nothing waiting'; Write-Log 'DONE'; exit 0 }
    Write-Log "downloading $($updates.Count)"
    $downloader = $session.CreateUpdateDownloader()
    $downloader.Updates = $updates
    $downloader.Download() | Out-Null
    Write-Log 'installing'
    $installer = $session.CreateUpdateInstaller()
    $installer.Updates = $updates
    $result = $installer.Install()
    $codes = @{ 2 = 'ok'; 3 = 'ok, with errors'; 4 = 'FAILED'; 5 = 'aborted' }
    for ($i = 0; $i -lt $updates.Count; $i++) {
      $code = $result.GetUpdateResult($i).ResultCode
      Write-Log ('  {0}: {1}' -f $codes[[int]$code], $updates.Item($i).Title)
    }
    if ($result.RebootRequired) { Write-Log 'a restart is needed to finish (restarts stay in Windows until then)' }
    # Set the boot order for that now (this runs as SYSTEM, which may).
    & (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -NoProfile -ExecutionPolicy Bypass `
      -File (Join-Path $dir 'boot-switch.ps1') sync
    Write-Log 'DONE'
  } catch {
    Write-Log "FAILED: $($_.Exception.Message)"
    exit 1
  }
  exit 0
}

$taskName = 'Windows Update'
$taskPath = '\meloetta\'
$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$arguments = "-NoProfile -ExecutionPolicy Bypass -File $(Join-Path $dir 'windows-update.ps1') -AsSystem"
if ($Drivers) { $arguments += ' -Drivers' }
$task = @{
  TaskName    = $taskName
  TaskPath    = $taskPath
  Action      = New-ScheduledTaskAction -Execute $powershell -Argument $arguments
  Principal   = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
  Settings    = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 2)
  Description = 'Installs waiting Windows updates as SYSTEM (windows-update.ps1), started from SSH.'
}
if ((Get-ScheduledTask -TaskName $taskName -TaskPath $taskPath -ErrorAction SilentlyContinue).State -eq 'Running') {
  throw 'windows-update is already running'
}
Register-ScheduledTask @task -Force | Out-Null
Remove-Item -Path $log -ErrorAction SilentlyContinue
Start-ScheduledTask -TaskName $taskName -TaskPath $taskPath

$shown = 0
$deadline = (Get-Date).AddHours(2)
while ($true) {
  Start-Sleep -Seconds 3
  $lines = @(if (Test-Path $log) { Get-Content -Path $log })
  for (; $shown -lt $lines.Count; $shown++) { $lines[$shown] }
  $state = (Get-ScheduledTask -TaskName $taskName -TaskPath $taskPath).State
  if ($state -ne 'Running' -and $state -ne 'Queued') { break }
  if ((Get-Date) -gt $deadline) { throw 'gave up waiting after 2 hours' }
}
if (-not ($lines -match '^\S+ DONE$')) { exit 1 }
