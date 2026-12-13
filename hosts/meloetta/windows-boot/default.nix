# "Restart to Windows": boots Windows once through the firmware's BootNext,
# so the next restart after that is back in NixOS. Only from meloetta's own
# Plasma session: that also takes devbox down, and nothing comes back until
# someone at the machine boots NixOS again, so polkit refuses it from SSH or
# xrdp outright (no password prompt). The firmware entry is looked up by its
# label every time (./find-entry.sh): a renumbered entry still works, and a
# missing or duplicated one stops before anything reboots.
#
# Started from the snowflake menu (hosts/meloetta/plasma.nix) or the
# launcher's "Windows" entry, both via `restart-to-windows`, which asks
# first.
{ config, pkgs, ... }:

let
  unit = "reboot-to-windows.service";
  icon = "distributor-logo-windows";
  esp = config.boot.loader.efi.efiSysMountPoint;
  # NixOS's ESP is partition 1 of this disk (../disko.nix).
  disk = config.disko.devices.disk.main.device;

  findEntry = pkgs.writeShellApplication {
    name = "windows-boot-entry";
    runtimeInputs = [ pkgs.efibootmgr ];
    text = builtins.readFile ./find-entry.sh;
  };

  restartToWindows = pkgs.writeShellApplication {
    name = "restart-to-windows";
    runtimeInputs = [
      pkgs.kdePackages.kdialog
      pkgs.systemd
    ];
    text = ''
      kdialog --title "Restart to Windows" --continue-label "Restart" --warningcontinuecancel \
        $'Restart meloetta into Windows now?\n\ndevbox stops too, and both stay offline until meloetta boots NixOS again.' \
        || exit 0
      if ! systemctl start ${unit}; then
        kdialog --title "Restart to Windows" --error \
          "meloetta didn't restart: the Windows boot entry couldn't be set. See journalctl -u ${unit}."
        exit 1
      fi
    '';
  };
in
{
  systemd.services.reboot-to-windows = {
    description = "Restart into Windows once (firmware BootNext)";
    # Without the default Conflicts=shutdown.target, the reboot it starts
    # doesn't cancel its own start job, so `systemctl start` reports success.
    unitConfig.DefaultDependencies = false;
    path = [
      pkgs.efibootmgr
      pkgs.systemd
    ];
    serviceConfig.Type = "oneshot";
    # errexit: a failed lookup or efibootmgr call never reaches the reboot.
    script = ''
      set -euo pipefail
      entry=$(${findEntry}/bin/windows-boot-entry)
      echo "BootNext → Boot$entry (Windows Boot Manager)"
      efibootmgr --bootnext "$entry" >/dev/null
      systemctl reboot
    '';
  };

  # Windows Setup and feature updates move "Windows Boot Manager" to the
  # front of BootOrder. Every NixOS boot puts systemd-boot's "Linux Boot
  # Manager" (lanzaboote keeps that label) back in front, so a plain restart
  # keeps landing in NixOS. BootNext above is separate and unaffected.
  # The firmware may delete the entry while its disk is unplugged (as for the
  # Windows install), leaving only F11's fallback "UEFI OS" entry; a missing
  # entry is then recreated, first in BootOrder (efibootmgr --create puts it
  # there). Duplicated entries only log; nothing is rewritten then.
  systemd.services.nixos-first-in-bootorder = {
    description = "Keep NixOS first in the firmware BootOrder";
    wantedBy = [ "multi-user.target" ];
    after = [ "sys-firmware-efi-efivars.mount" ];
    path = [ pkgs.efibootmgr ];
    serviceConfig.Type = "oneshot";
    script = ''
      set -euo pipefail
      if ! linux=$(${findEntry}/bin/windows-boot-entry "Linux Boot Manager" 2>&1); then
        echo "$linux"
        case $linux in
          *'no "Linux Boot Manager"'*) ;;
          *) exit 0 ;;
        esac
        [ -e ${esp}/EFI/systemd/systemd-bootx64.efi ] || exit 0
        efibootmgr --create --disk ${disk} --part 1 \
          --label "Linux Boot Manager" \
          --loader '\EFI\systemd\systemd-bootx64.efi' >/dev/null
        echo "Recreated \"Linux Boot Manager\" (ESP on ${disk}), first in BootOrder"
        exit 0
      fi
      order=$(efibootmgr | sed -nE 's/^BootOrder: //p')
      [ "''${order%%,*}" = "$linux" ] && exit 0
      rest=$(tr ',' '\n' <<<"$order" | grep -vix "$linux" | paste -sd, -) || true
      new=$linux''${rest:+,$rest}
      efibootmgr --bootorder "$new" >/dev/null
      echo "BootOrder $order → $new"
    '';
  };

  security.polkit.extraConfig = ''
    // Restart to Windows: chris may start it without a password, but only
    // from the local, active session at meloetta (not SSH or xrdp).
    polkit.addRule(function (action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          action.lookup("unit") == "${unit}" &&
          action.lookup("verb") == "start" && subject.user == "chris") {
        return (subject.local && subject.active) ? polkit.Result.YES : polkit.Result.NO;
      }
    });
  '';

  environment.systemPackages = [
    restartToWindows
    # Plasma only: the XFCE (xrdp) session can't use it anyway.
    (pkgs.makeDesktopItem {
      name = "restart-to-windows";
      desktopName = "Windows";
      comment = "Restart into Windows";
      inherit icon;
      exec = "restart-to-windows";
      categories = [ "System" ];
      onlyShowIn = [ "KDE" ];
    })
  ];
}
