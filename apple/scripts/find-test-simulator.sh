#!/usr/bin/env bash
#
# Prints the id of the first available iPhone simulator that can run the app.
#
# Usage: apple/scripts/find-test-simulator.sh <minimum iOS major version>
set -euo pipefail

min_ios="${1:?Pass the minimum iOS version}"

# Accept a device in any state, including "Booting". CI starts the simulator while
# the app builds, and skipping it here would start a second one from scratch.
device_id="$(xcrun simctl list devices available | awk -v min="$min_ios" '
	/^-- iOS [0-9]/ { split($3, version, "."); usable = version[1] + 0 >= min + 0; next }
	/^--/ { usable = 0; next }
	usable && !found && /iPhone/ && match($0, /\([0-9A-F-]+\) \([A-Za-z ]+\)/) {
		id = substr($0, RSTART + 1, 36)
		print id
		found = 1
	}')"

if [[ -z "$device_id" ]]; then
	printf 'No available iPhone simulator on iOS %s or newer found. Set APPLE_DESTINATION explicitly.\n' "$min_ios" >&2
	exit 1
fi
printf '%s\n' "$device_id"
