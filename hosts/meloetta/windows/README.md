# meloetta's Windows

Windows 11 Pro on meloetta's 1 TB drive (NE-1TB), with its own ESP, for what
needs Windows: games with anti-cheat (Fortnite, Riot), Game Pass. Nix can't
manage Windows, so its setup lives here as scripts that are safe to re-run,
applied over SSH from NixOS. Development stays in NixOS.

## Setting it up

1. **By hand, once:** Tailscale (`winget install -e --id Tailscale.Tailscale`,
   then sign in), then `bootstrap.ps1` in an administrator PowerShell. It
   turns on Windows' OpenSSH server for chris's key only, reachable from the
   tailnet and the home LAN.
2. **From NixOS, over SSH**, every time this folder changes:

   ```sh
   scp -r hosts/meloetta/windows alumu@meloetta-win:meloetta-windows
   ssh alumu@meloetta-win powershell -ExecutionPolicy Bypass -File meloetta-windows\apply.ps1
   ```

## The boot switch

Every NixOS boot puts NixOS first in the firmware's boot order
(`../windows-boot/default.nix`), so a restart from Windows goes to NixOS.
`boot-switch.ps1` is the Windows side of that:

| From Windows | What restarts do |
| --- | --- |
| nothing set | go to NixOS |
| **Stay in Windows** on (Start menu "Boot switch", or `boot-switch stay on`) | stay in Windows, until switched off or NixOS boots |
| updates waiting for a restart | stay in Windows until they've finished, then go to NixOS again (automatic) |
| **Next restart: NixOS** (`boot-switch next nixos`) | the next one goes to NixOS, whenever it comes, whatever else is set (`next windows`: stays in Windows; `next clear`) |
| **Restart into NixOS** (Boot switch window, `boot-switch nixos`, `restart-to-nixos`) | the same, restarting now |

All of it from the command line too (`boot-switch help`), and so from another
machine: `ssh alumu@meloetta-win restart-to-nixos`, or
`ssh alumu@meloetta-win boot-switch next nixos` to leave the restart for
later. Booting NixOS from the F11 menu also ends any stay. Log:
`C:\ProgramData\meloetta\boot-switch.log`.

How: the firmware's own BootOrder and BootNext variables, set with
`bcdedit /set {fwbootmgr} displayorder|bootsequence`, the same ones NixOS's
"Restart to Windows" uses. The automatic part is a SYSTEM task that keeps
the boot order matching the updates ahead of time (at startup, after updates
install, and every 5 minutes): once a restart has begun, Windows starts
nothing that could still change it.

## Reinstalling

Windows Setup fails on this machine: it insists on writing boot files to the
NixOS drive's ESP. So Windows goes on from NixOS instead, and only its boot
files come from the Windows USB stick (Ventoy):

1. In NixOS: `sudo bash install-from-nixos.sh /path/to/Win11.iso`. It erases
   only the 1 TB drive (checked by model and serial), partitions it (ESP
   "SYSTEM", MSR, Windows) and applies Windows 11 Pro with wimlib.
2. Boot the stick (F11) into the Windows ISO; at the first Setup screen,
   Shift+F10, then:

   ```
   diskpart
   list volume
   select volume N        (SYSTEM, FAT32, 512 MB: not the 2 GB one, NixOS's)
   assign letter=S
   exit
   bcdboot C:\Windows /s S: /f UEFI
   wpeutil reboot
   ```

   (`C:` is the "Windows" NTFS volume's letter in `list volume`.)
3. Windows' first-run setup, then "Setting it up" above. Secure Boot can stay
   on throughout: Windows is signed by Microsoft, whose keys meloetta keeps.
