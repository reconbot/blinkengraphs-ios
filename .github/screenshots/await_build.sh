#!/usr/bin/env bash
# Waits on this run's build job.
# Usage: await_build.sh started            until it has a machine
#        await_build.sh <artifact> <dir>   until it has uploaded <artifact>, unpacked into <dir>
set -euo pipefail

run="repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
# "queued", "in_progress", or how it ended. An API error reads as queued: ask again.
build() { gh api "$run/jobs?per_page=100" --jq '.jobs[] | select(.name == "build") | .conclusion // .status' || echo queued; }

while true; do
  state=$(build)
  case "$state" in
    failure | cancelled | timed_out | skipped) echo "::error::The build job ended in $state"; exit 1 ;;
  esac
  if [ "$1" = started ]; then
    case "$state" in in_progress | success) exit 0 ;; esac
  else
    id=$(gh api "$run/artifacts?name=$1" --jq '.artifacts[0].id // empty') || id=
    [ -n "$id" ] && break
  fi
  sleep 5
done
mkdir -p "$2"
gh api "repos/$GITHUB_REPOSITORY/actions/artifacts/$id/zip" > "$2/artifact.zip"
unzip -qo "$2/artifact.zip" -d "$2"
tar -xf "$2/$1.tar" -C "$2"
echo "::notice::$(date +%T) unpacked $1"
