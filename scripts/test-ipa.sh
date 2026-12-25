#!/usr/bin/env bash
# Replace only the already-linked library in this fork's known 4.10.22 build.
# The resulting test IPA still needs signing with the tester's certificate.
set -euo pipefail
base=$(realpath "${1:?Pass the v2.5.5 base IPA}")
out=$(realpath -m "${2:?Pass a new output IPA path}")
library=$(realpath "${3:-.theos/obj/Chess.dylib}")
test ! -e "$out"
echo "3c669575914ebf833fe54298779ce82aec2ad0a80a8a17710e53cb8ad72d778a  $base" | sha256sum -c
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cd "$stage"
path=Payload/Chess.app/Frameworks/Chess.dylib
mkdir -p "$(dirname "$path")"
cp "$library" "$path"
cp "$base" build.ipa
zip -q build.ipa "$path"
unzip -tq build.ipa
# Verify the host's UI resources used by the board overlay and queue.
unzip -p build.ipa 'Payload/Chess.app/CHStandardGameOverView~iphone.nib' | strings > result-view
grep -Fx createNewGameButton result-view
grep -Fx 'newGame:' result-view
unzip -p build.ipa 'Payload/Chess.app/CHLiveGameOverViewWithAd.nib' | strings > live-result
for label in CHLiveGameOverView startNewGameButton newGameTapped; do
    grep -Fx "$label" live-result
done
for group in '00 book excellent mistake' '01 brilliant good' '02 best great-find miss forced' '03 blunder inaccuracy'; do
    read -r -a keys <<< "$group"
    unzip -p build.ipa "Payload/Chess.app/Frameworks/IconsBundle${keys[0]}.framework/Assets.car" | strings > catalog
    for key in "${keys[@]:1}"; do
        grep -Fx "MoveClassifications/classification-$key" catalog
    done
done
unzip -p build.ipa "$path" | cmp "$path" -
unzip -p build.ipa Payload/Chess.app/Chess > host
unzip -p build.ipa Payload/Chess.app/Frameworks/CydiaSubstrate.framework/CydiaSubstrate > substrate
for binary in host "$path" substrate; do
    lipo "$binary" -verify_arch arm64
done
otool -arch arm64 -L host | awk '$1 == "@rpath/Chess.dylib" { n++ } END { exit n != 1 }'
otool -arch arm64 -l "$path" > commands
strings "$path" > labels
for section in __maia_mfst __maia_model __maia_wghts __review_pgn __review_chess __ch_regular __ch_bold; do
    grep -F "sectname $section" commands
done
grep -F 'cmd LC_CODE_SIGNATURE' commands
for label in 'Game review' 'Pick opening' 'Adapt to sidelines' 'Setup' CHMotionMenu CHOverlaySurface CHPrivacyField 'Capture privacy' 'Opponent predictions' 'Play my opening' 'Hide opening hints' \
    'My clock' 'Require a clock' 'Natural' 'Play once' 'Skip this turn' \
    'Auto new game' CHNewGameQueue CHScoreStrip CHAutoPlayer CHPlayerClock CHMenuElement CHBoardInput CHPromotionPicker; do
    grep -Fx "$label" labels
done
mv build.ipa "$out"
sha256sum "$out"
