#!/usr/bin/env bash
# Runs an app in its own transient systemd user service, named the way
# Plasma names its own launches (app-<program>@<random>.service), so per-app
# drop-ins apply however it was started; meloetta's Firefox memory cap
# (configuration.nix) is the reason. vicinae's launch prefix on meloetta
# (./plasma.nix): `app-unit <command> [args…]`.
# Tests: packages/tests/app-unit.test.sh
set -euo pipefail

if [ $# -eq 0 ]; then
  echo "usage: app-unit <command> [args…]" >&2
  exit 2
fi

name=$(systemd-escape -- "$(basename -- "$1")")
id=$(tr -d - </proc/sys/kernel/random/uuid)

# The new window takes focus only with the launcher's activation token.
pass=()
for var in XDG_ACTIVATION_TOKEN DESKTOP_STARTUP_ID; do
  if [ -n "${!var:-}" ]; then
    pass+=("--setenv=$var")
  fi
done

exec systemd-run --user --quiet --collect --unit="app-$name@$id.service" "${pass[@]}" -- "$@"
