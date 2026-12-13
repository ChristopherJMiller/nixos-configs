# meloetta-win

Windows 11 Pro on **meloetta**, a desktop that dual-boots with NixOS. Windows
is for games (Fortnite, Valorant, Game Pass, Steam) and other Windows-only
tasks; development happens in NixOS. Keep Windows lean: don't install tools
or services that aren't needed for that.

## Never

- **Write to the NixOS drive** (the 2 TB one). Windows only sees its EFI
  partition, a hidden 2 GB FAT32 volume: no `bcdboot`, `diskpart`,
  formatting or drive letters for it.
- **Change the firmware's boot entries or boot order directly**
  (`bcdedit /set {fwbootmgr}`, deleting entries). Use `boot-switch` instead.
- **Touch Secure Boot or BitLocker.** meloetta's Secure Boot keys were
  enrolled from NixOS; changing them, or the firmware settings, breaks the
  TPM unlock of both systems.

## Where the setup lives

This machine is set up by scripts in the NixOS config repo,
https://github.com/ChristopherJMiller/nixos-configs, folder
`hosts/meloetta/windows/` (see its README.md). They're applied over SSH from
NixOS by `apply.ps1`. A change meant to last belongs in those scripts, or the
next apply or reinstall loses it: propose the script change too.

## Handy

- `boot-switch` (`help` lists it all): where restarts go. `stay on|off`;
  `next nixos|windows|clear` sets the next restart only, restarting nothing;
  `restart-to-nixos` restarts into NixOS now.
- `windows-update [-Drivers]`: installs waiting updates, from SSH too.
- Logs: `C:\ProgramData\meloetta\*.log`.
