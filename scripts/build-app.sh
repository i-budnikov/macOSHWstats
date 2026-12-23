#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

executables=(HWStats)
app=dist/HWStats.app

swift build -c release
bin=$(swift build -c release --show-bin-path)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
for name in "${executables[@]}"; do cp "$bin/$name" "$app/Contents/MacOS/"; done

identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development/ {print $2; exit}')}
if [[ -z $identity ]]; then
    echo "warning: no Apple Development identity, signing ad hoc" >&2
    identity=-
fi

# Nested code has to be signed before the bundle that contains it.
for name in "${executables[@]}"; do
    [[ $name == HWStats ]] || codesign --force --options runtime --sign "$identity" "$app/Contents/MacOS/$name"
done
codesign --force --options runtime --sign "$identity" "$app"

codesign --verify --strict --verbose=2 "$app"
codesign -dv "$app" 2>&1 | grep -E '^(Identifier|TeamIdentifier)='
