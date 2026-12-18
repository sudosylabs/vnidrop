ROOT := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

SHELL := bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

include $(ROOT)/config.mk
-include $(ROOT)/config.override.mk
include $(ROOT)/make/release.mk

.PHONY: help doctor setup setup-localization setup-docs setup-diagnostics
.PHONY: format test check check-rust audit-rust test-rust test-rust-all
.PHONY: test-rust-transfer test-rust-approval test-rust-lifecycle test-rust-output-sink test-rust-saved-devices
.PHONY: check-shared test-shared test-android-host check-android verify-android-libs build-android
.PHONY: build-linux run-linux check-linux test-linux-ui
.PHONY: apple-core apple-version-config apple-app-config apple-project open-apple-project open-apple build-apple-macos build-apple-macos-direct-intel build-apple-ios check-apple package-apple-core
.PHONY: prepare-release check-version check-release check-localization localization localization-migrate
.PHONY: check-docs run-docs check-diagnostics run-diagnostics diagnostics-db-local diagnostics-db-remote diagnostics-typegen deploy-diagnostics

help: ## Show available commands and common configuration variables.
	@grep -hE '^[A-Za-z0-9_.-]+:.*## ' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*## "} {printf "  %-28s %s\n", $$1, $$2}'
	@printf '\nCommon variables:\n'
	@printf '  %-28s %s\n' 'version.properties' 'Canonical application version ($(VERSION))'
	@printf '  %-28s %s\n' 'APPLE_PROFILE=debug|release' 'Rust profile for the Apple XCFramework'
	@printf '  %-28s %s\n' 'APPLE_CONFIGURATION=...' 'Xcode configuration (default: $(APPLE_CONFIGURATION))'
	@printf '  %-28s %s\n' 'APPLE_DESTINATION=...' 'Optional xcodebuild destination override'
	@printf '  %-28s %s\n' 'APPLE_CODE_SIGNING=NO|YES' 'Enable Apple code signing (default: $(APPLE_CODE_SIGNING))'

doctor: ## Check that tools required by the current host are available.
	@missing=0; \
	for tool in "$(firstword $(CARGO))" java "$(firstword $(NPM))" "$(firstword $(BUN))"; do \
		if command -v "$$tool" >/dev/null 2>&1; then \
			printf 'ok      %s\n' "$$tool"; \
		else \
			printf 'missing %s\n' "$$tool"; \
			missing=1; \
		fi; \
	done; \
	if [[ ! -f "$(GRADLE)" ]]; then printf 'missing %s\n' "$(GRADLE)"; missing=1; else printf 'ok      %s\n' "$(GRADLE)"; fi; \
	if [[ "$(HOST_OS)" == macos ]]; then \
		for tool in "$(firstword $(XCODEBUILD))" "$(firstword $(XCODEGEN))"; do \
			if command -v "$$tool" >/dev/null 2>&1; then printf 'ok      %s\n' "$$tool"; else printf 'missing %s\n' "$$tool"; missing=1; fi; \
		done; \
	fi; \
	exit $$missing

setup: setup-localization setup-docs setup-diagnostics ## Install repository-local JavaScript dependencies.

setup-localization: ## Install localization CLI dependencies with Bun.
	cd $(ROOT)/localization && $(BUN) install --frozen-lockfile

setup-docs: ## Install documentation website dependencies.
	cd $(ROOT)/docs && $(NPM) ci

setup-diagnostics: ## Install diagnostics Worker dependencies.
	cd $(ROOT)/services/diagnostics-api && $(NPM) ci

format: ## Format Rust sources.
	cd $(ROOT) && $(CARGO) fmt --all

test: test-rust test-shared ## Run the main Rust and shared JVM test suites.

check: check-version check-rust check-shared check-localization check-docs check-diagnostics ## Run portable pre-PR verification.

prepare-release: ## Update PRODUCT_VERSION and show its derived store versions (RELEASE_VERSION=x.y.z).
	@test -n "$(RELEASE_VERSION)" || { printf 'Usage: make prepare-release RELEASE_VERSION=x.y.z\n' >&2; exit 1; }
	cd $(ROOT) && packaging/version/prepare-release.sh "$(RELEASE_VERSION)"

check-version: ## Validate the canonical version and its platform mappings.
	cd $(ROOT) && packaging/version/test-version.sh
	cd $(ROOT) && packaging/version/resolve-version.sh verify
	cd $(ROOT) && $(GRADLE) verifyVersion $(GRADLE_FLAGS)

RELEASE_SHELL_SCRIPTS := apple/scripts/build-core.sh \
	apple/scripts/tests/test-build-core.sh \
	apple/scripts/build-dmg.sh \
	apple/scripts/tests/test-build-dmg.sh \
	packaging/android/tests/test-build-release.sh \
	apple/scripts/notarize.sh \
	apple/scripts/sign-exported-app.sh \
	apple/scripts/tests/test-notarize.sh \
	apple/scripts/tests/test-sign-exported-app.sh \
	apple/scripts/generate-appconfig.sh \
	apple/scripts/tests/test-generate-appconfig.sh \
	apple/scripts/generate-appcast.sh \
	apple/scripts/tests/test-generate-appcast.sh \
	make/tests/test-open-apple.sh \
	make/tests/test-with-secret-service.sh \
	make/with-secret-service.sh \
	packaging/android/build-release.sh \
	packaging/android/verify-apk-signature.sh \
	packaging/android/tests/test_verify_apk_signature.sh \
	packaging/release/assemble-release.sh \
	packaging/release/test-assemble-release.sh \
	packaging/release/test-release-config.sh \
	linux/packaging/package.sh \
	linux/packaging/verify.sh \
	linux/packaging/verify-mime.sh \
	linux/packaging/tests/test-verify-mime.sh

.PHONY: check-release-shell
check-release-shell:
	@for script in $(RELEASE_SHELL_SCRIPTS); do bash -n "$$script" || exit 1; done

check-release: check-release-shell ## Validate coordinated release scripts and workflow YAML.
	cd $(ROOT) && apple/scripts/tests/test-notarize.sh
	cd $(ROOT) && apple/scripts/tests/test-generate-appconfig.sh
	cd $(ROOT) && apple/scripts/tests/test-sign-exported-app.sh
	cd $(ROOT) && bash apple/scripts/tests/test-build-dmg.sh
	cd $(ROOT) && bash apple/scripts/tests/test-build-core.sh
	cd $(ROOT) && bash apple/scripts/tests/test-generate-appcast.sh
	cd $(ROOT) && bash packaging/android/tests/test-build-release.sh
	cd $(ROOT) && packaging/android/tests/test_verify_apk_signature.sh
	cd $(ROOT) && packaging/release/test-assemble-release.sh
	cd $(ROOT) && packaging/release/test-release-config.sh
	cd $(ROOT) && ruby packaging/release/test-workflows.rb
	cd $(ROOT) && python3 -B -m unittest discover -s packaging/release -p 'test_preview.py' -v
	cd $(ROOT) && python3 -B -m unittest discover -s packaging/release -p 'test_selection.py' -v
	cd $(ROOT) && make/tests/test-open-apple.sh
	cd $(ROOT) && make/tests/test-with-secret-service.sh
	cd $(ROOT) && python3 -m unittest discover -s packaging/android/tests -p 'test_publish_play.py' -v
	cd $(ROOT) && ruby -e 'require "yaml"; ARGV.each { |file| YAML.load_file(file) }' .github/workflows/*.yml

check-rust: ## Run Rust formatting, lint, tests, and documentation checks.
	cd $(ROOT) && $(CARGO) fmt --all -- --check
	cd $(ROOT) && $(CARGO) clippy --workspace --all-targets --features integration-test-store -- -D warnings
	cd $(ROOT) && $(CARGO) test --workspace --all-targets --features integration-test-store
	cd $(ROOT) && RUSTDOCFLAGS='-D warnings' $(CARGO) doc --workspace --no-deps

audit-rust: ## Audit Rust dependencies (requires cargo-audit).
	cd $(ROOT) && $(CARGO) audit

test-rust: ## Run the focused Rust core suite.
	cd $(ROOT) && $(CARGO) test -p vnidrop --features integration-test-store

test-rust-all: ## Run every Rust workspace test target.
	cd $(ROOT) && $(CARGO) test --workspace --all-targets --features integration-test-store

test-rust-transfer: ## Run Rust transfer integration tests.
	cd $(ROOT) && $(CARGO) test -p vnidrop --features integration-test-store --test transfer

test-rust-approval: ## Run Rust approval integration tests.
	cd $(ROOT) && $(CARGO) test -p vnidrop --features integration-test-store --test approval

test-rust-lifecycle: ## Run Rust lifecycle integration tests.
	cd $(ROOT) && $(CARGO) test -p vnidrop --features integration-test-store --test lifecycle

test-rust-output-sink: ## Run Rust output-sink integration tests.
	cd $(ROOT) && $(CARGO) test -p vnidrop --features integration-test-store --test output_sink

test-rust-saved-devices: ## Run the Saved devices production-core release gate.
	cd $(ROOT) && $(CARGO) test -p vnidrop --features integration-test-store --lib
	cd $(ROOT) && $(CARGO) test -p vnidrop --features integration-test-store --test saved_device_domain
	cd $(ROOT) && $(CARGO) test -p vnidrop --features integration-test-store --test transfer --test approval --test lifecycle --test output_sink

check-shared: ## Test and compile the shared Android/JVM module.
	cd $(ROOT) && $(GRADLE) :shared:jvmTest :shared:compileKotlinJvm $(GRADLE_FLAGS)

test-shared: ## Run shared JVM tests.
	cd $(ROOT) && $(GRADLE) :shared:jvmTest $(GRADLE_FLAGS)

test-android-host: ## Run Android host-side shared tests.
	cd $(ROOT) && $(GRADLE) :shared:testDebugUnitTest $(GRADLE_FLAGS)

check-android: ## Build Android debug and verify packaged Rust libraries.
	cd $(ROOT) && $(GRADLE) :androidApp:assembleDebug :androidApp:verifyDebugVnidropLibraries $(GRADLE_FLAGS)

verify-android-libs: ## Verify the Rust libraries packaged in the Android debug app.
	cd $(ROOT) && $(GRADLE) :androidApp:verifyDebugVnidropLibraries $(GRADLE_FLAGS)

build-android: ## Build the Android debug APK.
	cd $(ROOT) && $(GRADLE) :androidApp:assembleDebug $(GRADLE_FLAGS)

build-linux: ## Build the native GNOME application (Linux, GTK 4.22+, libadwaita 1.9+).
	cd $(ROOT) && $(CARGO) build --locked -p vnidrop-gnome --features gui

run-linux: ## Run the native GNOME application (optional LINUX_ARGS='--profile /absolute/path').
	cd $(ROOT) && $(CARGO) run --locked -p vnidrop-gnome --features gui -- $(LINUX_ARGS)

check-linux: ## Check native Linux formatting, lint, logic tests, and build.
	cd $(ROOT) && $(CARGO) fmt --all -- --check
	cd $(ROOT) && $(CARGO) clippy --locked -p vnidrop-gnome --all-targets --features gui -- -D warnings
	cd $(ROOT) && $(CARGO) test --locked -p vnidrop-gnome --lib
	$(MAKE) build-linux

test-linux-ui: ## Exercise the GTK application with an isolated test profile (requires a display and Secret Service).
	cd $(ROOT) && G_DEBUG=fatal-criticals $(CARGO) test --locked -p vnidrop-gnome --features gui --bin vnidrop-gnome -- --test-threads=1

apple-core: ## Build the Rust XCFramework and generated Swift bindings.
	@test "$(HOST_OS)" = macos || { printf 'Apple builds require macOS.\n' >&2; exit 1; }
	cd $(ROOT) && apple/scripts/build-core.sh $(APPLE_PROFILE)

apple-version-config: ## Generate derived Store and Direct Apple build settings.
	cd $(ROOT) && packaging/version/generate-apple-xcconfig.sh all

apple-app-config: ## Generate AppConfig.swift from the shared app.properties.
	cd $(ROOT) && apple/scripts/generate-appconfig.sh

apple-project: apple-core localization apple-version-config apple-app-config ## Generate the native Apple Xcode project.
	cd $(ROOT)/apple && XCODEGEN="$(XCODEGEN)" bash scripts/generate-project.sh

apple-project-prebuilt: localization apple-version-config apple-app-config ## Generate the Xcode project reusing an already-installed core (skips apple-core).
	cd $(ROOT)/apple && XCODEGEN="$(XCODEGEN)" bash scripts/generate-project.sh

apple-package-resolved: ## Refresh apple/Package.resolved from the generated project (run after changing a package version).
	cd $(ROOT) && cp \
		apple/VniDrop.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved \
		apple/Package.resolved

open-apple-project: apple-project ## Generate and open the native Apple Xcode project.
	cd $(ROOT)/apple && $(OPEN) VniDrop.xcodeproj

build-apple-macos: apple-project ## Build the native macOS app (unsigned by default).
	cd $(ROOT)/apple && $(XCODEBUILD) -onlyUsePackageVersionsFromResolvedFile -project VniDrop.xcodeproj -scheme VniDrop -configuration $(APPLE_CONFIGURATION) -derivedDataPath "$(APPLE_DERIVED_DATA)" -destination 'platform=macOS' CODE_SIGNING_ALLOWED=$(APPLE_CODE_SIGNING) CODE_SIGNING_REQUIRED=$(APPLE_CODE_SIGNING) build

build-apple-macos-direct: apple-project ## Build the direct-download macOS target (Sparkle, unsigned) â€” CI compile check.
	cd $(ROOT)/apple && $(XCODEBUILD) -onlyUsePackageVersionsFromResolvedFile -project VniDrop.xcodeproj -scheme VniDropDirect -configuration Release-Direct -derivedDataPath "$(APPLE_DERIVED_DATA)" -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build

build-apple-macos-direct-intel: ## Unsigned Intel direct target, linked against the x86_64 core slice.
	APPLE_PROFILE=release VNIDROP_APPLE_INTEL=1 VNIDROP_APPLE_IOS=0 VNIDROP_APPLE_SIMULATOR=0 $(MAKE) apple-project
	cd $(ROOT)/apple && $(XCODEBUILD) -onlyUsePackageVersionsFromResolvedFile -project VniDrop.xcodeproj -scheme VniDropDirect -configuration Release-Direct -derivedDataPath "$(ROOT)/apple/DerivedData/intel" -destination 'platform=macOS' ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO SU_FEED_URL='https://github.com/sudosylabs/vnidrop/releases/latest/download/appcast-x86_64.xml' CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
	app="$(ROOT)/apple/DerivedData/intel/Build/Products/Release-Direct/VniDrop.app"; \
	arches="$$(lipo -archs "$$app/Contents/MacOS/VniDrop")"; \
	test "$$arches" = "x86_64" || { printf 'Intel direct build produced architectures: %s\n' "$$arches" >&2; exit 1; }; \
	feed="$$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$$app/Contents/Info.plist")"; \
	test "$$feed" = "https://github.com/sudosylabs/vnidrop/releases/latest/download/appcast-x86_64.xml" || { printf 'Intel direct build feed is: %s\n' "$$feed" >&2; exit 1; }

build-apple-dmg: localization ## Build the signed/notarized direct-download .dmg (see apple/RELEASE-MACOS.md for required env).
	cd $(ROOT) && apple/scripts/build-dmg.sh

package-apple-core: ## Zip the prebuilt core (xcframework + bindings) + checksum into apple/dist (build the core first).
	cd $(ROOT) && apple/scripts/package-core.sh

open-apple: ## Build and launch a signed native macOS app.
	@test "$(APPLE_CODE_SIGNING)" = YES || { printf 'The protected device identity requires a signed macOS app. Configure apple/Local.xcconfig, then run make open-apple APPLE_CODE_SIGNING=YES.\n' >&2; exit 1; }
	$(MAKE) build-apple-macos
	@test -d "$(APPLE_DERIVED_DATA)/Build/Products/$(APPLE_CONFIGURATION)/VniDrop.app" || { printf 'Built macOS app was not found.\n' >&2; exit 1; }
	$(OPEN) "$(APPLE_DERIVED_DATA)/Build/Products/$(APPLE_CONFIGURATION)/VniDrop.app"

build-apple-ios: apple-project ## Build the native iOS simulator app (unsigned by default).
	@destination="$(APPLE_DESTINATION)"; \
	if [[ -z "$$destination" ]]; then \
		device_id="$$(xcrun simctl list devices available | awk '/^-- iOS [0-9]/ { split($$3, v, "."); ok = v[1] >= $(APPLE_MIN_IOS); next } /^--/ { ok = 0; next } ok' | sed -nE '/iPhone/ s/.*\(([0-9A-F-]{36})\) \((Booted|Shutdown)\).*/\1/p' | head -1 || true)"; \
		[[ -n "$$device_id" ]] || { printf 'No available iPhone simulator on iOS $(APPLE_MIN_IOS) or newer found. Set APPLE_DESTINATION explicitly.\n' >&2; exit 1; }; \
		destination="platform=iOS Simulator,id=$$device_id"; \
	fi; \
	cd $(ROOT)/apple && $(XCODEBUILD) -onlyUsePackageVersionsFromResolvedFile -project VniDrop.xcodeproj -scheme VniDrop -configuration $(APPLE_CONFIGURATION) -derivedDataPath "$(APPLE_DERIVED_DATA)" -destination "$$destination" CODE_SIGNING_ALLOWED=$(APPLE_CODE_SIGNING) CODE_SIGNING_REQUIRED=$(APPLE_CODE_SIGNING) build

check-apple: apple-project ## Build the Apple core and run iOS simulator tests.
	@destination="$(APPLE_DESTINATION)"; \
	if [[ -z "$$destination" ]]; then \
		device_id="$$(xcrun simctl list devices available | awk '/^-- iOS [0-9]/ { split($$3, v, "."); ok = v[1] >= $(APPLE_MIN_IOS); next } /^--/ { ok = 0; next } ok' | sed -nE '/iPhone/ s/.*\(([0-9A-F-]{36})\) \((Booted|Shutdown)\).*/\1/p' | head -1 || true)"; \
		[[ -n "$$device_id" ]] || { printf 'No available iPhone simulator on iOS $(APPLE_MIN_IOS) or newer found. Set APPLE_DESTINATION explicitly.\n' >&2; exit 1; }; \
		destination="platform=iOS Simulator,id=$$device_id"; \
	fi; \
	printf 'Testing on: %s\n' "$$destination"; \
	cd $(ROOT)/apple && $(XCODEBUILD) test -onlyUsePackageVersionsFromResolvedFile -project VniDrop.xcodeproj -scheme VniDrop -configuration $(APPLE_CONFIGURATION) -derivedDataPath "$(APPLE_DERIVED_DATA)" -destination "$$destination" CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=$(APPLE_TEST_CODE_SIGN_IDENTITY) PROVISIONING_PROFILE_SPECIFIER=

check-localization: setup-localization ## Validate the localization source catalog.
	cd $(ROOT)/localization && $(BUN) run validate

localization: setup-localization ## Regenerate all platform localization resources.
	cd $(ROOT)/localization && $(BUN) run generate

localization-migrate: setup-localization ## Rebuild strings.json from platform resources.
	cd $(ROOT)/localization && $(BUN) run migrate

check-docs: setup-docs ## Lint, type-check, and build the documentation website.
	cd $(ROOT)/docs && $(NPM) test
	cd $(ROOT)/docs && $(NPM) run lint
	cd $(ROOT)/docs && $(NPM) run typecheck
	cd $(ROOT)/docs && $(NPM) run build

run-docs: setup-docs ## Run the documentation development server.
	cd $(ROOT)/docs && $(NPM) run dev

check-diagnostics: setup-diagnostics ## Run diagnostics types, tests, and deployment dry-run.
	cd $(ROOT)/services/diagnostics-api && $(NPM) run check

run-diagnostics: setup-diagnostics ## Run the diagnostics Worker locally.
	cd $(ROOT)/services/diagnostics-api && $(NPM) run dev

diagnostics-db-local: setup-diagnostics ## Apply diagnostics database migrations locally.
	cd $(ROOT)/services/diagnostics-api && $(NPM) run db:migrate:local

diagnostics-db-remote: setup-diagnostics ## Apply diagnostics database migrations to the configured remote D1 database.
	cd $(ROOT)/services/diagnostics-api && $(NPM) run db:migrate:remote

diagnostics-typegen: setup-diagnostics ## Regenerate diagnostics Worker binding types.
	cd $(ROOT)/services/diagnostics-api && $(NPM) run typegen

deploy-diagnostics: setup-diagnostics ## Check and deploy the diagnostics Worker to Cloudflare.
	cd $(ROOT)/services/diagnostics-api && $(NPM) run deploy

.PHONY: package-linux-native-deb package-linux-native-rpm
VNIDROP_DIAGNOSTICS_REQUIRED ?= 1
package-linux-native-deb: ## Build and validate the native GTK DEB (Ubuntu 26.04+).
	@test "$(HOST_OS)" = linux || { printf 'Debian packaging requires Linux.\n' >&2; exit 1; }
	cd $(ROOT) && VNIDROP_DIAGNOSTICS_REQUIRED=$(VNIDROP_DIAGNOSTICS_REQUIRED) $(CARGO) build --locked --release -p vnidrop-gnome --features gui
	cd $(ROOT) && linux/packaging/package.sh deb
	cd $(ROOT) && VNIDROP_DIAGNOSTICS_REQUIRED=$(VNIDROP_DIAGNOSTICS_REQUIRED) linux/packaging/verify.sh deb build/release/linux/deb/vnidrop_$$(packaging/linux/resolve-version.sh)-1_amd64.deb

package-linux-native-rpm: ## Build and validate the native GTK RPM on Fedora.
	@test "$(HOST_OS)" = linux || { printf 'RPM packaging requires Linux.\n' >&2; exit 1; }
	cd $(ROOT) && VNIDROP_DIAGNOSTICS_REQUIRED=$(VNIDROP_DIAGNOSTICS_REQUIRED) $(CARGO) build --locked --release -p vnidrop-gnome --features gui
	cd $(ROOT) && linux/packaging/package.sh rpm
	cd $(ROOT) && VNIDROP_DIAGNOSTICS_REQUIRED=$(VNIDROP_DIAGNOSTICS_REQUIRED) linux/packaging/verify.sh rpm build/release/linux/rpm/vnidrop-$$(packaging/linux/resolve-version.sh)-1.x86_64.rpm
