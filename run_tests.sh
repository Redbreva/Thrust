#!/bin/sh
# Runs the Swift tests, building outside iCloud Drive in ~/Developer/Builds/Thrust/.build.
cd "$(dirname "$0")" || exit 1
exec swift test --scratch-path "${THRUST_BUILD_DIR:-$HOME/Developer/Builds/Thrust}/.build" "$@"
