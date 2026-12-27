#!/usr/bin/env bash
# Runs the app's sockets on macOS against hostile servers on loopback.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../../.." && pwd)
dir=$(mktemp -d); mkdir -p "$dir/Sources/Hostile"
cp "$here/main.swift" "$dir/Sources/Hostile/"
cp "$root/App/Sources/BoundedFetch.swift" "$dir/Sources/Hostile/"
for f in LookupSockets ServiceSockets; do sed 's/#if os(iOS)/#if os(macOS)/' "$root/App/Sources/$f.swift" > "$dir/Sources/Hostile/$f.swift"; done
kit=$(awk '/exactVersion:/ { print $2; exit }' "$root/project.yml")
cat > "$dir/Package.swift" <<P
// swift-tools-version:6.0
import PackageDescription
let package = Package(name: "Hostile", platforms: [.macOS(.v15)],
    dependencies: [.package(path: "$root/Lookups"), .package(url: "https://github.com/reconbot/blinkengraphs-kit", exact: "$kit")],
    targets: [.executableTarget(name: "Hostile", dependencies: ["Lookups", .product(name: "BlinkengraphsCore", package: "blinkengraphs-kit"), .product(name: "BlinkengraphsNet", package: "blinkengraphs-kit")],
        swiftSettings: [.swiftLanguageMode(.v6)])])
P
swift build --package-path "$dir" 2>&1 | tail -30
for i in 2 3 4 5 6 7; do sudo ifconfig lo0 alias "127.0.0.$i" up; done
bin="$(swift build --package-path "$dir" --show-bin-path)/Hostile"
failed=0
for part in names /ok /endless /drip /headers /line /chunk /length /loop /bomb 2 3 4 5 6 7; do
  sudo python3 "$here/servers.py" & sleep 1
  "$bin" "$part" || failed=1
  sudo pkill -f "$here/servers.py" || true; wait || true
done
swiftc -swift-version 5 "$here/try.swift" -o "$dir/try"
for how in bytes cancel invalidate both data; do for path in /headers /line; do
  sudo python3 "$here/servers.py" & sleep 1
  echo "== try $how $path"; "$dir/try" $how $path || true
  sudo pkill -f "$here/servers.py" || true; wait || true
done; done
exit $failed
