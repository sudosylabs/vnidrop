#!/usr/bin/env bash
# Builds the VniDrop Flatpak on the GNOME 50 runtime with offline Cargo sources.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
build_dir=${1:-$root/build/flatpak/app}
repo=${2:-$root/build/flatpak/repo}
state=${FLATPAK_BUILDER_STATE_DIR:-$root/build/flatpak/state}
generator_commit=41c20aa10819cdb2a4f3ca171758a96d1955c018
generator=$root/build/flatpak/flatpak-cargo-generator.py

command -v flatpak-builder >/dev/null || { echo 'Install flatpak-builder first.' >&2; exit 1; }
mkdir -p "$(dirname "$generator")"
if [[ ! -f $generator ]]; then
  curl -fsSL -o "$generator" \
    "https://raw.githubusercontent.com/flatpak/flatpak-builder-tools/$generator_commit/cargo/flatpak-cargo-generator.py"
fi
python3 "$generator" "$root/Cargo.lock" -o "$here/cargo-sources.json"

flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak-builder --user --install-deps-from=flathub --force-clean --repo="$repo" \
  --state-dir="$state" "$build_dir" "$here/com.vnidrop.VniDrop.yml"
flatpak build-bundle "$repo" "$root/build/flatpak/vnidrop.flatpak" com.vnidrop.VniDrop
