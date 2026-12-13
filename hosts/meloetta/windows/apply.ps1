#Requires -RunAsAdministrator
<#
  Sets up meloetta's Windows from this folder; safe to run again. Run over
  SSH from NixOS (README.md), from a copy of this folder.

  So far:
    - dual-boot fixes: hardware clock in UTC, as NixOS keeps it; Fast Startup
      off (it half-hibernates Windows instead of shutting it down)
    - the boot switch (boot-switch.ps1): installed in C:\ProgramData\meloetta,
      writable by administrators only, since SYSTEM runs it; `boot-switch` and
      `restart-to-nixos` on PATH; the Start menu's "Boot switch"; its sync
      task and Group Policy shutdown script
    - lean.ps1: unwanted preinstalled apps, ads and suggestions, apps
      starting at login
    - apps.ps1: the few apps installed on top, Claude Code among them, and
      CLAUDE.md as ~\.claude\CLAUDE.md for agents working on Windows
    - windows-update.ps1: `windows-update`, installs waiting updates from SSH

  ASCII only (Windows PowerShell 5.1 reads a script without a BOM in the ANSI
  code page).
#>
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$dir = Join-Path $env:ProgramData 'meloetta'
$bin = Join-Path $dir 'bin'
$powershell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'
$switch = Join-Path $dir 'boot-switch.ps1'
$taskPath = '\meloetta\'

function Invoke-Native {
  $exe, $rest = $args
  $out = & $exe @rest 2>&1
  if ($LASTEXITCODE -ne 0) { throw "$exe $($rest -join ' ') failed ($LASTEXITCODE): $($out -join ' ')" }
}

Write-Host '== Dual boot: clock in UTC, no Fast Startup'
# Windows otherwise keeps the hardware clock in local time and NixOS in UTC,
# so each is off by the time zone after the other ran. From the next boot.
Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\TimeZoneInformation' -Name RealTimeIsUniversal -Type DWord -Value 1
Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name HiberbootEnabled -Type DWord -Value 0

Write-Host "== Boot switch: $dir"
New-Item -ItemType Directory -Force -Path $dir, $bin | Out-Null
# SYSTEM runs boot-switch.ps1 (startup task, shutdown script): writable by
# SYSTEM and Administrators only, readable by everyone. Children inherit.
Invoke-Native icacls.exe $dir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX'
Copy-Item -Path (Join-Path $src 'boot-switch.ps1') -Destination $switch -Force
$run = "@`"$powershell`" -NoProfile -ExecutionPolicy Bypass -File `"$switch`""
[IO.File]::WriteAllText((Join-Path $bin 'boot-switch.cmd'), "$run %*`r`n", [Text.Encoding]::ASCII)
[IO.File]::WriteAllText((Join-Path $bin 'restart-to-nixos.cmd'), "$run nixos`r`n", [Text.Encoding]::ASCII)
# windows-update.ps1 runs as SYSTEM too.
$update = Join-Path $dir 'windows-update.ps1'
Copy-Item -Path (Join-Path $src 'windows-update.ps1') -Destination $update -Force
[IO.File]::WriteAllText((Join-Path $bin 'windows-update.cmd'),
  "@`"$powershell`" -NoProfile -ExecutionPolicy Bypass -File `"$update`" %*`r`n", [Text.Encoding]::ASCII)
Invoke-Native icacls.exe "$dir\*" /reset /t /q

# On the machine PATH, keeping its %SystemRoot%-style entries unexpanded.
$envKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
$path = (Get-Item $envKey).GetValue('Path', '', 'DoNotExpandEnvironmentNames')
if (($path -split ';') -notcontains $bin) {
  Set-ItemProperty -Path $envKey -Name Path -Type ExpandString -Value (($path.TrimEnd(';'), $bin) -join ';')
}

Write-Host '== Boot switch: sync task'
# At startup, and whenever Windows Update has installed something (its event
# 19), so the boot order is right before any restart. The shutdown script
# runs it too: only a task as SYSTEM may change the firmware's variables.
$events = New-CimInstance -ClientOnly -CimClass (Get-CimClass -Namespace Root/Microsoft/Windows/TaskScheduler -ClassName MSFT_TaskEventTrigger)
$events.Enabled = $true
$events.Subscription = '<QueryList><Query Id="0" Path="System"><Select Path="System">' +
  "*[System[Provider[@Name='Microsoft-Windows-WindowsUpdateClient'] and EventID=19]]</Select></Query></QueryList>"
$sync = @{
  TaskName  = 'Boot switch sync'
  TaskPath  = $taskPath
  Action    = New-ScheduledTaskAction -Execute $powershell -Argument "-NoProfile -ExecutionPolicy Bypass -File $switch sync"
  Trigger   = @((New-ScheduledTaskTrigger -AtStartup), $events)
  Principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
  Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5) -MultipleInstances Queue
  Description = 'While updates wait for a restart, restarts stay in Windows; once they have finished, they go to NixOS again (boot-switch.ps1).'
}
Register-ScheduledTask @sync -Force | Out-Null
# Its predecessor (startup only).
Unregister-ScheduledTask -TaskName 'Boot switch at startup' -TaskPath $taskPath -Confirm:$false -ErrorAction SilentlyContinue

Write-Host '== Boot switch: Start menu entry'
# Its window changes firmware variables, so it runs as an administrator: via
# a task of this user's set to run elevated, which the user starts without a
# UAC prompt. conhost --headless: no console window flashing up.
$me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$gui = @{
  TaskName  = 'Boot switch'
  TaskPath  = $taskPath
  Action    = New-ScheduledTaskAction -Execute $conhost -Argument "--headless `"$powershell`" -NoProfile -ExecutionPolicy Bypass -File $switch gui"
  Principal = New-ScheduledTaskPrincipal -UserId $me -LogonType Interactive -RunLevel Highest
  Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit 0 -MultipleInstances IgnoreNew -Priority 5
  Description = 'The Boot switch window (boot-switch.ps1), started from the Start menu.'
}
Register-ScheduledTask @gui -Force | Out-Null
$lnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Boot switch.lnk'
$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
$shortcut.TargetPath = $conhost
$shortcut.Arguments = "--headless `"$(Join-Path $env:SystemRoot 'System32\schtasks.exe')`" /run /tn `"$($taskPath)Boot switch`""
$shortcut.IconLocation = "$(Join-Path $env:SystemRoot 'System32\shell32.dll'),27"
$shortcut.Description = 'Where meloetta restarts to: NixOS or Windows'
$shortcut.Save()

Write-Host '== Boot switch: shutdown script (local Group Policy)'
# Runs as SYSTEM before every restart, Windows Update's included, while
# Windows can still change the boot order. This file is apply.ps1's alone.
$gp = Join-Path $env:SystemRoot 'System32\GroupPolicy'
$scripts = Join-Path $gp 'Machine\Scripts'
New-Item -ItemType Directory -Force -Path (Join-Path $scripts 'Shutdown'), (Join-Path $scripts 'Startup') | Out-Null
$ini = "`r`n[Shutdown]`r`n0CmdLine=$powershell`r`n0Parameters=-NoProfile -ExecutionPolicy Bypass -File $switch shutdown`r`n"
[IO.File]::WriteAllText((Join-Path $scripts 'scripts.ini'), $ini, [Text.Encoding]::Unicode)

# gpt.ini: name the Scripts extension (kept with any others, sorted) and bump
# the computer half (low 16 bits) of Version so gpupdate reads it again.
$gpt = Join-Path $gp 'gpt.ini'
$cse = '[{42B5FAAE-6536-11D2-AE5A-0000F87571E3}{40B6664F-4972-11D1-A7CA-0000F87571E3}]'
$lines = if (Test-Path $gpt) { @(Get-Content $gpt) } else { @('[General]') }
$names = @()
$version = 0
foreach ($line in $lines) {
  if ($line -match '^gPCMachineExtensionNames=(.*)$') { $names = @([regex]::Matches($matches[1], '\[[^\]]*\]') | ForEach-Object { $_.Value }) }
  elseif ($line -match '^Version=(\d+)') { $version = [int64]$matches[1] }
}
if ($names -notcontains $cse) { $names = @(@($names) + $cse | Sort-Object) }
$out = @()
$seen = @{}
foreach ($line in $lines) {
  if ($line -match '^gPCMachineExtensionNames=') { $out += "gPCMachineExtensionNames=$($names -join '')"; $seen.names = $true }
  elseif ($line -match '^Version=') { $out += "Version=$($version + 1)"; $seen.version = $true }
  else { $out += $line }
}
if (-not $seen.names) { $out += "gPCMachineExtensionNames=$($names -join '')" }
if (-not $seen.version) { $out += "Version=$($version + 1)" }
[IO.File]::WriteAllText($gpt, (($out -join "`r`n") + "`r`n"), [Text.Encoding]::ASCII)
Invoke-Native gpupdate.exe /target:computer /force
$registered = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Group Policy\Scripts\Shutdown' -Recurse -ErrorAction SilentlyContinue |
  Where-Object { $_.GetValue('Parameters') -like "*$switch shutdown*" }
if (-not $registered) { throw 'gpupdate ran, but Windows has not registered the shutdown script' }

& (Join-Path $src 'lean.ps1')
Write-Host '== Apps'
& (Join-Path $src 'apps.ps1')

Write-Host '== Claude Code: instructions for agents on this machine'
$claude = Join-Path $HOME '.claude'
New-Item -ItemType Directory -Force -Path $claude | Out-Null
Copy-Item -Path (Join-Path $src 'CLAUDE.md') -Destination (Join-Path $claude 'CLAUDE.md') -Force

Write-Host ''
& $powershell -NoProfile -ExecutionPolicy Bypass -File $switch sync
& $powershell -NoProfile -ExecutionPolicy Bypass -File $switch status
