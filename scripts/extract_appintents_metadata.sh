#!/bin/bash
# Generates Contents/Resources/Metadata.appintents for an app bundle built
# without Xcode, so its App Intents show up in Shortcuts, Spotlight and Siri.
#
# Xcode does this in its "Extract App Intents Metadata" build phase: swiftc
# emits *.swiftconstvalues (-emit-const-values) and appintentsmetadataprocessor
# turns those plus the binary into Metadata.appintents. SwiftPM has no such
# phase, so build_app.sh compiles with the const-values flags and calls this.
#
#   scripts/extract_appintents_metadata.sh <ClearMyMac.app> <binary> <const-values search dir>...
#
# Set APPINTENTS_REQUIRED=1 to fail the build when no metadata is produced.
set -uo pipefail

APP="$1"; BIN="$2"; shift 2
MODULE="ClearMyMac"
DEPLOYMENT_TARGET="14.0"

fail() {
    echo "App Intents metadata: SKIPPED ($1)" >&2
    if [ "${APPINTENTS_REQUIRED:-0}" = "1" ]; then exit 1; fi
    exit 0
}

PROCESSOR="$(xcrun --find appintentsmetadataprocessor 2>/dev/null)" || fail "appintentsmetadataprocessor not found; install Xcode"
TOOLCHAIN="$(cd "$(dirname "$PROCESSOR")/../.." && pwd)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
XCODE_BUILD="$(xcodebuild -version 2>/dev/null | awk '/Build version/ {print $3}')"

CONSTS=()
for dir in "$@"; do
    [ -d "$dir" ] || continue
    while IFS= read -r file; do
        CONSTS+=(--swift-const-vals "$file")
    done < <(find "$dir" -name '*.swiftconstvalues' -path "*${MODULE}.build*" 2>/dev/null)
done
[ ${#CONSTS[@]} -gt 0 ] || fail "no ${MODULE} *.swiftconstvalues found"

SOURCES=()
while IFS= read -r file; do
    SOURCES+=(--source-files "$PWD/$file")
done < <(find "Sources/${MODULE}" -name '*.swift' | sort)

ARGS=(
    --toolchain-dir "$TOOLCHAIN"
    --sdk-root "$SDK"
    --deployment-target "$DEPLOYMENT_TARGET"
    --target-triple "$(uname -m)-apple-macos${DEPLOYMENT_TARGET}"
    --module-name "$MODULE"
    --output "$APP/Contents/Resources"
    --binary-file "$BIN"
    --compile-time-extraction
)
[ -n "$XCODE_BUILD" ] && ARGS+=(--xcode-version "$XCODE_BUILD")

rm -rf "$APP/Contents/Resources/Metadata.appintents"
if ! "$PROCESSOR" "${ARGS[@]}" "${SOURCES[@]}" "${CONSTS[@]}"; then
    fail "appintentsmetadataprocessor exited with an error"
fi

ACTIONS="$APP/Contents/Resources/Metadata.appintents/extract.actionsdata"
[ -f "$ACTIONS" ] || fail "processor ran but wrote no extract.actionsdata"
COUNT="$(grep -o '"identifier" *: *"[A-Za-z]*Intent"' "$ACTIONS" | sort -u | wc -l | tr -d ' ')"
echo "App Intents metadata: OK (${COUNT} intents, $((${#CONSTS[@]} / 2)) const-values files)"
