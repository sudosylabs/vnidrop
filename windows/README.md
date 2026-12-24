# Native Windows app

This is the C# / WinUI 3 / XAML implementation of VniDrop for Windows. It uses
Windows navigation, command bars, lists, dialogs, Mica, system themes, keyboard
interaction, and native file pickers. The presentation follows Windows conventions
rather than reproducing the Compose layout.

The UI calls the existing Rust core through generated UniFFI C# bindings. Rust
owns identities, approvals, pairing, history, and file streaming. C# passes file
paths; transfer payloads never pass through the UI heap.

## Build and run

Requirements: Windows 11 (build 22000) or later, x64, .NET 10 SDK, Visual Studio Build Tools
with Desktop development with C++, Windows SDK 10.0.26100, Rust stable with the
`x86_64-pc-windows-msvc` target, Bun, and PowerShell. Visual Studio with WinUI support
can open `VniDrop.slnx`; the command line build also works.

From the repository root:

```powershell
pwsh windows/scripts/build.ps1 -Test -Run
```

The script builds Rust, installs the pinned C# binding generator when missing,
generates bindings and localized resources, runs the bridge tests, and builds the
app. `-Run` uses `build/windows/dev-profile` by default, keeping development
transfers separate from the installed app. Pass `-ProfileDirectory` to choose a
different profile. Subsequent UI-only builds can use `-SkipCore`.

```powershell
pwsh windows/scripts/build.ps1 -SkipCore -Run
pwsh windows/scripts/build.ps1 -Configuration Release -Test -Publish
```

Publishing writes an unpackaged, self-contained x64 app to `build/windows/publish`.
Keep the complete output directory together. It includes .NET, WinUI, resources,
and `vnidrop_native.dll`. The Rust DLL deliberately has a different name from the
managed `VniDrop.dll`, since Windows filenames are case-insensitive.

The SDK and Bun may alternatively be provided in the ignored repository-local
tool directories used by `build.ps1`. They are development prerequisites, not
checked-in binaries. Native bindings are also generated into ignored `build/`;
`windows/uniffi.toml` and the generator commit in `build-core.ps1` define the ABI.

## Bug reporting

Settings > About > Report a bug sends a report to the diagnostics service only
when the user submits the form. Contact details and redacted recent logs are
optional; logs default to off. The form preserves its draft on failure and reuses
the report ID when retrying unchanged content. Success requires a matching server
acknowledgement.

Builds read `VNIDROP_DIAGNOSTICS_ENDPOINT` and `VNIDROP_DIAGNOSTICS_INGEST_KEY`
from the environment, or fall back to `vnidrop.diagnostics.endpoint` and
`vnidrop.diagnostics.ingestKey` in repository/user Gradle properties. Setting
either environment variable replaces the whole pair. Configuration is embedded
in the app through an ignored intermediate resource; do not commit keys.
Runtime environment overrides support local testing against a loopback server.

Official package builds set `VNIDROP_DIAGNOSTICS_REQUIRED=1` and fail if the
HTTPS service configuration is missing or invalid. Development builds may omit
it, in which case the form explains why submission is unavailable. Loopback HTTP
is allowed only for development. The ingest key is the existing distributable
client key, not an administrative credential; see the
[diagnostics service](../services/diagnostics-api/README.md).

## Invitation file association

Register the unpackaged native app as a `.vnd` handler for the current Windows user:

```powershell
pwsh windows/scripts/build.ps1 -SkipCore -RegisterFileAssociation -Run
```

This registers the development executable with `build/windows/dev-profile` (or
`-ProfileDirectory`), so Explorer opens invitations in the same profile and redirects
to its existing window. Registration is explicit; ordinary builds and launches do
not change it. An unclaimed `.vnd` extension gets an initial native mapping.
Windows may still ask you to choose **VniDrop** and **Always** on the first open.
Existing defaults are preserved; change them through **Open with** or
**Settings > Apps > Default apps**, searching for `.vnd`.

To register a published app at its final location, or remove its registration:

```powershell
pwsh windows/scripts/register-file-association.ps1 -Executable C:/Apps/VniDrop/VniDrop.exe
pwsh windows/scripts/register-file-association.ps1 -Executable C:/Apps/VniDrop/VniDrop.exe -Unregister
```

Without `-ProfileDirectory`, the published handler uses `%USERPROFILE%\.vnidrop`.
Keep the full app directory at the registered location; rerun registration after
moving it. Unregister before removing the app. An old executable's unregister
command cannot remove a replacement build's registration. No administrator rights
are needed. This is for development builds. The release EXE registers its handler
during installation; MSIX uses manifest associations. Installed users do not run
this script. See [Windows packaging](../packaging/windows/README.md).

## Verification

```powershell
pwsh windows/scripts/build.ps1 -SkipCore -Test
powershell.exe -NoProfile -File windows/scripts/test-file-association.ps1
powershell.exe -NoProfile -File windows/scripts/smoke-ui.ps1 -Executable windows/VniDrop/bin/Debug/net10.0-windows10.0.26100.0/win-x64/VniDrop.exe
```

The bridge suite uses two real Rust endpoints in isolated local-only profiles.
It covers folder contents, Unicode paths, empty files, no-overwrite receiving,
cancellation during preparation and while awaiting approval, saved-device consent, targeted receiving,
and identity preservation after shutdown. Presentation tests cover invitations,
draft state, argument parsing, plural forms, and legacy preferences.

For Rust core changes, run the workspace checks from the repository root. Limiting
test concurrency on Windows keeps the many simultaneous test endpoints from
competing for local networking resources. The test command skips the Linux app,
whose tests expect Linux paths and file behavior:

```powershell
$env:RUST_TEST_THREADS = '4'
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --features integration-test-store -- -D warnings
cargo test --workspace --exclude vnidrop-gnome --all-targets --features integration-test-store
$env:RUSTDOCFLAGS = '-D warnings'
cargo doc --workspace --no-deps
```

File-association tests use an isolated registry subtree. They check Windows command
line quoting (spaces, Unicode, and profile roots), registration updates, preserving
other handlers and user defaults, and removal without affecting a newer build.
For Explorer acceptance, open a `.vnd` file while the app is closed, close its
invitation review, then open it again while the app is running. Both opens should
show the receive review in one window. An invalid invitation must show an error
without starting a transfer; a valid invitation must still require confirmation.
Generate valid and invalid fixtures without using personal transfers (choose a new
directory for each run):

```powershell
dotnet run --project windows/scripts/fixtures/FileActivation/FileActivation.csproj -- build/windows/activation-fixture
```

The fixture sender stops after export; verify the valid invitation's file name,
size, and sender in the review, then cancel without starting a download.

The UI smoke test requires an interactive Windows desktop. It verifies native
startup, navigation resource names, modal transfer flows, settings persistence,
single-instance redirection, `.vnd` activation, invalid invitation feedback,
and shutdown. It leaves its isolated profile under `build/windows/smoke`.

For Saved devices, create an isolated paired-device profile with a completed
and an active direct transfer, then launch the app against its `sender` directory:

```powershell
dotnet run --project windows/scripts/fixtures/SavedDevices/SavedDevices.csproj -- build/windows/saved-devices-fixture
pwsh windows/scripts/build.ps1 -SkipCore -Run -ProfileDirectory build/windows/saved-devices-fixture/sender
```

Check that Home lists the active transfer under Active and that it opens the saved
device. Its details must list both transfers, with no progress bar on the completed one.
Check Back navigation and cancel the Forget/Block confirmations. The bridge suite
verifies that online Forget/Block updates both peers' saved-device snapshots;
remote revocation remains best effort when the other peer is unreachable.

Native sharing retains handed-off `.vnd` files for at least 24 hours so targets
can finish reading attachments after acknowledging the share. Later staging
cleanup removes expired files; cancelled shares are removed immediately.
For WhatsApp acceptance, share a test invitation, download the received attachment,
and open it in VniDrop to verify that its name and metadata match the source.

Transfer-detail layout and scrolling checks use an isolated 22-file transfer with
12 completed receivers. Choose a new fixture directory for each run:

```powershell
dotnet run --project windows/scripts/fixtures/TransferDetails/TransferDetails.csproj -- build/windows/details-fixture
powershell.exe -NoProfile -File windows/scripts/smoke-transfer-details.ps1 -Executable windows/VniDrop/bin/Debug/net10.0-windows10.0.26100.0/win-x64/VniDrop.exe -ProfileDirectory build/windows/details-fixture/sender
```

These checks open the transfer from Home, then cover metadata, button labels that fit
beside their icons and footer alignment at 760 and 520 effective pixels. Run them with
the French display language, whose labels are the longest.

For manual acceptance, create an approval-required share through the file picker,
export its `.vnd` invitation, receive it on a second device, approve the request,
and check the downloaded bytes. Also check light/dark mode, keyboard navigation,
high contrast, display scaling, and reduced window widths on supported Windows
versions. Windows may show its normal firewall prompt when the app first listens.

## State and localization

Direct executable launches use `%USERPROFILE%\.vnidrop`, matching the existing
Windows profile. Do not run the Compose and native hosts against the same profile
at the same time. Use `VniDrop.exe --profile <directory>` for another identity.
Repeated native launches with the same profile redirect to the existing window.

When `windows-preferences.json` does not exist, the app reads the existing Kotlin
DataStore preferences. It preserves the display name, receive folder, theme,
notification preference, relay policy, and diagnostics installation identifier.
Saving writes a separate JSON preferences file atomically. The Kotlin preferences
file stays intact. When saved preferences are damaged, the app preserves the
original data and recovers with Local only networking. A damaged native JSON file
is saved alongside the new preferences with an `.invalid` extension.

File selection uses Windows thumbnails and associated file icons. Invitation
shares keep a bounded preview under `ui/previews`, compatible with the KMP cache,
so their artwork survives a restart or a moved source file. Received transfers
load artwork from their published files. Older native shares without cached
artwork use a file-type icon; their original source paths were not retained.

All visible strings come from `localization/strings.json`. The localization CLI
generates `Strings/<locale>/Resources.resw` for nine languages. Do not edit these
generated files. Windows-specific strings use `targets: ["windows"]`.

## Migration status

The native app implements send/receive history, file and folder drafts with
preparation cancellation, invitation
review/import/export/copy, QR display, approval dialogs, cancellation, saved-device
management and targeted transfers, settings, relay configuration, cache management,
identity recovery, and local Windows notifications when supported by the host.
Per-receiver progress and activity timelines are implemented. Desktop camera QR
scanning is outside the Windows release scope.

VniDrop has an icon in the notification area whenever it runs. Closing the window
quits by default; with active transfers it asks first and offers to keep running
from that icon. **Settings > Keep running after closing the window** makes closing
always do so. If the icon cannot be shown, closing quits, so a hidden window can
always be reached. Launching VniDrop again also reopens it.

Receiving shows its progress on the taskbar button and, after two seconds behind
other windows, in one notification. Sending has no known total, so the taskbar
shows activity without an amount. Requests, saved-device offers and pairing
requests can be answered from their notification. An answer counts only while the
question is still open; otherwise the button opens the window.

The Windows Store and EXE release workflow now builds the native app, preserving
the existing Store and MSI upgrade identities and registering `.vnd` at installation.
The separate Native Windows workflow still provides a development publish folder.
The MSIX declares the app-specific notification COM activator. Package acceptance
checks cover running-instance and cold-start notification activation through the
Windows notification COM contract, alongside packaged startup. GitHub-hosted
runners skip only cold-start activation and report that limitation explicitly;
local and self-hosted runs retain the check. Real notification
delivery/clicks, Windows share-sheet integration, and the full Windows 11
accessibility and cross-device acceptance matrix still require interactive testing.
Local cold activation and a real notification click passed on 7 September 2026;
see the [package acceptance guidance](../packaging/windows/README.md) for evidence
and the remaining release checks.
Unpackaged native builds support double-click activation after the explicit registration above;
command-line `.vnd` activation and the in-app picker also work without registration.

The package workflow tests the checksum-pinned, published Compose 0.3.3 installer
as a same-version upgrade, with an existing profile fixture containing legacy
preferences, protected identity, transfer history and received file bytes. It
verifies preservation after the new app runs and again after uninstall. The
fixture creates a real core profile and Compose-format preferences; it does not
replace testing an actual user's migrated profile on supported Windows versions.

Android uses Compose, Apple uses SwiftUI, and Linux release builds use
GTK/libadwaita. All hosts share the Rust transfer core.

Windows platform references: [WinUI 3](https://learn.microsoft.com/windows/apps/winui/winui3/),
[app activation](https://learn.microsoft.com/windows/apps/develop/launch/multi-instance-apps),
[notifications](https://learn.microsoft.com/windows/apps/develop/notifications/app-notifications/app-notifications-dotnet).
