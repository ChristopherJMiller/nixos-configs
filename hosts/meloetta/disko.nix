# meloetta's NixOS disk: the 2 TB XG7000. The 1 TB NE-1TB is Windows' own and
# deliberately absent here, so disko (nixos-anywhere, or a manual
# `disko --mode destroy,format,mount`) never touches it. Windows has its own
# ESP on that drive, so Windows and its updates never write to NixOS's ESP
# (installed from NixOS: ./windows/README.md, "Reinstalling").
#
#   p1  ESP, 2 GB, vfat → /boot. Room for ~15 lanzaboote UKIs (signed
#       kernel + initrd images, ~50–100 MB each) once Secure Boot is on.
#   p2  LUKS2 "cryptroot" → btrfs. Unlocked by the TPM in the systemd initrd
#       (tpm2-device=auto; enrolled with systemd-cryptenroll after install),
#       with a recovery passphrase as the fallback key. The passphrase file
#       below is only read while formatting (nixos-anywhere
#       --disk-encryption-keys); it never enters the store or the config.
#
# Learnt from rowlett:
#  - @vms holds devbox's disk images. They get NOCOW (configuration.nix,
#    tmpfiles `h … +C`): images on a CoW filesystem fragment badly, and the
#    attribute only applies to files created after it is set.
#  - Swap is a small swapfile behind zram (configuration.nix), not a 34 GB
#    partition: on rowlett earlyoom never fired before the desktop froze, and
#    the host paged devbox's RAM to disk. Being inside LUKS, it's encrypted.
#  - @home is snapshotted by snapper; @nix, @log, @vms and @swap never are.
#    Steam, rootless docker and ~/.cache become nested subvolumes
#    (configuration.nix), which keeps them out of @home's snapshots.
#
# By-id path: survives the nvme0/nvme1 numbering swapping between boots.
let
  # compress=zstd:1: cheap on a 9800X3D, ~40 % off the Nix store; btrfs skips
  # data that doesn't compress (game assets, video) on its own.
  btrfsOpts = [
    "compress=zstd:1"
    "noatime"
  ];
in
{
  disko.devices.disk.main = {
    type = "disk";
    device = "/dev/disk/by-id/nvme-XG7000-2TB_2280_9W61014530638";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "2G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            # Not world-readable: systemd-boot's random seed lives here.
            mountOptions = [ "umask=0077" ];
          };
        };
        luks = {
          size = "100%";
          content = {
            type = "luks";
            name = "cryptroot";
            passwordFile = "/tmp/disk.key";
            settings = {
              # TRIM through LUKS (leaks which blocks are free; fine here).
              allowDiscards = true;
              # Skip dm-crypt's workqueues: lower latency on NVMe.
              bypassWorkqueues = true;
              # Unlock order (systemd-cryptsetup drops each method as it
              # fails): TPM, silent; then the YubiKey (FIDO2: PIN, then touch
              # once it blinks; only seen in a port on the PC itself, not the
              # desk hub); then the recovery passphrase. Prompts, waiting
              # and retries: ./disk-unlock.nix.
              crypttabExtraOpts = [
                "tpm2-device=auto"
                "fido2-device=auto"
              ];
            };
            content = {
              type = "btrfs";
              extraArgs = [
                "-L"
                "nixos"
                "-f"
              ];
              subvolumes = {
                "@root" = {
                  mountpoint = "/";
                  mountOptions = btrfsOpts;
                };
                "@home" = {
                  mountpoint = "/home";
                  mountOptions = btrfsOpts;
                };
                "@nix" = {
                  mountpoint = "/nix";
                  mountOptions = btrfsOpts;
                };
                "@log" = {
                  mountpoint = "/var/log";
                  mountOptions = btrfsOpts;
                };
                "@vms" = {
                  mountpoint = "/var/lib/microvms";
                  mountOptions = btrfsOpts;
                };
                "@swap" = {
                  mountpoint = "/swap";
                  mountOptions = [ "noatime" ];
                  swap.swapfile.size = "8G";
                };
              };
            };
          };
        };
      };
    };
  };
}
