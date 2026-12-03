#!/usr/bin/env bash
# Evaluation checks for the rowlett Miku desktop work
# (docs/superpowers/specs/2026-12-02-rowlett-miku-desktop-design.md).
# Run: bash packages/tests/rowlett-miku.test.sh
set -u
unset LD_LIBRARY_PATH

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
fails=0

check() { # check <description> <expected> <actual>
  if [ "$2" = "$3" ]; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    echo "       expected: $2"
    echo "       actual:   $3"
    fails=$((fails + 1))
  fi
}

# ev <attr path> [nix eval args...] — raw value, or "ERR: <last error line>".
_eval() { # _eval <raw|json> <attr path> [nix eval args...]
  local out err
  err=$(mktemp)
  # stderr kept apart: a dirty tree prints a warning on every eval.
  out=$(nix eval "--$1" "$repo#$2" "${@:3}" 2>"$err") || out="ERR: $(grep -m1 'error:' "$err" || tail -1 "$err")"
  rm -f "$err"
  printf '%s' "$out"
}
ev() { _eval raw "$@"; }
# evj <attr path> [nix eval args...] — JSON value.
evj() { _eval json "$@"; }

cel=nixosConfigurations.celebi.config.home-manager.users.chris
row=nixosConfigurations.rowlett.config.home-manager.users.chris

# --- LBP2 -----------------------------------------------------------------
check "lbp2 iso on rowlett is celebi's" \
  "$(ev $cel.programs.ps3.games.lbp2.disc.iso.outPath)" \
  "$(ev $row.programs.ps3.games.lbp2.disc.iso.outPath)"
check "ps3 enabled on rowlett" true "$(ev $row.programs.ps3.enable --apply builtins.toJSON)"

[ "$fails" -eq 0 ] || { echo "$fails check(s) failed"; exit 1; }
