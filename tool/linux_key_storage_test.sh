#!/usr/bin/env bash
# Runs the key storage integration test on a Linux machine without a desktop:
# a virtual display and an unlocked, throwaway GNOME keyring on a private bus.
# Run from packages/data_x_flutter/example.
set -euo pipefail

home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
export XDG_DATA_HOME="$home/data" XDG_RUNTIME_DIR="$home/run"
mkdir -p "$XDG_DATA_HOME"
mkdir -m 700 "$XDG_RUNTIME_DIR"

dbus-run-session -- bash -euo pipefail -c '
  printf "test\n" | gnome-keyring-daemon --unlock --components=secrets >/dev/null
  xvfb-run -a flutter test integration_test/key_storage_test.dart -d linux
'
