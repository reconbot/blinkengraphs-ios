#!/usr/bin/env bash
# Fails if a picture is missing: one the app says it draws (its expected*.txt, written by
# App/Sources/ScreenshotRun.swift), or one the index shows.
# Usage: check_screenshots.sh <directory>
set -euo pipefail

cd "$1"
missing=$({ cat expected*.txt; grep -o 'src="[^"]*"' index.md | cut -d'"' -f2; } | sort -u \
  | while read -r name; do [ -s "$name" ] || echo "$name"; done)
if [ -n "$missing" ]; then
  echo "::error::Missing screenshots: $(tr '\n' ' ' <<< "$missing")"
  exit 1
fi
echo "All $(cat expected*.txt | sort -u | wc -l) screenshots the app draws are here, and every one the index shows"
