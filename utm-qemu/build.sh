#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build

FLAGS="-O2 -Wall -Wextra -arch arm64 -mmacosx-version-min=15.0"

clang $FLAGS -c -o build/Bootstrap.o ../QEMULauncher/Bootstrap.c
clang++ $FLAGS -std=c++23 -Werror -I ../QEMULauncher \
    -Wl,-rpath,@executable_path/../../sysroot-macos-arm64/Frameworks \
    -o build/utm-qemu main.cpp build/Bootstrap.o

# No sandbox entitlement, that one is why QEMULauncher dies in a terminal.
codesign --force --sign - --entitlements utm-qemu.entitlements build/utm-qemu
