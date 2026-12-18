#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
output_file="$(mktemp)"
trap 'rm -f "$output_file"' EXIT

if make --no-print-directory -C "$ROOT" open-apple APPLE_CODE_SIGNING=NO OPEN=true >"$output_file" 2>&1; then
  printf 'expected open-apple to reject an unsigned build\n' >&2
  exit 1
fi

grep -q 'requires a signed macOS app' "$output_file"

# A development-signed Mac build has no store profile, so the data-protection
# Keychain holding the device identity needs this explicit access group.
entitlements="$ROOT/apple/VniDrop/Resources/VniDrop.entitlements"
python3 - "$entitlements" <<'PYTHON'
import plistlib
import sys

with open(sys.argv[1], "rb") as source:
    groups = plistlib.load(source).get("keychain-access-groups")
if not isinstance(groups, list) or not groups or groups[0] != "$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)":
    sys.exit(f"expected {sys.argv[1]} to declare the app keychain access group, got {groups!r}")
PYTHON
