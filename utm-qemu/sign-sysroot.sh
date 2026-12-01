#!/bin/sh
# UTM signs every file when it packs the app, the raw bundle of its CI skips
# that. On an Apple chip the kernel kills a process that loads a library with a
# broken signature, so each such library gets an ad hoc one here.
set -eu
cd "$(dirname "$0")/../sysroot-macos-arm64"

for file in Frameworks/*.framework/Versions/A/* libexec/*; do
    [ -f "$file" ] || continue
    case "$(codesign -v "$file" 2>&1)" in
        *"invalid signature"* | *"not signed"*)
            echo "signing $file"
            codesign --force --sign - "$file"
            ;;
    esac
done
