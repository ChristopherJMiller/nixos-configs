# Re-linking the TPM after a Secure Boot change. cryptroot's TPM key slot
# is sealed to PCR7 (./disko.nix, ./disk-unlock.nix), which follows the
# Secure Boot state: toggling it, a BIOS update, or Windows installing a
# Secure Boot (db/dbx) update all change it. The disk then needs the YubiKey
# once, and the TPM has to be sealed to the new state.
#
# Deliberately not automatic: noticing such a change is what the link is
# for, so re-sealing to whatever the firmware now says would approve the
# very change it exists to catch (and adding a slot needs an existing key,
# the YubiKey or the passphrase, anyway). Instead:
#   - tpm-link-check (every boot) tests whether the TPM still unlocks the
#     disk and records the Secure Boot state in /run/tpm-link/status.
#   - tpm-link-notify (at login) tells you when it doesn't: whether the
#     change looks like meloetta's own Secure Boot (on, firmware not in Setup
#     Mode, platform key still meloetta's) or not, with a button that opens
#     relink-tpm in kitty.
#   - relink-tpm shows the same checks, wants "relink" typed when they look
#     wrong, re-seals with the YubiKey (or --passphrase), and verifies.
{ config, pkgs, ... }:

let
  device = config.boot.initrd.luks.devices.cryptroot.device;
  pcrs = "7";
  status = "/run/tpm-link/status";
  pkCert = "${config.boot.lanzaboote.pkiBundle}/keys/PK/PK.pem";
  # The firmware's platform key (EFI global variable GUID).
  pkVar = "/sys/firmware/efi/efivars/PK-8be4df61-93ca-11d2-aa0d-00e098032b8c";

  tools = with pkgs; [
    coreutils
    cryptsetup
    gnugrep
    jq
    openssl
    sbctl
  ];

  # Shared by the boot check and relink-tpm, which both run as root.
  common = ''
    # Does the TPM key slot unlock the disk right now? Opens nothing: a test
    # through systemd's own libcryptsetup token plugin. nixpkgs' cryptsetup
    # loads token plugins from the library search path, not a directory
    # (relative-token-path.patch; it ignores --external-tokens-path).
    tpm_unlocks() {
      LD_LIBRARY_PATH=${config.systemd.package}/lib/cryptsetup \
        cryptsetup open --test-passphrase --token-only --token-type systemd-tpm2 \
        ${device} >/dev/null 2>&1
    }

    # Sets secure_boot (on/off), setup_mode (yes/no) and pk: "meloetta" if
    # the firmware's platform key is the one lanzaboote enrolled, "other" if
    # it's someone else's, "none" if it's gone.
    read_secure_boot() {
      local json ours
      json=$(sbctl status --json)
      secure_boot=$(jq -r 'if .secure_boot then "on" else "off" end' <<<"$json")
      setup_mode=$(jq -r 'if .setup_mode then "yes" else "no" end' <<<"$json")
      if [ ! -s ${pkVar} ]; then
        pk=none
        return
      fi
      ours=$(openssl x509 -in ${pkCert} -outform DER 2>/dev/null | od -An -v -tx1 | tr -d ' \n') || true
      if [ -n "$ours" ] && od -An -v -tx1 ${pkVar} | tr -d ' \n' | grep -qF "$ours"; then
        pk=meloetta
      else
        pk=other
      fi
    }

    looks_normal() {
      [ "$secure_boot" = on ] && [ "$setup_mode" = no ] && [ "$pk" = meloetta ]
    }

    write_status() {
      mkdir -p "$(dirname ${status})"
      printf 'tpm=%s\nsecure_boot=%s\nsetup_mode=%s\npk=%s\n' \
        "$1" "$secure_boot" "$setup_mode" "$pk" >${status}.new
      mv ${status}.new ${status}
    }
  '';

  check = pkgs.writeShellApplication {
    name = "tpm-link-check";
    runtimeInputs = tools;
    text = common + ''
      read_secure_boot
      if tpm_unlocks; then
        write_status ok
      else
        write_status broken
      fi
      cat ${status}
    '';
  };

  relink = pkgs.writeShellApplication {
    name = "relink-tpm";
    runtimeInputs = tools ++ [ config.systemd.package ];
    text = ''
      if [ "$(id -u)" -ne 0 ]; then
        exec sudo "$0" "$@"
      fi
      unlock=yubikey
      case "''${1-}" in
        --passphrase) unlock=passphrase ;;
        "") ;;
        *)
          echo "usage: relink-tpm [--passphrase]" >&2
          exit 2
          ;;
      esac
    ''
    + common
    + ''
      read_secure_boot
      if tpm_unlocks; then
        write_status ok
        echo "The TPM already unlocks the disk: nothing to do."
        exit 0
      fi

      echo "The TPM no longer unlocks the disk: the Secure Boot state has changed since it was linked."
      echo "  Secure Boot:   $secure_boot"
      echo "  Setup Mode:    $setup_mode"
      echo "  Platform key:  $pk"
      echo
      if looks_normal; then
        echo "That's meloetta's own Secure Boot setup (a Windows Secure Boot update or a BIOS change, say)."
      else
        echo "WARNING: this is not meloetta's normal Secure Boot setup:"
        [ "$secure_boot" = on ] || echo "  - Secure Boot is off, so anything can boot on this machine."
        [ "$setup_mode" = no ] || echo "  - The firmware is in Setup Mode: its Secure Boot keys were cleared."
        [ "$pk" = meloetta ] || echo "  - The platform key isn't meloetta's (it's: $pk)."
        echo "Re-linking makes the disk unlock by itself in this state. If you didn't change this yourself, stop here."
        read -r -p "Type 'relink' to re-link anyway: " answer
        if [ "$answer" != relink ]; then
          echo "Not re-linked."
          exit 1
        fi
      fi
      echo

      # Enrolls the new TPM slot first; --wipe-slot then removes the old
      # TPM slot(s), never the one just enrolled.
      case $unlock in
        yubikey)
          echo "YubiKey: plug it into a port on the PC itself (not the hub), enter its PIN, then touch it when it blinks."
          echo "(No YubiKey? Run: relink-tpm --passphrase)"
          systemd-cryptenroll ${device} --unlock-fido2-device=auto \
            --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=${pcrs}
          ;;
        passphrase)
          echo "Recovery passphrase (in Bitwarden; pasting works):"
          systemd-cryptenroll ${device} \
            --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=${pcrs}
          ;;
      esac

      if tpm_unlocks; then
        write_status ok
        echo
        echo "Done: the TPM unlocks the disk again. The next boot won't ask for the YubiKey."
      else
        write_status broken
        echo
        echo "The TPM still doesn't unlock the disk." >&2
        exit 1
      fi
    '';
  };

  notify = pkgs.writeShellApplication {
    name = "tpm-link-notify";
    runtimeInputs = with pkgs; [
      coreutils
      gnused
      kitty
      libnotify
    ];
    text = ''
      # The boot check may still be running when the session starts.
      for _ in $(seq 60); do
        [ -e ${status} ] && break
        sleep 1
      done
      [ -e ${status} ] || exit 0
      get() { sed -n "s/^$1=//p" ${status}; }
      [ "$(get tpm)" = broken ] || exit 0

      secure_boot=$(get secure_boot)
      setup_mode=$(get setup_mode)
      pk=$(get pk)
      if [ "$secure_boot" = on ] && [ "$setup_mode" = no ] && [ "$pk" = meloetta ]; then
        urgency=normal
        body="The disk needed the YubiKey because the Secure Boot state changed (a Windows Secure Boot update or a BIOS change, say). Secure Boot is on and the keys are still meloetta's: re-link the TPM so the disk unlocks by itself again."
      else
        urgency=critical
        body="The disk needed the YubiKey, and Secure Boot isn't in meloetta's normal state (Secure Boot: $secure_boot, Setup Mode: $setup_mode, platform key: $pk). If you didn't change this yourself, don't re-link."
      fi
      action=$(notify-send --app-name="Disk unlock" --icon=drive-harddisk-encrypted \
        --urgency="$urgency" --expire-time=0 --wait \
        --action=relink="Re-link TPM…" \
        "The TPM no longer unlocks the disk" "$body") || exit 0
      if [ "$action" = relink ]; then
        exec kitty --title "Re-link TPM" --hold ${relink}/bin/relink-tpm
      fi
    '';
  };
in
{
  environment.systemPackages = [ relink ];

  systemd.services.tpm-link-check = {
    description = "Check that the TPM still unlocks cryptroot";
    wantedBy = [ "multi-user.target" ];
    after = [ "tpm2.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${check}/bin/tpm-link-check";
    };
  };

  systemd.user.services.tpm-link-notify = {
    description = "Offer to re-link the TPM after a Secure Boot change";
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
    unitConfig.ConditionUser = "!@system";
    serviceConfig.ExecStart = "${notify}/bin/tpm-link-notify";
  };
}
