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

# --- Per-host accent --------------------------------------------------------
dev=nixosConfigurations.rowlett.config.microvm.vms.devbox.config.config
check "celebi accent" mauve "$(ev nixosConfigurations.celebi.config.fleet.theme.accent)"
check "wailmer accent" mauve "$(ev nixosConfigurations.wailmer.config.fleet.theme.accent)"
check "rowlett accent" teal "$(ev nixosConfigurations.rowlett.config.fleet.theme.accent)"
check "devbox accent" green "$(ev $dev.fleet.theme.accent)"
check "rowlett kitty tab" "#8bd5ca" "$(ev $row.programs.kitty.settings.active_tab_foreground)"
check "devbox kitty tab" "#a6da95" "$(ev $dev.home-manager.users.dev.programs.kitty.settings.active_tab_foreground)"
check "celebi kitty tab" "#c6a0f6" "$(ev $cel.programs.kitty.settings.active_tab_foreground)"
check "rowlett fzf prompt" "#8bd5ca" "$(ev $row.programs.fzf.colors.prompt)"
check "rowlett delta file-style" "bold #8bd5ca" "$(ev $row.programs.delta.options.file-style)"
p10k=$(ev "$row.home.file.\".p10k.zsh\".text")
check "rowlett prompt is teal, not mauve" yes \
  "$(grep -q '#8bd5ca' <<<"$p10k" && ! grep -q '#c6a0f6' <<<"$p10k" && echo yes)"
check "rowlett thunderbird theme" yes \
  "$(evj $row.programs.thunderbird.profiles --apply 'ps: builtins.concatMap (p: map (e: e.name) p.extensions) (builtins.attrValues ps)' \
    | grep -q 'thunderbird-catppuccin-macchiato-teal' && echo yes)"
# built: the accent lives in the theme's sed script output.
obsDrv=$(ev $row.programs.obsidian.vaults.ObsidianVault.settings.themes --apply 'ts: (builtins.head ts).pkg.drvPath')
obsOut=$(nix build --no-link --print-out-paths "$obsDrv^out" 2>/dev/null)
check "rowlett obsidian default accent is teal" yes \
  "$(grep -q '^\.ctp-accent-teal,$' "$obsOut/theme.css" 2>/dev/null && echo yes)"

# --- Shared desktop, system side ---------------------------------------------
check "celebi login background is its wallpaper" yes \
  "$(ev nixosConfigurations.celebi.config.fleet.desktop.loginBackground --apply 'p: if p == null then "null" else baseNameOf p' | grep -q 'wallpaper.png' && echo yes)"
check "celebi sddm theme" catppuccin-macchiato-mauve "$(ev nixosConfigurations.celebi.config.services.displayManager.sddm.theme)"

[ "$fails" -eq 0 ] || { echo "$fails check(s) failed"; exit 1; }
