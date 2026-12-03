#!/usr/bin/env bash
# hosts/rowlett/windows-boot/find-entry.sh against efibootmgr listings: a fake
# efibootmgr on PATH prints each fixture. The lookup must name exactly one
# "Windows Boot Manager" entry or fail, since its answer becomes BootNext.
# Run: bash packages/tests/windows-boot-entry.test.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/../../hosts/rowlett/windows-boot/find-entry.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0
tab=$'\t'

cat >"$tmp/efibootmgr" <<'EOF'
#!/bin/sh
[ -e "$FIXTURE.fail" ] && { echo "EFI variables are not supported on this system." >&2; exit 2; }
cat "$FIXTURE"
EOF
chmod +x "$tmp/efibootmgr"

# case <description> <expected exit> <expected stdout> <stderr must contain> <fixture>
case_() {
  local desc=$1 want_code=$2 want_out=$3 want_err=$4 fixture=$5 out err code
  printf '%s\n' "$fixture" >"$tmp/fixture"
  out=$(FIXTURE="$tmp/fixture" PATH="$tmp:$PATH" bash "$script" 2>"$tmp/err")
  code=$?
  err=$(cat "$tmp/err")
  if [ "$code" = "$want_code" ] && [ "$out" = "$want_out" ] && { [ -z "$want_err" ] || grep -qF -- "$want_err" <<<"$err"; }; then
    echo "ok   - $desc"
  else
    echo "FAIL - $desc"
    echo "       want: exit $want_code, out '$want_out', err ~ '$want_err'"
    echo "       got:  exit $code, out '$out', err '$err'"
    fails=$((fails + 1))
  fi
}

header="BootCurrent: 0006
Timeout: 1 seconds
BootOrder: 0006,0002,0000,0001"

# rowlett's own listing (device paths shortened).
case_ "rowlett's entries → 0001" 0 0001 "" "$header
Boot0000* Rowlett${tab}HD(1,GPT,529e18b4-d8a3-4d84-9494-bd9fe6d00dfc,0x800,0x200000)/\\VMLINUZ-LINUX7200
Boot0001* Windows Boot Manager${tab}HD(1,GPT,529e18b4-d8a3-4d84-9494-bd9fe6d00dfc,0x800,0x200000)/\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI57494e44
Boot0002* Linux Boot Manager${tab}HD(1,GPT,bcd5f8b2-3db5-064e-8a0f-c85cb445de52,0x1000,0x100000)/\\EFI\\SYSTEMD\\SYSTEMD-BOOTX64.EFI
Boot0006* UEFI OS${tab}HD(1,GPT,bcd5f8b2-3db5-064e-8a0f-c85cb445de52,0x1000,0x100000)/\\EFI\\BOOT\\BOOTX64.EFI0000424f"

case_ "inactive entry still counts → 0003" 0 0003 "" "$header
Boot0002* Linux Boot Manager${tab}HD(1,GPT,x)/\\EFI\\SYSTEMD\\SYSTEMD-BOOTX64.EFI
Boot0003 Windows Boot Manager${tab}HD(1,GPT,y)/\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI"

case_ "label without a device path → 000A" 0 000A "" "$header
Boot000A* Windows Boot Manager"

case_ "no Windows entry fails" 1 "" 'no "Windows Boot Manager"' "$header
Boot0002* Linux Boot Manager${tab}HD(1,GPT,x)/\\EFI\\SYSTEMD\\SYSTEMD-BOOTX64.EFI"

case_ "two Windows entries fail" 1 "" ambiguous "$header
Boot0001* Windows Boot Manager${tab}HD(1,GPT,x)/\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI
Boot0004* Windows Boot Manager${tab}HD(2,GPT,y)/\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI"

case_ "a different label fails (exact match only)" 1 "" 'no "Windows Boot Manager"' "$header
Boot0005* Windows Boot Manager (old)${tab}HD(1,GPT,x)/\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI"

# efibootmgr itself failing must not produce a number.
touch "$tmp/fixture.fail"
case_ "efibootmgr failure fails" 1 "" "EFI variables" "$header"
rm -f "$tmp/fixture.fail"

[ "$fails" -eq 0 ] || { echo "$fails case(s) failed"; exit 1; }
