#!/bin/sh
# The Xcode of the builders has no Metal compiler, so the compiled shaders of
# CocoaSpice are taken from the app that UTM's CI built from the same sources.
# The run is the release build of v5.0.9-2, the one the sysroot is from.
#
# usage: fetch-shaders.sh [a UTM.xcarchive.tgz that is already downloaded]
set -eu

RUN=44272292460
BUNDLE=CocoaSpice_CocoaSpiceRenderer.bundle
INSIDE=UTM.xcarchive/Products/Applications/UTM.app/Contents/Resources/$BUNDLE

ARCHIVE=${1:-}
if [ -n "$ARCHIVE" ]; then
    ARCHIVE=$(cd "$(dirname "$ARCHIVE")" && pwd)/$(basename "$ARCHIVE")
else
    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT
    gh run download "$RUN" -R utmapp/UTM -n UTM-macOS-macos-arm64 -D "$TMP"
    ARCHIVE=$TMP/UTM.xcarchive.tgz
fi

cd "$(dirname "$0")"
rm -rf "prebuilt/$BUNDLE"
mkdir -p prebuilt
# The 6 folders above the bundle in the archive are dropped.
tar -xzf "$ARCHIVE" -C prebuilt --strip-components 6 "$INSIDE"
ls -l "prebuilt/$BUNDLE/Contents/Resources/default.metallib"
