# Validation record

Local validation on macOS 27.2.1, Apple Silicon, Swift 6.4.2, with a Zone Vibe 100 and MacBook Pro built-in microphone:

- Native compiler build: passed.
- 15 Swift Testing tests across policy and installer suites: passed.
- Staged CLI installation using paths with spaces and XML characters: passed; generated plist validated.
- Upgrade from the original running helper: passed; new process reported readiness.
- Indefinite pause permits deliberate headset-mic selection: passed.
- Pause persists after terminating/restarting the helper through launchd: passed.
- Resume restores the MacBook mic: passed.
- Timed pause expires and restoration resumes: passed.
- Unpaused headset-mic selection is corrected: passed.
- Real Bluetooth disconnect/reconnect with the upgraded helper: passed; final input was the MacBook mic and output was Zone Vibe 100.

Rollback failure scenarios use fake login services in automated tests rather than deliberately breaking the user's running installation. Sleep/wake, cold login/reboot, and restarting the system audio service were not physically tested during this session. Those need a dedicated manual validation window.

The installed Command Line Tools had stale private SwiftPM manifest interfaces and incomplete default test-backend paths. Tests were run with a temporary isolated manifest-library copy, the native build backend, and explicit installed testing framework/plugin paths. No system toolchain files were changed. The production `build.sh` uses the compiler directly and passed without those workarounds. GitHub CI uses the standard Swift Testing command on its hosted macOS runner.

## Installer preview 0.3.0

- Built a universal Apple Silicon/Intel setup app and helper with a macOS 13 deployment target; verified both binary slices and deployment metadata.
- Expanded the product archive and verified home-domain-only installation, no install scripts, and no local configuration payload.
- Verified ad-hoc code signatures; the outer installer package is unsigned and not notarized, as intended for this local preview.
- Ran the setup app's bundled-helper smoke test on Apple Silicon.
- Completed actual installation through macOS Installer into the current user's home Applications folder without an administrator prompt.
- Opened the installed setup window and tested Enable / Update, Pause 30 min, and Resume. Final routing: MacBook Pro Microphone input, Zone Vibe 100 output.
- Intel execution was not tested: Rosetta is unavailable on this Mac. The SDK emitted missing-Intel-slice warnings for a Swift compatibility archive during cross-linking; therefore Intel/older-macOS runtime support remains unverified despite successful universal compilation.
- No Developer ID identities were available. A future signed/notarized route needs those identities. Physical Intel and older-macOS validation remain outstanding before claiming broad hardware coverage; the free unsigned route is explicitly labeled as a preview.

## Free distribution routes

Source, an explicitly unsigned/unnotarized package, and a source-building Homebrew formula are supported distribution choices. Prior hosted CI runs never executed steps: GitHub reported that it could not acquire an arm64 runner because of capacity constraints. The workflow now requests `macos-15-intel`; this change alone is not evidence that CI passed.
