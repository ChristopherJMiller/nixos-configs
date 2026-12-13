#Requires -RunAsAdministrator
<#
  meloetta's Windows apps beyond Windows' own: only what needs Windows.
  winget installs what's missing and leaves the rest alone; the launchers
  update themselves. Run by apply.ps1; safe to run again.

  ASCII only (Windows PowerShell 5.1 reads a script without a BOM in the ANSI
  code page).
#>
$ErrorActionPreference = 'Stop'

$apps = @(
  @{ Id = 'Mozilla.Firefox' }
  @{ Id = 'Tailscale.Tailscale' }
  # Pinned: the new launcher (0.x) looks older to winget than the old one
  # (1.x), which `winget upgrade` would put back.
  @{ Id = 'EpicGames.EpicGamesLauncher'; Pin = $true }
  @{ Id = 'Valve.Steam' }
  # Its installer is the Riot Client's window: not over SSH.
  @{ Id = 'RiotGames.Valorant.NA'; ByHand = $true }
  # Claude Code, so agents can work on Windows itself (its shell tool needs
  # Git for Windows' bash). Instructions for them: CLAUDE.md here,
  # copied to ~\.claude by apply.ps1.
  @{ Id = 'Git.Git' }
  @{ Id = 'Anthropic.ClaudeCode' }
  # Chat, as on NixOS; none of them starts at login (lean.ps1), as there.
  @{ Id = 'Discord.Discord' }
  @{ Id = 'Element.Element' }
  @{ Id = 'SlackTechnologies.Slack' }
  @{ Id = 'OpenWhisperSystems.Signal' }
  @{ Id = 'Telegram.TelegramDesktop' }
  @{ Id = 'Mumble.Mumble.Client' }
  # Game Pass: the Xbox app is part of Windows; it installs Gaming Services
  # itself the first time it opens.
)

$winget = @('--exact', '--accept-source-agreements', '--disable-interactivity')
$pins = (winget pin list --disable-interactivity 2>$null) -join "`n"
$byHand = @()
foreach ($app in $apps) {
  $id = $app.Id
  winget list --id $id @winget 2>&1 | Out-Null
  if ($LASTEXITCODE -eq 0) {
    Write-Host "  $id (installed)"
  } elseif ($app.ByHand) {
    $byHand += $id
  } else {
    Write-Host "  $id (installing)"
    winget install --id $id --silent --accept-package-agreements @winget
    if ($LASTEXITCODE -ne 0) { Write-Warning "  $id : winget install failed ($LASTEXITCODE)" }
  }
  if ($app.Pin -and $pins -notmatch [regex]::Escape($id)) {
    winget pin add --id $id @winget | Out-Null
  }
}
if ($byHand) {
  Write-Host ''
  Write-Host 'Install these at the desktop (they open a window):'
  foreach ($id in $byHand) { Write-Host "  winget install -e --id $id" }
}
