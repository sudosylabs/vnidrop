#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
"${XCODEGEN:-xcodegen}" generate
# XcodeGen recreates the project. Seed the workspace from the reviewed pins
# on every build, including the direct-download archive.
destination=VniDrop.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
mkdir -p "$destination"
cp Package.resolved "$destination/Package.resolved"
