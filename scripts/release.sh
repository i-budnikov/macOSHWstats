#!/bin/bash
# Builds a notarized disk image. With --dry-run, builds a test image without Developer ID or notarization.
set -euo pipefail
cd "$(dirname "$0")/.."

app=dist/HWStats.app
profile=${NOTARY_PROFILE:-hwstats}
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)

case ${1:-} in
    "")
        dmg=dist/HWStats-$version.dmg
        identity=$(security find-identity -v -p codesigning | awk '/"Developer ID Application/ {print $2; exit}')
        if [[ -z $identity ]]; then
            echo "error: no Developer ID Application certificate in the keychain" >&2
            exit 1
        fi
        # Fail before the build if the notary credentials are missing or rejected.
        xcrun notarytool history --keychain-profile "$profile" >/dev/null
        RELEASE=1 SIGN_IDENTITY=$identity scripts/build-app.sh
        ;;
    --dry-run)
        dmg=dist/HWStats-$version-test.dmg
        identity=
        scripts/build-app.sh
        ;;
    *)
        echo "usage: $0 [--dry-run]" >&2
        exit 2
        ;;
esac

staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT
ditto "$app" "$staging/HWStats.app"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -volname HWStats -srcfolder "$staging" -format UDZO -ov "$dmg"

if [[ -n $identity ]]; then
    codesign --force --timestamp --sign "$identity" "$dmg"
    xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
    if ! xcrun stapler staple "$dmg"; then
        echo "error: not notarized; see: xcrun notarytool log <submission id> --keychain-profile $profile" >&2
        exit 1
    fi
    spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
    spctl --assess --type execute --verbose=2 "$app"
fi
echo "$dmg"
