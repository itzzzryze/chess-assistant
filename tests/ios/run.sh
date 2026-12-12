#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
font_dir=Menu/fonts
if [[ -f Menu/local-fonts/tahoma.ttf ]]; then font_dir=Menu/local-fonts; fi
font_dir=${MENU_FONT_DIR:-$font_dir}
build=$(mktemp -d "${TMPDIR:-/tmp}/autoplay.XXXXXXXX")
app="$build/BoardSmoke.app"
mkdir "$app"
cp tests/ios/Info.plist "$app/Info.plist"
# Use a dedicated test device, independent of any currently booted simulator.
runtime=$(xcrun simctl list runtimes available --json | python3 -c '
import json,sys
r = [x["identifier"] for x in json.load(sys.stdin)["runtimes"] if ".iOS-" in x["identifier"] and x.get("isAvailable", True)]
print(next((i for i in reversed(r) if ".iOS-18-" in i),r[-1]))')
udid=$(xcrun simctl create "Auto Play checks" "com.apple.CoreSimulator.SimDeviceType.iPhone-16" "$runtime")
trap 'xcrun simctl shutdown "$udid" || true; xcrun simctl delete "$udid" || true' EXIT
echo "Booting $runtime"
xcrun simctl boot "$udid"

export sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
export target="$(uname -m)-apple-ios15.0-simulator"
extra=(-DCH_ENGINE_TEST=0)
if [[ ${1:-} == --engines ]]; then
    model=${MAIA_PACKAGE:?Set MAIA_PACKAGE to the verified Maia .mlpackage}
    if [[ $(uname -m) == arm64 ]]; then
        export simd="-DUSE_POPCNT -DUSE_NEON=8"
    else
        export simd="-DUSE_SSE2"
    fi
    export objects="$build/stockfish"
    mkdir "$objects"
    (
        cd sf/src
        echo '37f18f62d772f3107e1d6aaca3898c130c3c86f2ab63e6555fbbca20635a899d  nn-37f18f62d772.nnue
c288c895ea924429ea9092e3f36b2b3c1f00f2a3a4c759ff7e57e79e3b43e4a7  nn-c288c895ea92.nnue' | shasum -a 256 -c
        find . -name '*.cpp' ! -path './universal/*' ! -name main.cpp -print0 |
            xargs -0 -P"${JOBS:-3}" -n1 bash -c '
                set -eu
                name=$(echo "${1#./}" | tr / _)
                xcrun --sdk iphonesimulator clang++ -isysroot "$sdk" -target "$target" -I. -w -O2 \
                    -std=c++17 -DNDEBUG -fno-exceptions -DUSE_PTHREADS -DIS_64BIT $simd \
                    -c "$1" -o "$objects/$name.o"
            ' _
    )
    xcrun libtool -static -o "$build/libsf.a" "$objects"/*.o
    extra=(-DCH_ENGINE_TEST=1 -DNDEBUG -DUSE_PTHREADS -DIS_64BIT $simd -O2
        -framework CoreML engine.mm StockfishBridge.cpp maia.mm tests/ios/engine-game.mm "$build/libsf.a"
        -Wl,-sectcreate,__TEXT,__maia_mfst,"$model/Manifest.json"
        -Wl,-sectcreate,__TEXT,__maia_model,"$model/Data/com.apple.CoreML/model.mlmodel"
        -Wl,-sectcreate,__TEXT,__maia_wghts,"$model/Data/com.apple.CoreML/weights/weight.bin")
fi
xcrun --sdk iphonesimulator clang++ -isysroot "$sdk" -target "$target" -fobjc-arc -std=c++17 -I. \
  -framework Foundation -framework Vision -framework UIKit -framework CoreGraphics -framework QuartzCore \
  -IMenu -IMenu/imgui Menu/gui/gui.cpp Menu/gui/framework/*/*.cpp -framework Metal -framework MetalKit Menu/*.mm Menu/imgui/*.cpp Menu/imgui/imgui_impl_metal.mm \
  -Wl,-sectcreate,__TEXT,__ch_regular,"$font_dir"/tahoma.ttf -Wl,-sectcreate,__TEXT,__ch_bold,"$font_dir"/tahomabd.ttf \
  AutoPlay/*.mm tests/ios/board-smoke.mm "${extra[@]}" -o "$app/BoardSmoke"
codesign --force --sign - "$app"

xcrun simctl bootstatus "$udid" -b > "$build/boot.log" || { tail -30 "$build/boot.log"; exit 1; }
xcrun simctl install "$udid" "$app"
data=$(xcrun simctl get_app_container "$udid" dev.chess.BoardSmoke data)
log="$build/board.log"
xcrun simctl launch --stderr="$log" "$udid" dev.chess.BoardSmoke
for i in {1..240}; do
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
