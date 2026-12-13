#!/usr/bin/env bash
# (Re)installs Windows 11 Pro on meloetta's 1 TB drive (NE-1TB) from NixOS,
# erasing it, from a Windows 11 ISO. Windows Setup itself kept failing on
# this machine (it wants to put boot files on the NixOS drive's ESP), so this
# partitions the drive and applies the image with wimlib instead; only the
# boot files are left to Windows (README.md, "Reinstalling"). Touches no
# other disk: the target is named by model and serial, and checked before
# anything is written.
#
#   sudo bash install-from-nixos.sh /path/to/Win11.iso
#
# (The ISO may sit on the Ventoy stick: mount its exFAT partition first.)
set -euo pipefail
PATH=/run/current-system/sw/bin:$PATH
if ! command -v wimapply >/dev/null; then
  exec nix shell nixpkgs#wimlib --command bash "$0" "$@"
fi

disk=/dev/disk/by-id/nvme-NE-1TB_2280_0049527440349
edition='Windows 11 Pro'
iso=${1:?usage: sudo bash install-from-nixos.sh /path/to/Win11.iso}
work=/run/install-windows

refuse() { echo "REFUSING: $*"; exit 1; }

[ "$(id -u)" -eq 0 ] || refuse "run it with sudo"
[ -f "$iso" ] || refuse "no ISO at $iso"
dev=$(readlink -f "$disk")
model=$(lsblk -dno MODEL "$dev" | xargs)
gb=$(($(lsblk -dbno SIZE "$dev") / 1000000000))
echo "Target: $dev ($model, $gb GB)"
[ "$model" = "NE-1TB 2280" ] || refuse "$dev is '$model', not the NE-1TB"
[ "$gb" -lt 1100 ] || refuse "$dev is $gb GB, too big to be the 1 TB drive"
lsblk -no MOUNTPOINTS "$dev" | grep -q . && refuse "something on $dev is mounted"

mkdir -p "$work"
cleanup() { umount "$work" 2>/dev/null || true; rmdir "$work" 2>/dev/null || true; }
trap cleanup EXIT
mount -o loop,ro "$iso" "$work"
wim=$work/sources/install.wim
index=
count=$(wiminfo "$wim" | sed -n 's/^Image Count: *//p')
for i in $(seq "$count"); do
  name=$(wiminfo "$wim" "$i" | sed -n 's/^Name: *//p')
  [ "$name" = "$edition" ] && index=$i && break
done
[ -n "$index" ] || refuse "no '$edition' image in $iso"
echo "Source: $iso, image $index ($edition)"

echo "== Partitioning $dev (erases it)"
for p in $(lsblk -lnpo NAME "$dev" | tac); do wipefs -a -q "$p"; done
sfdisk -q --wipe always "$dev" <<SFDISK
label: gpt
size=512MiB, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="EFI system partition"
size=16MiB, type=E3C9E316-0B5C-4DB8-817D-F92DF00215AE, name="Microsoft reserved partition"
type=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7, name="Basic data partition"
SFDISK
udevadm settle
for n in 1 3; do
  for _ in $(seq 20); do [ -e "$disk-part$n" ] && break; sleep 0.5; done
  [ -e "$disk-part$n" ] || refuse "$disk-part$n didn't appear"
done

echo "== Formatting"
mkfs.fat -F 32 -n SYSTEM "$disk-part1" >/dev/null
mkntfs -Q -L Windows "$disk-part3" >/dev/null

# "Ignoring extended attributes" is expected: only wimlib on Windows writes
# them, and Windows runs fine without (DISM skips them too, unless /EA).
echo "== Copying Windows (several minutes)"
wimapply "$wim" "$index" "$disk-part3"

echo
lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL "$dev"
echo
echo "DONE: $edition is on the 1 TB drive. Next: its boot files (README.md, Reinstalling)."
