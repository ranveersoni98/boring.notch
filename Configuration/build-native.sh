#!/bin/bash
# Xcode 27.2 can compile the two newer framework interfaces from Apple's
# Command Line Tools 27.3 SDK. Keep every other framework on Xcode's SDK.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(xcrun --sdk macosx --show-sdk-version)" == 27.2* ]]; then
    root=/Library/Developer/CommandLineTools/SDKs/MacOSX27.3.sdk/System/Library/Frameworks
    if [[ ! -d "$root/ActivityKit.framework" || ! -d "$root/WidgetKit.framework" ]]; then
        echo "Install Xcode with macOS SDK 27.3 or newer, or Command Line Tools 27.3." >&2
        exit 1
    fi
    frameworks="$(mktemp -d /tmp/boring-native.XXXXXXXX)"
    trap 'rm -f "$frameworks/ActivityKit.framework" "$frameworks/WidgetKit.framework"; rmdir "$frameworks"' EXIT
    for name in ActivityKit WidgetKit; do
        ln -s "$root/$name.framework" "$frameworks/"
    done
    set -- "ACTIVITY_FRAMEWORKS=$frameworks" "$@"
fi
xcodebuild -scheme boringNotch "$@"
