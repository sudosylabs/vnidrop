#!/usr/bin/env bash
# Checks which simulator the tests pick, using a made-up device list.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/find-test-simulator.sh"

old=11111111-1111-1111-1111-111111111111
first=22222222-2222-2222-2222-222222222222
second=33333333-3333-3333-3333-333333333333
other=44444444-4444-4444-4444-444444444444

# Stands in for the real tool; exported so the script under test calls it.
xcrun() { printf '%s\n' "$SIMULATORS"; }
export -f xcrun

fail() {
	printf '%s\n' "$1" >&2
	exit 1
}

for state in Shutdown Booting Booted "Shutting Down"; do
	export SIMULATORS="== Devices ==
-- iOS 18.6 --
    iPhone 16 ($old) (Shutdown)
-- iOS 26.2 --
    iPad Air 11-inch (M3) ($other) (Shutdown)
    iPhone 17 Pro (Test) ($first) ($state)
    iPhone 17 ($second) (Shutdown)
-- watchOS 26.2 --
    iPhone Companion Watch ($other) (Shutdown)"
	found="$("$script" 26)"
	[[ "$found" == "$first" ]] || fail "Expected the first iPhone while it is $state, got $found"
done

if output="$("$script" 27 2>&1)"; then
	fail "A search for iOS 27 must fail, got $output"
fi
[[ "$output" == *APPLE_DESTINATION* ]] || fail "Unhelpful failure: $output"
