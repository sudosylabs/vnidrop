#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/vnidrop-dmg-test.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/apple/scripts" "$scratch/packaging/version" "$scratch/bin"
cp "$script_dir/../build-dmg.sh" "$script_dir/../generate-project.sh" "$scratch/apple/scripts/"
cp "$script_dir/../../Package.resolved" "$scratch/apple/"
printf 'PRODUCT_BUNDLE_IDENTIFIER: com.vnidrop.app\n' > "$scratch/apple/project.yml"

for tool in apple/scripts/build-core.sh apple/scripts/generate-appconfig.sh packaging/version/generate-apple-xcconfig.sh bin/xcodegen; do
	printf '#!/usr/bin/env bash\nexit 0\n' > "$scratch/$tool"
	chmod +x "$scratch/$tool"
done
cat > "$scratch/apple/scripts/build-core.sh" <<'SCRIPT'
#!/usr/bin/env bash
printf '%s\n' "${VNIDROP_APPLE_INTEL:-}" > "${FAKE_INTEL:?}"
exit 0
SCRIPT
chmod +x "$scratch/apple/scripts/build-core.sh"
cat > "$scratch/packaging/version/resolve-version.sh" <<'SCRIPT'
#!/usr/bin/env bash
case "$1" in
  product) echo 0.3.3 ;;
  apple-direct-build) echo 20260908.1200.00 ;;
  verify) exit 0 ;;
esac
SCRIPT
cat > "$scratch/bin/xcodebuild" <<'SCRIPT'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$FAKE_XCODE_CALLS"
if [[ " $* " == *" archive "* ]]; then
  while [[ $# -gt 0 ]]; do
    if [[ $1 == -archivePath ]]; then mkdir -p "$2"; break; fi
    shift
  done
  echo 'fixture archive failure' >&2
  exit 65
fi
exit 0
SCRIPT
# A successful formatter must never hide xcodebuild's failure.
printf '#!/usr/bin/env bash\ncat\n' > "$scratch/bin/xcbeautify"
chmod +x "$scratch/packaging/version/resolve-version.sh" "$scratch/bin/"*

if PATH="$scratch/bin:$PATH" \
	DEVELOPER_ID_APP='Developer ID Application: Example (ABCDEFGHIJ)' \
	DEVELOPMENT_TEAM=ABCDEFGHIJ \
	FAKE_XCODE_CALLS="$scratch/calls" \
	FAKE_INTEL="$scratch/intel" \
	bash "$scratch/apple/scripts/build-dmg.sh" > "$scratch/output" 2>&1; then
	echo 'A failed archive must stop DMG packaging' >&2
	exit 1
fi
grep -F 'fixture archive failure' "$scratch/output" >/dev/null
if grep -F -- '-exportArchive' "$scratch/calls" >/dev/null; then
	echo 'A partially created archive must never be exported after xcodebuild fails' >&2
	exit 1
fi
grep -F 'ARCHS=arm64' "$scratch/calls" >/dev/null
grep -F 'SU_FEED_URL=https://github.com/sudosylabs/vnidrop/releases/latest/download/appcast.xml' "$scratch/calls" >/dev/null
if grep -F 'ARCHS=x86_64' "$scratch/calls" >/dev/null; then
	echo 'Intel archive must not start after the Apple Silicon archive fails' >&2
	exit 1
fi
cmp "$scratch/apple/Package.resolved" "$scratch/apple/VniDrop.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
grep -q -- '-onlyUsePackageVersionsFromResolvedFile' "$scratch/calls"
[[ "$(cat "$scratch/intel")" == 1 ]]
printf 'DMG archive failure tests passed.\n'
