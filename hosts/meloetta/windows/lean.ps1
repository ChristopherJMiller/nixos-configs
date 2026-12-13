#Requires -RunAsAdministrator
<#
  Keeps meloetta's Windows lean: preinstalled apps that aren't wanted here,
  Start menu and lock screen ads and suggestions, Bing in search, advertising
  and tailored experiences, and apps starting at login. Windows' diagnostic
  data stays at its default, on purpose. Run by apply.ps1, over SSH as the
  desktop user, so the HKCU settings are that user's; safe to run again.

  ASCII only (Windows PowerShell 5.1 reads a script without a BOM in the ANSI
  code page).
#>
$ErrorActionPreference = 'Stop'

# Store apps to remove, for every user and from the image new users get.
# Kept on purpose: Notepad, Terminal, Calculator, Paint, Photos, Snipping
# Tool, Media Player, Camera, Sticky Notes, the Store, OneDrive, Feedback Hub,
# and every Xbox piece (Game Pass, Game Bar).
$remove = @(
  'Clipchamp.Clipchamp'
  'Microsoft.BingNews'
  'Microsoft.BingSearch'
  'Microsoft.BingWeather'
  'Microsoft.GetHelp'
  'Microsoft.MicrosoftOfficeHub'
  'Microsoft.MicrosoftSolitaireCollection'
  'Microsoft.OutlookForWindows'
  'Microsoft.PowerAutomateDesktop'
  'Microsoft.Todos'
  'Microsoft.Windows.DevHome'
  'Microsoft.WindowsAlarms'
  'Microsoft.WindowsSoundRecorder'
  'Microsoft.YourPhone'                    # Phone Link
  'MicrosoftCorporationII.QuickAssist'
  'MicrosoftWindows.Client.WebExperience'  # Widgets
  'MicrosoftWindows.CrossDevice'           # Phone Link's helper
  'MSTeams'
)

# This user's only apps allowed to start at login, by Run-entry or Startup
# folder name (prefix). Every other one (launchers, chat apps, browsers) is
# disabled the way Task Manager does it (StartupApproved), which survives the
# app writing its entry again. Tailscale (remote control) starts for all
# users, outside these, and stays.
$autostart = @(
  'OneDrive'
)

# Writes only what differs, noting it in $changed. A setting Windows refuses
# (some are guarded against scripts) warns and the rest go ahead.
$changed = $false
function Set-Reg([string]$key, [string]$name, $value, [string]$type = 'DWord') {
  try {
    if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
    $now = (Get-ItemProperty -Path $key -Name $name -ErrorAction SilentlyContinue).$name
    if ($null -ne $now -and ((@($now) -join ',') -eq (@($value) -join ','))) { return }
    Set-ItemProperty -Path $key -Name $name -Value $value -Type $type
    $script:changed = $true
  } catch { Write-Warning "  $key\$name : $($_.Exception.Message)" }
}

Write-Host '== Lean: preinstalled apps'
# From the image first: removing the installed copies for all users can take
# the image's copy with it, and a second removal then fails.
foreach ($p in @(Get-AppxProvisionedPackage -Online | Where-Object { $remove -contains $_.DisplayName })) {
  try { Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -AllUsers | Out-Null }
  catch { Write-Warning "  $($p.DisplayName) (image): $($_.Exception.Message)" }
}
foreach ($name in $remove) {
  foreach ($p in @(Get-AppxPackage -AllUsers -Name $name)) {
    try { Remove-AppxPackage -Package $p.PackageFullName -AllUsers; Write-Host "  removed $name" }
    catch { Write-Warning "  $name : $($_.Exception.Message)" }
  }
}
# (No AllowNewsAndInterests policy: Windows refuses scripts that key now.)

Write-Host '== Lean: Start menu, search, lock screen'
$advanced = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
Set-Reg $advanced 'Start_IrisRecommendations' 0   # tips, shortcuts, new apps
Set-Reg $advanced 'Start_AccountNotifications' 0
Set-Reg $advanced 'Start_TrackDocs' 0              # recent files in Start
Set-Reg $advanced 'Start_Layout' 1                 # more pins, fewer recommendations
Set-Reg $advanced 'HideFileExt' 0                  # show file extensions
# Search: no Bing web results or "search highlights".
Set-Reg 'HKCU:\Software\Policies\Microsoft\Windows\Explorer' 'DisableSearchBoxSuggestions' 1
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDynamicSearchBoxEnabled' 0
# Suggestions, ads and silently installed "suggested" apps.
$cdm = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
foreach ($n in 'SilentInstalledAppsEnabled', 'SystemPaneSuggestionsEnabled', 'SoftLandingEnabled',
  'PreInstalledAppsEnabled', 'OemPreInstalledAppsEnabled', 'RotatingLockScreenOverlayEnabled',
  'SubscribedContent-310093Enabled', 'SubscribedContent-338387Enabled', 'SubscribedContent-338388Enabled',
  'SubscribedContent-338389Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled') {
  Set-Reg $cdm $n 0
}
# "Suggest ways to finish setting up my device", and suggestion toasts.
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled' 0
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested' 'Enabled' 0

Write-Host '== Lean: advertising ID and tailored experiences off'
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' 0

Write-Host '== Lean: apps starting at login'
# Edge: no startup boost or background mode (it appears "managed" for that).
Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0
Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0
# 03 = disabled (02 = enabled), then the time of the change (left zero).
$disabled = [byte[]](3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
$approved = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
function Test-Autostart([string]$name) { @($autostart | Where-Object { $name.StartsWith($_) }).Count -gt 0 }
foreach ($n in @((Get-Item 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run').GetValueNames())) {
  if (Test-Autostart $n) { continue }
  Set-Reg "$approved\Run" $n $disabled 'Binary'
  Write-Host "  off: $n"
}
foreach ($f in @(Get-ChildItem -Path ([Environment]::GetFolderPath('Startup')) -File -ErrorAction SilentlyContinue)) {
  if ($f.Name -eq 'desktop.ini' -or (Test-Autostart $f.Name)) { continue }
  Set-Reg "$approved\StartupFolder" $f.Name $disabled 'Binary'
  Write-Host "  off: $($f.Name) (Startup folder)"
}

# Explorer reads most of the above at start: restart it if any changed (the
# taskbar blinks).
if ($changed) { Get-Process explorer -ErrorAction SilentlyContinue | Stop-Process -Force }
