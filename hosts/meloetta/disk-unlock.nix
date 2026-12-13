# What happens on screen when the TPM can't unlock cryptroot by itself
# (after a Secure Boot change; the methods and their order are in
# ./disko.nix). The aim: say what is wanted, wait for it, and never end in
# emergency mode, which with root locked is a dead end needing a reboot.
#
#   1. The TPM fails silently (~2 s).
#   2. "Plug in the YubiKey…" on the splash, if it isn't in a port on the PC
#      itself (the desk hub isn't up this early). Waits tokenTimeout.
#   3. "Please enter security token PIN": the YubiKey's PIN.
#   4. "Please confirm presence on security token to unlock": touch it when
#      it blinks.
#   5. Only then: the recovery passphrase (Bitwarden), asked until it's right.
{ ... }:

let
  # Seconds the YubiKey step waits for the key to appear before falling back
  # to the passphrase.
  tokenTimeout = 120;
in
{
  boot.initrd.luks.devices.cryptroot.crypttabExtraOpts = [
    "token-timeout=${toString tokenTimeout}"
    # Keep asking for the passphrase. The default, 3 tries, ends in
    # emergency mode (the YubiKey PIN typed into the passphrase box once did
    # exactly that).
    "tries=0"
  ];

  # systemd-cryptsetup's libcryptsetup token-plugin route first asks a vague
  # "LUKS2 token PIN" and, when the YubiKey isn't plugged in, goes straight
  # to the passphrase without waiting. Its built-in route (systemd 260,
  # src/cryptsetup/cryptsetup.c) waits for the key (token-timeout) and asks
  # for the "security token PIN". A drop-in: the unit itself comes from
  # systemd-cryptsetup-generator, and a whole unit file would replace it.
  boot.initrd.systemd.services."systemd-cryptsetup@cryptroot" = {
    overrideStrategy = "asDropin";
    environment.SYSTEMD_CRYPTSETUP_USE_TOKEN_MODULE = "0";
  };

  # systemd-cryptsetup logs "please plug it in" only to the console, which
  # the splash hides; this puts it on the splash while the disk is still
  # locked and no Yubico device (USB vendor 1050) is present. The touch
  # prompt systemd-cryptsetup sends to the splash itself.
  boot.initrd.systemd.services.yubikey-hint = {
    description = "Ask for the YubiKey on the splash while the disk waits for it";
    unitConfig.DefaultDependencies = false;
    wantedBy = [ "cryptsetup.target" ];
    after = [ "plymouth-start.service" ];
    conflicts = [ "initrd-switch-root.target" ];
    before = [ "initrd-switch-root.target" ];
    script = ''
      yubikey_present() {
        local f
        for f in /sys/bus/usb/devices/*/idVendor; do
          [ "$(< "$f")" = 1050 ] 2>/dev/null && return 0
        done
        return 1
      }
      # The TPM unlocks ~3 s after this starts when it can; give it twice
      # that before deciding the YubiKey is being waited for.
      sleep 6
      shown=
      end=$((SECONDS + ${toString tokenTimeout}))
      while [ ! -e /dev/mapper/cryptroot ] && [ "$SECONDS" -lt "$end" ]; do
        if yubikey_present; then
          if [ -n "$shown" ]; then
            plymouth display-message --text="" || true
            shown=
          fi
        elif [ -z "$shown" ]; then
          plymouth display-message --text="Plug in the YubiKey to unlock (a port on the PC itself, not the hub)" || true
          shown=1
        fi
        sleep 1
      done
      if [ -n "$shown" ]; then
        plymouth display-message --text="" || true
      fi
    '';
  };
}
