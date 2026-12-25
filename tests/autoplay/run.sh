#!/usr/bin/env bash
# Portable C++ checks, optionally followed by the bundled Stockfish tests.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root"
build=$(mktemp -d "${TMPDIR:-/tmp}/chess-checks.XXXXXXXX")
trap 'rm -rf "$build"' EXIT
compiler=${CXX:-c++}
warning=(-Wall -Wextra -Werror -pedantic)
for source in tests/autoplay-sequence.cpp tests/autoplay/policy.cpp; do
    "$compiler" -std=c++17 "${warning[@]}" "$source" -o "$build/test"
    "$build/test"
done

if [[ $# == 0 ]]; then exit 0; fi
if [[ $1 != --engine ]]; then
    echo "Usage: $0 [--engine [games depth seed [match|tournament] | --compare games seed | --sidelines [--deep]]]" >&2
    exit 2
fi
shift
dest=${HOST_SF:-"$root/.theos/host-sf"}
if [[ ! -s "$dest/flags" || ! -s "$dest/libstockfish.a" ]]; then
    tests/autoplay/host-engine.sh "$dest"
fi
read -r -a flags < "$dest/flags"
"$compiler" "${flags[@]}" "${warning[@]}" -I. -c StockfishBridge.cpp -o "$build/bridge.o"
check_engine() {
    local source=$1
    shift
    "$compiler" "${flags[@]}" "${warning[@]}" -I. "tests/autoplay/$source.cpp" \
        "$build/bridge.o" "$dest/libstockfish.a" -o "$build/$source"
    "$build/$source" "$@"
}
check_engine engine
if [[ ${1:-} == --compare ]]; then
    shift
    node tests/autoplay/positions.cjs "$@" | check_engine compare
elif [[ ${1:-} == --sidelines ]]; then
    shift
    check_engine sidelines "$@"
elif [[ $# -gt 0 ]]; then
    check_engine soak "$@"
fi
