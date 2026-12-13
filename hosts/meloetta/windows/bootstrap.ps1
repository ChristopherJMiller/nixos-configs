#Requires -RunAsAdministrator
<#
  meloetta's Windows: the one step done by hand (README.md). Turns on
  Windows' own OpenSSH server so the rest of this folder is applied over SSH
  from NixOS:

    - logins with chris's SSH key only (the ed25519 key in gpg-agent, the one
      the NixOS hosts trust); passwords are refused
    - port 22 open to the tailnet and the home LAN only
    - Windows PowerShell as the login shell

  Safe to run again. ASCII only: Windows PowerShell 5.1 reads a script
  without a BOM in the ANSI code page.
#>
$ErrorActionPreference = 'Stop'
$key = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICHR4q3amhKDhCF6+xa3oTXJX2ycN503+cEo/gpnOkFt git@chrismiller.xyz'
$openssh = Join-Path $env:SystemRoot 'System32\OpenSSH'
$ssh = Join-Path $env:ProgramData 'ssh'
$config = Join-Path $ssh 'sshd_config'
$keys = Join-Path $ssh 'administrators_authorized_keys'

Write-Host '== OpenSSH server'
if (-not (Get-Service sshd -ErrorAction SilentlyContinue)) {
  $cap = Get-WindowsCapability -Online -Name 'OpenSSH.Server*' | Select-Object -First 1
  if (-not $cap) { throw 'This Windows offers no OpenSSH.Server capability' }
  Write-Host "Installing $($cap.Name) (from Windows Update: a minute or two)"
  Add-WindowsCapability -Online -Name $cap.Name | Out-Null
}
Set-Service sshd -StartupType Automatic
# The first start creates C:\ProgramData\ssh: host keys and sshd_config.
Start-Service sshd

Write-Host '== Key-only logins'
# An administrator's keys come from this file, not ~\.ssh, and sshd ignores
# it unless only SYSTEM and Administrators can write it. ASCII: a BOM would
# break the key line.
[IO.File]::WriteAllText($keys, "$key`n", [Text.Encoding]::ASCII)
icacls.exe $keys /inheritance:r /grant '*S-1-5-18:F' /grant '*S-1-5-32-544:F' | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls failed on $keys" }

# sshd keeps the first value it reads for a setting, and global settings
# must come before the Match block that ends the stock file: so at the top.
$marker = '# meloetta: SSH keys only (bootstrap.ps1)'
$text = [IO.File]::ReadAllText($config)
if (-not $text.Contains($marker)) {
  [IO.File]::WriteAllText($config, "$marker`r`nPasswordAuthentication no`r`n`r`n$text", [Text.Encoding]::ASCII)
}
& (Join-Path $openssh 'sshd.exe') -t
if ($LASTEXITCODE -ne 0) { throw "sshd -t rejects $config" }

Write-Host '== PowerShell as the login shell'
$reg = 'HKLM:\SOFTWARE\OpenSSH'
if (-not (Test-Path $reg)) { New-Item -Path $reg | Out-Null }
New-ItemProperty -Path $reg -Name DefaultShell -PropertyType String -Force `
  -Value (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') | Out-Null

Write-Host '== Firewall: SSH from the tailnet and the home LAN only'
# The stock rule allows port 22 from anywhere.
Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue | Disable-NetFirewallRule
Get-NetFirewallRule -Name 'meloetta-ssh' -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -Name 'meloetta-ssh' -DisplayName 'SSH (tailnet and home LAN)' `
  -Direction Inbound -Action Allow -Protocol TCP -LocalPort 22 -Profile Any `
  -RemoteAddress '100.64.0.0/10', 'fd7a:115c:a1e0::/48', '192.168.0.0/24' | Out-Null

Restart-Service sshd

$tailnet = '(not on the tailnet yet)'
$tailscale = Join-Path $env:ProgramFiles 'Tailscale\tailscale.exe'
if (Test-Path $tailscale) {
  try { $tailnet = ((& $tailscale status --json | ConvertFrom-Json).Self.DNSName).TrimEnd('.') } catch { }
}
Write-Host ''
Write-Host 'DONE. SSH is on, for the key only.'
Write-Host "  user:      $env:USERNAME"
Write-Host "  computer:  $env:COMPUTERNAME"
Write-Host "  tailnet:   $tailnet"
& (Join-Path $openssh 'ssh-keygen.exe') -lf (Join-Path $ssh 'ssh_host_ed25519_key.pub')
