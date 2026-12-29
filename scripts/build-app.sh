#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

executables=(HWStats HWStatsHelper)
app=dist/HWStats.app

scripts/check-strings.sh
swift build -c release
bin=$(swift build -c release --show-bin-path)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Library/LaunchDaemons"
cp Resources/Info.plist "$app/Contents/"
cp Resources/com.ivanbudnikov.hwstats.helper.plist "$app/Contents/Library/LaunchDaemons/"
for name in "${executables[@]}"; do cp "$bin/$name" "$app/Contents/MacOS/"; done
# Produces Assets.car and AppIcon.icns; Info.plist already names the icon.
xcrun actool Resources/AppIcon.icon --compile "$app/Contents/Resources" --app-icon AppIcon --platform macosx \
    --minimum-deployment-target 27.0 --output-partial-info-plist "$(mktemp)" --errors --warnings >/dev/null

xcrun xcstringstool compile Resources/Localizable.xcstrings --output-directory "$app/Contents/Resources"

identity=${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/"Apple Development/ {print $2; exit}')}
if [[ -z $identity ]]; then
    echo "warning: no Apple Development identity, signing ad hoc" >&2
    identity=-
fi

sign=(codesign --force --options runtime --sign "$identity")
# Notarization requires a secure timestamp; everyday builds stay independent of the network.
if [[ -n ${RELEASE:-} ]]; then sign+=(--timestamp); fi

# Nested code has to be signed before the bundle that contains it.
"${sign[@]}" --identifier com.ivanbudnikov.hwstats.helper "$app/Contents/MacOS/HWStatsHelper"
"${sign[@]}" "$app"

for code in "$app/Contents/MacOS/HWStatsHelper" "$app"; do
    codesign --verify --strict --verbose=2 "$code"
    codesign -dv "$code" 2>&1 | grep -E '^(Identifier|TeamIdentifier)='
done
