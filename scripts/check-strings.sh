#!/bin/bash
# Fails when Localizable.xcstrings does not match the strings the app sources use, or lacks a Russian translation.
set -euo pipefail
cd "$(dirname "$0")/.."

catalog=Resources/Localizable.xcstrings
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Only the compiler knows the format of an interpolated key, so build the two modules and let it emit them.
flags=(-emit-module -swift-version 6 -target arm64-apple-macos27.0)
xcrun swiftc "${flags[@]}" -module-name HWCore -o "$work/HWCore.swiftmodule" Sources/HWCore/*.swift
xcrun swiftc "${flags[@]}" -module-name HWStats -parse-as-library -I "$work" -o "$work/HWStats.swiftmodule" \
    -emit-localized-strings -emit-localized-strings-path "$work" Sources/HWStats/*.swift

# Syncing a copy adds the missing keys and marks the unused ones stale.
cp "$catalog" "$work/Localizable.xcstrings"
xcrun xcstringstool sync "$work/Localizable.xcstrings" --stringsdata "$work"/*.stringsdata

problems=$(jq -r --slurpfile original "$catalog" '
    .strings | to_entries[] |
    if $original[0].strings[.key] == null then "missing from the catalog: \(.key)"
    elif .value.extractionState == "stale" then "not used by the sources: \(.key)"
    elif .value.localizations.ru.stringUnit.state != "translated" then "no Russian translation: \(.key)"
    else empty end' "$work/Localizable.xcstrings")

if [[ -n $problems ]]; then
    echo "error: $catalog is out of date" >&2
    echo "$problems" >&2
    exit 1
fi
