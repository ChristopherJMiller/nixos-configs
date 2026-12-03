#!/usr/bin/env bash
# hosts/rowlett/app-unit.sh (vicinae's launch prefix on rowlett): each app
# must land in its own app-<name>@<random>.service, the way Plasma names its
# launches, so per-app drop-ins (the Firefox memory cap) apply. A fake
# systemd-run on PATH records its arguments.
# Run: bash packages/tests/app-unit.test.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
script="$here/../../hosts/rowlett/app-unit.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fails=0

cat >"$tmp/systemd-run" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" >"$ARGS"
EOF
chmod +x "$tmp/systemd-run"

ok() { echo "ok   - $1"; }
fail() {
  echo "FAIL - $1"
  echo "       args: $(tr '\n' ' ' <"$tmp/args" 2>/dev/null)"
  fails=$((fails + 1))
}
# launch [env…] -- <command…>: runs the script, leaves systemd-run's args in $tmp/args.
launch() {
  local envs=()
  while [ "$1" != -- ]; do envs+=("$1"); shift; done
  shift
  rm -f "$tmp/args"
  env -u XDG_ACTIVATION_TOKEN -u DESKTOP_STARTUP_ID "${envs[@]}" ARGS="$tmp/args" PATH="$tmp:$PATH" \
    bash "$script" "$@"
}

launch -- firefox --name firefox https://example.org
if grep -qx -- '--user' "$tmp/args" && grep -qxE -- '--unit=app-firefox@[0-9a-f]{32}\.service' "$tmp/args" &&
  [ "$(sed -n '/^--$/,$p' "$tmp/args" | tr '\n' ' ')" = "-- firefox --name firefox https://example.org " ]; then
  ok "firefox gets app-firefox@<random>.service with its arguments intact"
else fail "firefox gets app-firefox@<random>.service with its arguments intact"; fi

launch -- /nix/store/abc-firefox-150/bin/firefox
if grep -qxE -- '--unit=app-firefox@[0-9a-f]{32}\.service' "$tmp/args"; then
  ok "a full path is named by its program"
else fail "a full path is named by its program"; fi

launch -- firefox
first=$(grep -- '--unit=' "$tmp/args")
launch -- firefox
if [ "$first" != "$(grep -- '--unit=' "$tmp/args")" ]; then
  ok "each launch gets its own unit"
else fail "each launch gets its own unit"; fi

launch XDG_ACTIVATION_TOKEN=tok -- kitty
if grep -qx -- '--setenv=XDG_ACTIVATION_TOKEN' "$tmp/args"; then
  ok "the Wayland activation token is passed on (window gets focus)"
else fail "the Wayland activation token is passed on (window gets focus)"; fi

launch -- kitty
if ! grep -q -- '--setenv=' "$tmp/args"; then
  ok "nothing passed on when unset"
else fail "nothing passed on when unset"; fi

if ! ARGS="$tmp/args" PATH="$tmp:$PATH" bash "$script" 2>/dev/null; then
  ok "no command is an error"
else fail "no command is an error"; fi

[ "$fails" -eq 0 ] || { echo "$fails case(s) failed"; exit 1; }
