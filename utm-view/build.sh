#!/bin/sh
set -eu
cd "$(dirname "$0")"

SHADERS=CocoaSpice_CocoaSpiceRenderer.bundle
if [ ! -f "prebuilt/$SHADERS/Contents/Resources/default.metallib" ]; then
    echo "prebuilt/$SHADERS is not there, run fetch-shaders.sh first" >&2
    exit 1
fi

# `swift build` and not xcodebuild: xcodebuild wants to compile the Metal shaders
# of CocoaSpice, and the Xcode of the builders has no Metal compiler.
swift build -c release

mkdir -p build
cp .build/release/utm-view build/utm-view
# The renderer looks for its shaders next to the program.
rm -rf "build/$SHADERS"
cp -R "prebuilt/$SHADERS" build/
