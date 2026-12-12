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
unzip -p build.ipa "$path" | cmp "$path" -
unzip -p build.ipa Payload/Chess.app/Chess > host
unzip -p build.ipa Payload/Chess.app/Frameworks/CydiaSubstrate.framework/CydiaSubstrate > substrate
for binary in host "$path" substrate; do
    lipo "$binary" -verify_arch arm64
done
otool -arch arm64 -L host | awk '$1 == "@rpath/Chess.dylib" { n++ } END { exit n != 1 }'
otool -arch arm64 -l "$path" > commands
strings "$path" > labels
for section in __maia_mfst __maia_model __maia_wghts __review_pgn __review_chess; do
    grep -F "sectname $section" commands
done
grep -F 'cmd LC_CODE_SIGNATURE' commands
for label in 'Game review' 'Opponent predictions' 'Play my opening' 'Hide opening hints' \
    'My clock' 'Require a clock' 'Natural' 'Play once' 'Skip this turn' \
    'Auto new game' CHNewGameQueue CHAutoPlayer CHPlayerClock CHAutoPlayPanel CHBoardInput CHPromotionPicker; do
    grep -Fx "$label" labels
done
mv build.ipa "$out"
sha256sum "$out"
