#!/bin/sh
# Screenshots every Android screen, light and dark, into .screens/<dir>/ (downscaled copies s-*.png to read).
# Usage: sh tools/screens.sh <dir> [light|dark|both]
set -e
cd "$(dirname "$0")/.."
OUT="$PWD/.screens/$1"; MODES="${2:-both}"; mkdir -p "$OUT"
export PATH="$HOME/.bun-1.4.2/bin:$HOME/.cargo/bin:$PATH" ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}" \
  JAVA_HOME=/Library/Java/JavaVirtualMachines/jdk-21.jdk/Contents/Home ANDROID_SERIAL=${ANDROID_SERIAL:-emulator-5554}
for mode in light dark; do
  [ "$MODES" = both ] || [ "$MODES" = "$mode" ] || continue
  bun exact.mjs agent android --reset-storage "prefer prefers-color-scheme $mode" \
    "screenshot $OUT/signin-$mode.png" \
    "tap google-sign-in" "clock data" "screenshot $OUT/projects-$mode.png" \
    "tap projects-list drag 0 -700" "clock settle" "screenshot $OUT/projects-scrolled-$mode.png" \
    "tap row-team:release-hold" "clock settle" "screenshot $OUT/run-hold-$mode.png" \
    "tap deploy" "clock settle" "screenshot $OUT/run-confirm-$mode.png" "tap confirm-cancel" "clock settle" \
    "tap run-more" "clock settle" "screenshot $OUT/run-menu-$mode.png" "tap menu-copy" "clock +4500" \
    "tap run-detail drag 0 -600" "clock settle" "screenshot $OUT/run-hold-scrolled-$mode.png" \
    "back" "clock settle" \
    "tap project-github-com-example-payments-api" "clock settle" "screenshot $OUT/project-$mode.png" \
    "tap run-pipeline" "clock settle" "screenshot $OUT/pipeline-$mode.png" "back" "clock settle" \
    "tap branch-team:webhooks" "clock settle" "screenshot $OUT/run-failed-$mode.png" \
    "tap retry" "clock +300" "screenshot $OUT/run-snackbar-$mode.png" "clock +4500" \
    "tap tab-activity" "clock settle" "screenshot $OUT/activity-$mode.png" \
    "tap tab-settings" "clock settle" "screenshot $OUT/settings-$mode.png" \
    "tap settings-list drag 0 -900" "clock settle" "screenshot $OUT/settings-scrolled-$mode.png"
done
for f in "$OUT"/*.png; do case "$f" in */s-*) ;; *) sips -Z 900 "$f" --out "$OUT/s-$(basename "$f")" >/dev/null;; esac; done
ls "$OUT"
