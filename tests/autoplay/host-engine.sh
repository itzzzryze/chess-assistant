#!/usr/bin/env bash
# Build the same Stockfish 18 sources for local rule and timing tests.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$root/sf/src"
dest=${1:-"$root/.theos/host-sf"}
mkdir -p "$dest"
dest=$(cd "$dest" && pwd)
export dest
export flags="-std=c++17 -O2 -pthread -DNDEBUG -DUSE_PTHREADS -DIS_64BIT"
if [[ $(uname -m) == x86_64 ]] && grep -qw avx2 /proc/cpuinfo; then
    flags+=" -DUSE_POPCNT -DUSE_AVX2 -DUSE_SSE41 -DUSE_SSSE3 -DUSE_SSE2 -mavx2 -mbmi -mpopcnt"
fi
echo "$flags" > "$dest/flags"
find . -name '*.cpp' ! -path './universal/*' ! -name main.cpp -print0 |
    xargs -0 -P"${JOBS:-3}" -n1 bash -c '
        set -eu
        output="$dest/$(echo "$1" | tr / _).o"
        "${CXX:-c++}" $flags -I. -w -c "$1" -o "$output"
    ' _
ar rcs "$dest/libstockfish.a" "$dest"/.*.o
