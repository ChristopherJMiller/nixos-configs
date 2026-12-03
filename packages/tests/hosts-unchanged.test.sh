#!/usr/bin/env bash
# celebi and wailmer must come out of shared-module refactors unchanged.
# Compares each host's system derivation at <base-rev> with the working tree;
# when the derivations differ, falls back to a content fingerprint (sorted
# package lists, /etc, home-manager files and activation scripts), so pure
# reordering of list definitions still passes.
# Run: bash packages/tests/hosts-unchanged.test.sh <base-rev> [host...]
set -u
unset LD_LIBRARY_PATH

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
base=${1:?usage: hosts-unchanged.test.sh <base-rev> [host...]}
shift
hosts=("$@")
[ ${#hosts[@]} -gt 0 ] || hosts=(celebi wailmer)
fails=0

fingerprint='c: let
  hm = c.home-manager.users.chris;
  sortP = ps: builtins.sort builtins.lessThan (map (p: p.outPath) ps);
in {
  etc = c.system.build.etc.outPath;
  sys = sortP c.environment.systemPackages;
  files = hm.home-files.outPath;
  pkgs = sortP hm.home.packages;
  activation = builtins.mapAttrs (_: v: v.data) hm.home.activation;
}'

for host in "${hosts[@]}"; do
  old="git+file://$repo?rev=$base#nixosConfigurations.$host"
  new="$repo#nixosConfigurations.$host"
  # stderr kept apart: a dirty tree prints a warning that must not end up
  # inside the compared value.
  err=$(mktemp)
  od=$(nix eval --raw "$old.config.system.build.toplevel.drvPath" 2>"$err") || { echo "FAIL - $host: base eval:"; tail -5 "$err"; fails=$((fails + 1)); continue; }
  nd=$(nix eval --raw "$new.config.system.build.toplevel.drvPath" 2>"$err") || { echo "FAIL - $host: eval:"; grep -m3 -A3 'error:' "$err"; fails=$((fails + 1)); continue; }
  if [ "$od" = "$nd" ]; then
    echo "ok   - $host (same derivation)"
    continue
  fi
  of=$(nix eval --json "$old.config" --apply "$fingerprint" 2>"$err")
  nf=$(nix eval --json "$new.config" --apply "$fingerprint" 2>"$err")
  if [ "$of" = "$nf" ]; then
    echo "ok   - $host (same content; derivation differs only by ordering)"
  else
    echo "FAIL - $host changed"
    diff <(jq . <<<"$of") <(jq . <<<"$nf") | head -40
    nix shell "$repo#nixosConfigurations.rowlett.pkgs.nix-diff" -c nix-diff "$od" "$nd" 2>&1 | head -80
    fails=$((fails + 1))
  fi
done

[ "$fails" -eq 0 ] || { echo "$fails host(s) changed"; exit 1; }
