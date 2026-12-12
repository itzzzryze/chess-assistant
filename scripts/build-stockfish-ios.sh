#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../sf/src"
export tool="${THEOS:?Set THEOS to the Linux Theos checkout}/toolchain/linux/iphone/bin"
export sdk="$THEOS/sdks/iPhoneOS16.5.sdk"
echo '37f18f62d772f3107e1d6aaca3898c130c3c86f2ab63e6555fbbca20635a899d  nn-37f18f62d772.nnue
c288c895ea924429ea9092e3f36b2b3c1f00f2a3a4c759ff7e57e79e3b43e4a7  nn-c288c895ea92.nnue' | sha256sum -c
find . -name '*.cpp' ! -path './universal/*' ! -name main.cpp | sort > ios-sources.txt
xargs -P"${JOBS:-3}" -n1 bash -c '
    set -eu
    "$tool/clang++" -target arm64-apple-ios15.0 -isysroot "$sdk" -I. -w -O2 -std=c++17 \
        -DNDEBUG -fno-exceptions -DUSE_PTHREADS -DIS_64BIT -DUSE_POPCNT -DUSE_NEON=8 \
        -c "$1" -o "$1.o"
' _ < ios-sources.txt
sed 's/$/.o/' ios-sources.txt > ios-objects.txt
"$tool/llvm-ar" rcs libstockfish.a @ios-objects.txt
