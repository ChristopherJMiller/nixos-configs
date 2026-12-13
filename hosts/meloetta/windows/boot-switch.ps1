<#
  Where meloetta restarts to, set from Windows. Every NixOS boot puts NixOS's
  own entry ("Linux Boot Manager") first in the firmware's BootOrder
  (../windows-boot/default.nix), so by default a restart from Windows lands in
  NixOS. This is the Windows side of that:

    boot-switch [status]        where the next restart goes, and why
    boot-switch stay on|off     stay in Windows across restarts (Windows Boot
                                Manager first in BootOrder) until switched
                                off, or until NixOS boots
    boot-switch next nixos      the next restart, whenever it comes, goes to
                                NixOS (BootNext: this once; restarts nothing)
    boot-switch next windows    the next restart stays in Windows (once)
    boot-switch next clear      forget a "next"
    boot-switch nixos           restart into NixOS now (next nixos + restart)
    boot-switch windows         restart now, staying in Windows this once
    boot-switch help            this list
    boot-switch gui             the Start menu's "Boot switch" window

  Run by Windows itself (apply.ps1 sets them up):

    boot-switch sync            while updates wait for a restart, restarts
                                stay in Windows; once they've finished, they
                                go to NixOS again ("Boot switch sync" task, as
                                SYSTEM: at startup and after Windows Update
                                installs something)
    boot-switch shutdown        before every restart (local Group Policy
                                shutdown script): runs that task and waits

  Changing the firmware's boot variables needs an administrator: SSH sessions
  and the "Boot switch" task have one. ASCII only (Windows PowerShell 5.1
  reads a script without a BOM in the ANSI code page).
#>
param(
  [Parameter(Position = 0)]
  [ValidateSet('status', 'stay', 'next', 'nixos', 'windows', 'gui', 'help', 'sync', 'startup', 'shutdown')]
  [string]$Command = 'status',
  [Parameter(Position = 1)]
  [ValidateSet('on', 'off', 'nixos', 'windows', 'clear', '')]
  [string]$Value = ''
)
$ErrorActionPreference = 'Stop'

$linuxLabel = 'Linux Boot Manager'
# Why restarts stay in Windows: 'manual' (stay on) or 'updates' (shutdown).
$stateKey = 'HKLM:\SOFTWARE\meloetta\BootSwitch'
$logFile = Join-Path $env:ProgramData 'meloetta\boot-switch.log'

function Write-Log([string]$message) {
  $line = '{0:yyyy-MM-dd HH:mm:ss} {1,-8} {2}' -f (Get-Date), $Command, $message
  try {
    Add-Content -Path $logFile -Value $line -Encoding ASCII
    $all = @(Get-Content -Path $logFile)
    if ($all.Count -gt 500) { Set-Content -Path $logFile -Value $all[-300..-1] -Encoding ASCII }
  } catch { }
}

function Invoke-Bcdedit {
  $out = & bcdedit.exe @args 2>&1
  if ($LASTEXITCODE -ne 0) { throw "bcdedit $($args -join ' ') failed: $($out -join ' ')" }
  $out
}

# The firmware's boot entries, from `bcdedit /enum firmware`: blocks split by
# blank lines, "name   value" lines, list values continued on indented lines.
function Get-FirmwareEntries {
  $text = (Invoke-Bcdedit /enum firmware) -join "`n"
  foreach ($block in ($text -split "`n\s*`n")) {
    $props = @{}
    $last = $null
    foreach ($line in ($block -split "`n")) {
      if ($line -match '^(\S+)\s+(\S.*)$') {
        $last = $matches[1]
        $props[$last] = @($matches[2].Trim())
      } elseif ($last -and $line -match '^\s+(\S.*)$') {
        $props[$last] += $matches[1].Trim()
      }
    }
    if ($props.ContainsKey('identifier')) {
      [pscustomobject]@{
        Id           = $props['identifier'][0]
        Description  = if ($props.ContainsKey('description')) { $props['description'][0] } else { '' }
        DisplayOrder = if ($props.ContainsKey('displayorder')) { $props['displayorder'] } else { @() }
        BootSequence = if ($props.ContainsKey('bootsequence')) { $props['bootsequence'] } else { @() }
      }
    }
  }
}

# Windows Update or servicing has installed something that needs a restart.
# (Not PendingFileRenameOperations: plenty of ordinary installers set that.)
function Test-UpdatesPending {
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
}

function Get-Reason {
  $p = Get-ItemProperty -Path $stateKey -Name Stay -ErrorAction SilentlyContinue
  if ($p) { $p.Stay } else { '' }
}

function Set-Reason([string]$reason) {
  if ($reason) {
    if (-not (Test-Path $stateKey)) { New-Item -Path $stateKey -Force |bootsequence | Out-Null }
    Set-ItemProperty -Path $stateKey -Name Stay -Value $reason
  } else {
    Remove-ItemProperty -Path $stateKey -Name Stay -ErrorAction SilentlyContinue
  }
}

function Get-BootState {
  $entries = @(Get-FirmwareEntries)
  $fw = $entries | Where-Object { $_.Id -eq '{fwbootmgr}' } | Select-Object -First 1
  if (-not $fw) { throw 'bcdedit lists no firmware boot manager' }
  $linux = @($entries | Where-Object { $_.Description -eq $linuxLabel })
  if ($linux.Count -eq 0) {
    throw "No `"$linuxLabel`" boot entry in the firmware. Boot NixOS once from the F11 menu: it recreates it."
  }
  if ($linux.Count -gt 1) { throw "$($linux.Count) `"$linuxLabel`" boot entries in the firmware; not guessing which." }
  $first = @($fw.DisplayOrder)[0]
  $next = @($fw.BootSequence)[0]
  $firstName = ($entries | Where-Object { $_.Id -eq $first } | Select-Object -First 1).Description
  [pscustomobject]@{
    Linux          = $linux[0].Id
    First          = $first
    FirstName      = $firstName
    Next           = $next
    StayInWindows  = ($first -eq '{bootmgr}')
    UpdatesPending = (Test-UpdatesPending)
    Reason         = (Get-Reason)
  }
}

# One sentence on where the next restart goes.
function Get-Summary($s) {
  if ($s.Next -eq $s.Linux) { return 'The next restart goes to NixOS (once).' }
  if ($s.Next -eq '{bootmgr}') { return 'The next restart stays in Windows (once).' }
  if ($s.StayInWindows) {
    if ($s.Reason -eq 'updates') { return 'Restarts stay in Windows until the updates have finished.' }
    return 'Restarts stay in Windows, until you switch back or NixOS boots.'
  }
  if ($s.First -eq $s.Linux) { return 'Restarts go to NixOS.' }
  return "Restarts go to `"$($s.FirstName)`" (first in the firmware's boot order)."
}

function Set-First([string]$id) { Invoke-Bcdedit /set '{fwbootmgr}' displayorder $id /addfirst | Out-Null }
function Clear-Next { Invoke-Bcdedit /deletevalue '{fwbootmgr}' bootsequence | Out-Null }

function Set-Stay([bool]$on) {
  $s = Get-BootState
  if ($on) {
    Set-First '{bootmgr}'
    if ($s.Next) { try { Clear-Next } catch { } }
    Set-Reason 'manual'
    Write-Log 'stay on'
  } else {
    Set-First $s.Linux
    Set-Reason ''
    Write-Log 'stay off'
  }
}

# Where the next restart goes, once (the firmware's BootNext), whatever the
# boot order says: 'nixos', 'windows' or 'clear'.
function Set-Next([string]$target) {
  $s = Get-BootState
  switch ($target) {
    'nixos' { Invoke-Bcdedit /set '{fwbootmgr}' bootsequence $s.Linux | Out-Null }
    'windows' { Invoke-Bcdedit /set '{fwbootmgr}' bootsequence '{bootmgr}' | Out-Null }
    'clear' { if ($s.Next) { Clear-Next } }
  }
  Write-Log "next $target"
}

function Restart-Into([string]$target) {
  Set-Next $target
  $message = if ($target -eq 'nixos') { 'Restarting into NixOS' } else { 'Restarting (staying in Windows)' }
  Write-Log $message
  # A few seconds, so an SSH session sees the answer before it drops.
  & shutdown.exe /r /t 5 /d p:0:0 /c $message
  if ($LASTEXITCODE -ne 0) { throw "shutdown.exe failed ($LASTEXITCODE)" }
  "$message in 5 seconds."
}

# Matches the boot order to the updates: while some wait for a restart,
# restarts stay in Windows (they finish over one or more restarts); once
# they're done, restarts go to NixOS again. Run by the "Boot switch sync"
# task (SYSTEM): at startup, after Windows Update installs something, and
# from the shutdown script.
function Invoke-Sync {
  $s = Get-BootState
  if ($s.Reason -and -not $s.StayInWindows) {
    # NixOS booted since (it puts itself first): that ends any stay.
    Set-Reason ''
    Write-Log 'NixOS took first place since: stay cleared'
    $s = Get-BootState
  }
  if ($s.Reason -eq 'updates' -and -not $s.UpdatesPending) {
    Set-First $s.Linux
    Set-Reason ''
    Write-Log 'updates finished: restarts go to NixOS again'
  } elseif ($s.UpdatesPending -and -not $s.StayInWindows) {
    Set-First '{bootmgr}'
    Set-Reason 'updates'
    Write-Log 'updates waiting for a restart: staying in Windows until they finish'
  }
}

# Before every restart (local Group Policy shutdown script). Group Policy
# runs scripts without the privilege the firmware's variables need ("A
# required privilege is not held by the client"), so this hands over to the
# sync task, which runs as SYSTEM with it, and waits: Windows doesn't restart
# until the shutdown script has finished.
function Invoke-AtShutdown {
  $service = New-Object -ComObject Schedule.Service
  $service.Connect()
  $task = $service.GetFolder('\meloetta').GetTask('Boot switch sync')
  $before = $task.LastRunTime
  $task.Run($null) | Out-Null
  $deadline = (Get-Date).AddSeconds(60)
  do {
    Start-Sleep -Milliseconds 250
    $task = $service.GetFolder('\meloetta').GetTask('Boot switch sync')
    # 2 queued, 4 running; until LastRunTime moves, it hasn't started yet.
  } while (($task.State -in 2, 4 -or $task.LastRunTime -eq $before) -and (Get-Date) -lt $deadline)
  Write-Log ('sync task finished (state {0}, result 0x{1:X})' -f $task.State, $task.LastTaskResult)
}

function Show-Gui {
  Add-Type -AssemblyName PresentationFramework
  # Catppuccin Macchiato, teal: the NixOS desktop's colours (common/theme).
  [xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Boot switch" SizeToContent="Height" Width="560"
        WindowStartupLocation="CenterScreen" ResizeMode="NoResize"
        Background="#24273a" Foreground="#cad3f5"
        FontFamily="Atkinson Hyperlegible Next, Segoe UI" FontSize="15">
  <Window.Resources>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#cad3f5"/>
      <Setter Property="Background" Value="#363a4f"/>
      <Setter Property="Padding" Value="14,7"/>
      <Setter Property="Margin" Value="0,0,8,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="6"
                    Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="b" Property="Background" Value="#494d64"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <StackPanel Margin="22">
    <TextBlock Text="Boot switch" FontSize="22" FontWeight="SemiBold" Foreground="#8bd5ca" Margin="0,0,0,12"/>
    <TextBlock Name="Summary" TextWrapping="Wrap" Margin="0,0,0,8"/>
    <TextBlock Name="Updates" TextWrapping="Wrap" Foreground="#eed49f" Margin="0,0,0,8" Visibility="Collapsed"
               Text="Windows has updates waiting for a restart, so restarts stay in Windows until they finish. Restart into NixOS skips them for now."/>
    <CheckBox Name="Stay" Foreground="#cad3f5" Margin="0,8,0,18" VerticalContentAlignment="Center">
      <TextBlock Text="Stay in Windows across restarts" Margin="4,0,0,0"/>
    </CheckBox>
    <StackPanel Orientation="Horizontal">
      <Button Name="ToNixos" Content="Restart into NixOS" Background="#8bd5ca" Foreground="#181926"/>
      <Button Name="ToWindows" Content="Restart (stay in Windows)"/>
      <Button Name="Close" Content="Close" Margin="0"/>
    </StackPanel>
    <TextBlock Name="Error" TextWrapping="Wrap" Foreground="#ed8796" Margin="0,12,0,0" Visibility="Collapsed"/>
  </StackPanel>
</Window>
'@
  $window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
  $find = { param($name) $window.FindName($name) }
  $summary = & $find 'Summary'; $updates = & $find 'Updates'; $stay = & $find 'Stay'; $err = & $find 'Error'

  $showError = { param($e) $err.Text = "$e"; $err.Visibility = 'Visible' }
  $refresh = {
    try {
      $s = Get-BootState
      $stay.IsChecked = $s.StayInWindows
      $summary.Text = Get-Summary $s
      $updates.Visibility = if ($s.UpdatesPending) { 'Visible' } else { 'Collapsed' }
    } catch { & $showError $_ }
  }
  $stay.Add_Click({
    try { Set-Stay ([bool]$stay.IsChecked) } catch { & $showError $_ }
    & $refresh
  })
  $restart = { param($target, $question)
    $answer = [Windows.MessageBox]::Show($window, "$question`n`nOpen programs close without saving.", 'Boot switch', 'OKCancel', 'Question')
    if ($answer -ne 'OK') { return }
    try { Restart-Into $target | Out-Null; $window.Close() } catch { & $showError $_ }
  }
  (& $find 'ToNixos').Add_Click({ & $restart 'nixos' 'Restart into NixOS now?' })
  (& $find 'ToWindows').Add_Click({ & $restart 'windows' 'Restart now, staying in Windows?' })
  (& $find 'Close').Add_Click({ $window.Close() })
  & $refresh
  $window.ShowDialog() | Out-Null
}

try {
  switch ($Command) {
    'status' {
      $s = Get-BootState
      Get-Summary $s
      if ($s.UpdatesPending) { 'Windows has updates waiting for a restart.' }
    }
    'stay' {
      if ($Value -notin 'on', 'off') { throw 'usage: boot-switch stay on|off' }
      Set-Stay ($Value -eq 'on')
      $s = Get-BootState
      Get-Summary $s
      if ($Value -eq 'off' -and $s.UpdatesPending -and -not $s.Next) {
        'Windows has updates waiting for a restart, so the next restart stays in Windows anyway. To skip them for now: boot-switch next nixos'
      }
    }
    'next' {
      if ($Value -notin 'nixos', 'windows', 'clear') { throw 'usage: boot-switch next nixos|windows|clear' }
      Set-Next $Value
      Get-Summary (Get-BootState)
    }
    'nixos' { Restart-Into 'nixos' }
    'windows' { Restart-Into 'windows' }
    'gui' { Show-Gui }
    'help' {
      # The usage list at the top of this file, up to its first blank line.
      $lines = @(Get-Content -Path $PSCommandPath)
      $start = [Array]::FindIndex($lines, [Predicate[string]] { param($l) $l -like '    boot-switch `[status`]*' })
      for ($i = $start; $i -lt $lines.Count -and $lines[$i].Trim(); $i++) { $lines[$i].Substring(4) }
    }
    'shutdown' { Invoke-AtShutdown }
    'sync' { Invoke-Sync }
    'startup' { Invoke-Sync }   # the old name, for tasks set up before
  }
} catch {
  Write-Log "error: $_"
  if ($Command -eq 'gui') {
    Add-Type -AssemblyName PresentationFramework
    [Windows.MessageBox]::Show("$_", 'Boot switch', 'OK', 'Error') | Out-Null
  }
  throw
}
