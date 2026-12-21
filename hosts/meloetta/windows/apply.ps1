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
      task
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
# Keeps the boot order right ahead of any restart: once one has begun,
# Windows starts no task that could still change it. So it runs at startup,
# whenever an update has been installed (Windows Update's event 19) or a
# package waits for a restart (servicing's event 4), and every 5 minutes for
# whatever those miss (a quick check that does nothing if nothing waits).
$events = New-CimInstance -ClientOnly -CimClass (Get-CimClass -Namespace Root/Microsoft/Windows/TaskScheduler -ClassName MSFT_TaskEventTrigger)
$events.Enabled = $true
$events.Subscription = '<QueryList><Query Id="0" Path="System">' +
  "<Select Path=`"System`">*[System[Provider[@Name='Microsoft-Windows-WindowsUpdateClient'] and EventID=19]]</Select>" +
  "<Select Path=`"Setup`">*[System[Provider[@Name='Microsoft-Windows-Servicing'] and EventID=4]]</Select>" +
  '</Query></QueryList>'
$every = New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Minutes 5)
$sync = @{
  TaskName  = 'Boot switch sync'
  TaskPath  = $taskPath
  Action    = New-ScheduledTaskAction -Execute $powershell -Argument "-NoProfile -ExecutionPolicy Bypass -File $switch sync"
  Trigger   = @((New-ScheduledTaskTrigger -AtStartup), $events, $every)
  Principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
  Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -MultipleInstances Queue -Priority 7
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

Write-Host '== Boot switch: no shutdown script'
# Earlier versions ran boot-switch from a local Group Policy shutdown script.
# That can't work: once a restart has begun, Windows refuses to start the
# task that may change the boot order (ERROR_SHUTDOWN_IN_PROGRESS), so the
# sync task above keeps it right ahead of time instead. Remove the script.
$gp = Join-Path $env:SystemRoot 'System32\GroupPolicy'
$ini = Join-Path $gp 'Machine\Scripts\scripts.ini'
if ((Test-Path $ini) -and ([IO.File]::ReadAllText($ini) -match 'boot-switch')) {
  Remove-Item $ini
  # Bump gpt.ini's Version so gpupdate reads the scripts again.
  $gpt = Join-Path $gp 'gpt.ini'
  $text = [regex]::Replace([IO.File]::ReadAllText($gpt), '(?m)^Version=(\d+)', { param($m) 'Version=' + ([int64]$m.Groups[1].Value + 1) })
  [IO.File]::WriteAllText($gpt, $text, [Text.Encoding]::ASCII)
  Invoke-Native gpupdate.exe /target:computer /force
}
$left = Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Group Policy\Scripts\Shutdown' -Recurse -ErrorAction SilentlyContinue |
  Where-Object { $_.GetValue('Parameters') -like '*boot-switch*' }
if ($left) { Write-Warning 'Windows still lists the old boot-switch shutdown script' }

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
