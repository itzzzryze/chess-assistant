#!/usr/bin/env bash
# Build the same Stockfish 18 sources for local rule and timing tests.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
dest=${1:-"$root/.theos/host-sf"}
mkdir -p "$dest"
dest=$(cd "$dest" && pwd)
temp=$(mktemp -d "$dest/build.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
cd "$root/sf/src"
export temp
export flags="-std=c++17 -O2 -pthread -DNDEBUG -DUSE_PTHREADS -DIS_64BIT"
if [[ $(uname -m) == x86_64 && -r /proc/cpuinfo ]] &&
    grep -qw avx2 /proc/cpuinfo && grep -qw bmi1 /proc/cpuinfo && grep -qw popcnt /proc/cpuinfo; then
    flags+=" -DUSE_POPCNT -DUSE_AVX2 -DUSE_SSE41 -DUSE_SSSE3 -DUSE_SSE2 -mavx2 -mbmi -mpopcnt"
elif [[ $(uname -m) == arm64 || $(uname -m) == aarch64 ]]; then
    flags+=" -DUSE_POPCNT -DUSE_NEON=8"
fi
find . -name '*.cpp' ! -path './universal/*' ! -name main.cpp -print0 |
    xargs -0 -P"${JOBS:-3}" -n1 bash -c '
        set -eu
        name=$(echo "${1#./}" | tr / _)
        "${CXX:-c++}" $flags -I. -w -c "$1" -o "$temp/$name.o"
    ' _
ar rcs "$temp/libstockfish.a" "$temp"/*.o
mv "$temp/libstockfish.a" "$dest/"
echo "$flags" > "$dest/flags"
