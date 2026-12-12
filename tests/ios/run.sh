#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
build=$(mktemp -d "${TMPDIR:-/tmp}/autoplay.XXXXXXXX")
app="$build/BoardSmoke.app"
mkdir "$app"
cp tests/ios/Info.plist "$app/Info.plist"
xcrun --sdk iphonesimulator clang++ -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target "$(uname -m)-apple-ios15.0-simulator" -fobjc-arc -std=c++17 -I. \
  -framework Foundation -framework UIKit -framework CoreGraphics -framework QuartzCore \
  AutoPlay/*.mm tests/ios/board-smoke.mm -o "$app/BoardSmoke"
codesign --force --sign - "$app"

# Use a dedicated test device, independent of any currently booted simulator.
runtime=$(xcrun simctl list runtimes available --json | python3 -c '
import json,sys
r = [x["identifier"] for x in json.load(sys.stdin)["runtimes"] if ".iOS-" in x["identifier"] and x.get("isAvailable", True)]
print(next((i for i in reversed(r) if ".iOS-18-" in i),r[-1]))')
udid=$(xcrun simctl create "Auto Play checks" "com.apple.CoreSimulator.SimDeviceType.iPhone-16" "$runtime")
trap 'xcrun simctl shutdown "$udid" || true; xcrun simctl delete "$udid" || true' EXIT
echo "Booting $runtime"
xcrun simctl bootstatus "$udid" -b > "$build/boot.log" || { tail -30 "$build/boot.log"; exit 1; }
xcrun simctl install "$udid" "$app"
data=$(xcrun simctl get_app_container "$udid" dev.chess.BoardSmoke data)
log="$build/board.log"
xcrun simctl launch --stderr="$log" "$udid" dev.chess.BoardSmoke
for i in {1..120}; do
    if [[ -f "$data/Documents/result" ]]; then break; fi
    sleep 1
done
if [[ -f "$log" ]]; then tail -100 "$log"; fi
output="${RUNNER_TEMP:-$build}/autoplay-ui"
mkdir -p "$output"
find "$data/Documents" -name 'controls-*.png' -exec cp '{}' "$output/" ';'
echo "Rendered panels saved in $output"
if [[ ! -s "$data/Documents/result" ]]; then
    echo "The simulator did not report a result"
    if [[ -s "$data/Documents/failures" ]]; then cat "$data/Documents/failures"; fi
    exit 1
fi
cat "$data/Documents/result"
echo
grep -Fxq PASS "$data/Documents/result"
