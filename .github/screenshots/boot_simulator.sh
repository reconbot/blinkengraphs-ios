#!/usr/bin/env bash
# Boots the newest simulator of a kind, and puts its UDID in $GITHUB_ENV.
# Usage: boot_simulator.sh <iOS|tvOS> <regex of device names> [file of launchd jobs to keep off]
set -euo pipefail

udid=$(xcrun simctl list devices available -j \
  | jq -r --arg os "$1" --arg name "$2" '[.devices | to_entries[] | select(.key | test("\\." + $os + "-"))
            # Newest runtime by version: `last` in key order picked 26.2 over 26.5.
            | (.key | capture($os + "-(?<a>[0-9]+)-(?<b>[0-9]+)") | [(.a|tonumber), (.b|tonumber)]) as $v
            | .value[] | select(.name | test($name)) | {v: $v, udid}]
            | sort_by(.v) | last | .udid')
echo "UDID=$udid" >> "$GITHUB_ENV"
xcrun simctl list devices | grep "$udid"

quiet=()
if [ -n "${3:-}" ]; then
  while IFS= read -r label; do
    label="${label%%#*}"; label="${label//[[:space:]]/}"
    [ -n "$label" ] && quiet+=("--disabledJob=$label")
  done < "$3"
fi
# Bounded: with the first-boot jobs off, a boot on the iOS 26.5 runtime once never finished.
# macOS has no `timeout`; perl's alarm ends bootstatus after the limit.
bounded() { perl -e 'alarm shift; exec @ARGV' "$@"; }
# ${quiet[@]+...}: macOS's bash 3.2 calls an empty array unbound.
xcrun simctl boot "$udid" ${quiet[@]+"${quiet[@]}"} || true
if ! bounded 240 xcrun simctl bootstatus "$udid" -b > bootstatus.log 2>&1; then
  echo "::warning::The boot didn't finish in 4 min; booting again with every job. It was waiting on: $(grep -v '^$' bootstatus.log | tail -3 | tr '\n' ' ')"
  xcrun simctl shutdown "$udid" || true
  xcrun simctl boot "$udid"
  bounded 480 xcrun simctl bootstatus "$udid" -b >/dev/null
fi
echo "::notice::$(date +%T) booted"
