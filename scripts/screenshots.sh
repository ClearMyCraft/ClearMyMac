#!/bin/bash
# Retakes the README screenshots in docs/screenshots from demo mode, so they
# show made-up data and never anything from the Mac they're taken on.
#
#   scripts/screenshots.sh              # build, then capture every screen
#   SKIP_BUILD=1 scripts/screenshots.sh # reuse build/ClearMyMac.app
#
# Needs Screen Recording permission for the terminal that runs it.
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=docs/screenshots
APP=build/ClearMyMac.app/Contents/MacOS/ClearMyMac
SETTLE="${SETTLE:-3}" # seconds for entrance animations to finish

[ "${SKIP_BUILD:-0}" = "1" ] || ./build_app.sh
mkdir -p build "$OUT"
swiftc -O scripts/window_id.swift -o build/window-id

# capture <file name> <demo section> <main|panel> <width in px>
capture() {
    local name="$1" section="$2" kind="$3" width="$4" id="" pid
    "$APP" --demo --demo-section="$section" \
        -sidebarCollapsed NO -ApplePersistenceIgnoreState YES >/dev/null 2>&1 &
    pid=$!
    for _ in $(seq 1 60); do
        sleep 0.25
        id="$(build/window-id "$pid" "$kind" || true)"
        [ -n "$id" ] && break
    done
    if [ -z "$id" ]; then
        kill "$pid" 2>/dev/null || true
        echo "No $kind window for $section" >&2
        return 1
    fi
    sleep "$SETTLE"
    id="$(build/window-id "$pid" "$kind")" # the window can be replaced while it settles
    screencapture -x -l "$id" "$OUT/$name.png" # keeps the window shadow
    kill "$pid"
    wait "$pid" 2>/dev/null || true
    sleep 1 # let focus settle, so the next window opens active
    sips --resampleWidth "$width" "$OUT/$name.png" >/dev/null
    echo "$OUT/$name.png ($(sips -g pixelWidth -g pixelHeight "$OUT/$name.png" | awk '/pixel/ {printf "%s ", $2}'| sed 's/ $//; s/ /x/'))"
}

capture smart-care   smartCare    main  1600
capture applications applications main  1600
capture performance  performance  main  1600
capture protection   protection   main  1600
capture my-clutter   myClutter    main  1600
capture space-lens   spaceLens    main  1600
capture ai-tools     aiTools      main  1600
capture assistant    assistant    main  1600
capture menu-bar     menuBar      panel 640
