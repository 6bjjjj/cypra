#!/usr/bin/env bash
# Builds the release compiler and installs it as build/bin/cypra.exe, even while the old one is running.
cd "$(dirname "$0")/.." || exit 1
(cd compiler && cargo build --release 2>&1 | grep -E "^error|warning: unused|Finished" -A6)
mkdir -p build/bin
rm -f build/bin/old-*.exe 2>/dev/null
[ -f build/bin/cypra.exe ] && mv build/bin/cypra.exe "build/bin/old-$$-$RANDOM.exe"
cp compiler/target/release/cypra.exe build/bin/cypra.exe && ./build/bin/cypra.exe version
