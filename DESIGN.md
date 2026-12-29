# Design decisions

## Why native Swift

Swift calls Core Audio directly for device information, default-input changes, and notifications. Foundation supplies JSON, property-list serialization, files, and process execution. Python was only used for setup; it added an interpreter requirement without improving the running helper.

A small shell script invokes the Swift compiler directly, with no package resolution needed. The Swift package remains available for editors and tests. Installation stays in Swift: process arguments are passed without shell evaluation, plist serialization handles special characters, and upgrade rollback can be tested independently.

## Scope and alternatives

App-specific microphone selection is the first defense when an app opens a headset input directly. This helper handles system-default input changes. It is reactive; it cannot disable the Bluetooth mic or force a codec. Output-only headset modes in some audio utilities may be a better preventive solution, subject to device and macOS support.

A menu-bar app using `SMAppService` would offer visible controls and app-owned background registration. Apple's agent API expects a plist inside an app bundle. Bundling, signing, notarization, and releases add distribution work beyond this small source-built CLI. Keep the per-user LaunchAgent for now; use an app bundle if a GUI becomes a goal.

The installer preview now bundles a small native setup/control window. It delegates activation to the same per-user CLI installer, so it preserves the existing service and rollback model. Package installation only places the app in the user's home Applications folder; it runs no package scripts and does not activate the helper as root. A persistent menu-bar app with `SMAppService` remains a separate future step.

## Policy and privacy

Names are used only for first-install discovery. Local configuration pins stable UIDs, so renames and changes to transient Core Audio IDs do not affect policy. Personal IDs are never committed. A preferred device must be alive and have input streams. Other microphone selections are respected; pause permits intentional headset use.

Configuration, pause, and health files are atomic and mode 0600. `devices` and `status` expose UIDs locally for configuration: redact before sharing. The helper creates no recording streams and makes no network requests.

## Recovery

Enforcement runs on a serial queue, with device-event debouncing. Every check reads current configuration/pause state. The current default is rechecked immediately before writing, and changes are verified asynchronously. Consecutive failures use capped backoff. Invalid configuration or pause state prevents enforcement and reports an error.

Core Audio resets invalidate listeners; the helper re-registers on reset and wake. A five-second watchdog covers missed notifications and timed-pause expiry. Persistent pause survives launchd restarts. Diagnostics use deduplicated unified logging and a single local health snapshot.

Upgrades stage replacements before stopping the service. Activation requires fresh health from a live process. Failed activation restores prior files and the loaded/unloaded service state. Rollback errors retain any remaining backup and report its location.

## Validation and limits

Automated tests cover reconnect-like object-ID changes, renamed/duplicate devices, unavailable microphones, pauses and expiry, malformed state, paths with spaces/XML characters, upgrades, activation failure rollback, and uninstall idempotency. Tests do not activate a real service or change audio routing.

Live validation separately checks reconnect, pause/resume, timed expiry, and launchd process restart. Sleep/wake, logout/login, and audio-service restart should be tested in a dedicated manual session because they disrupt active work. Their reliability must not be inferred solely from unit tests.

Signed/notarized releases, a menu-bar interface, more hardware coverage, and preventing all headset microphone use remain future work.
