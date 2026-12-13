#!/usr/bin/env bash
# Prints the BootNum (4 hex digits) of the firmware boot entry labelled
# exactly $1 (default "Windows Boot Manager") in efibootmgr's listing. Its
# answer becomes BootNext or the head of BootOrder, so anything but exactly
# one such entry fails (exit 1, nothing on stdout, the reason on stderr).
# Tests (rowlett's copy, which has no argument):
# packages/tests/windows-boot-entry.test.sh
set -euo pipefail

label=${1:-Windows Boot Manager}
listing=$(efibootmgr) || {
  echo "find-entry: efibootmgr failed" >&2
  exit 1
}

# e.g. "Boot0001* Windows Boot Manager<TAB>HD(1,GPT,…)/\EFI\…": `*` marks an
# active entry; the label ends at a tab, the end of the line, or spaces
# before a device path (older efibootmgr output).
re="^Boot([0-9A-Fa-f]{4})\*? ${label}("$'\t'"| *\$|[[:space:]]+[A-Z]+\()"

nums=()
while IFS= read -r line; do
  if [[ $line =~ $re ]]; then
    nums+=("${BASH_REMATCH[1]}")
  fi
done <<<"$listing"

case ${#nums[@]} in
  1) echo "${nums[0]}" ;;
  0)
    echo "find-entry: no \"$label\" firmware entry" >&2
    exit 1
    ;;
  *)
    echo "find-entry: ambiguous: several \"$label\" entries: ${nums[*]}" >&2
    exit 1
    ;;
esac
