#!/usr/bin/env bash
# Fuzzes what Lookups/ reads from strangers (docs/adr/0047): scripts/fuzz.sh [seconds] [input to try again].
# Linux only. What it finds is left in Fuzz/.build/findings.
set -euo pipefail
cd "$(dirname "$0")/../Fuzz"
swift build --sanitize fuzzer --sanitize address
mkdir -p .build/corpus .build/findings
python3 seeds.py .build/corpus
# Leaks: the system's regular expressions keep caches the checker can't see. The memory limit counts AddressSanitizer's own.
limits=(-timeout=10 -rss_limit_mb=3072 -max_len=70000 -dict=dictionary.txt -artifact_prefix=.build/findings/)
export SWIFT_BACKTRACE=enable=no ASAN_OPTIONS=detect_leaks=0
if [ $# -gt 1 ]; then exec .build/debug/FuzzLookups "${limits[@]}" "$2"; fi
exec .build/debug/FuzzLookups "${limits[@]}" -max_total_time="${1:-60}" -print_final_stats=1 .build/corpus
