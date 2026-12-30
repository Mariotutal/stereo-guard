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

Source, an explicitly unsigned/unnotarized package, and a source-building Homebrew formula are supported distribution choices. Prior hosted CI runs never executed steps: GitHub reported that it could not acquire an arm64 runner because of capacity constraints.

After the workflow switched to `macos-15-intel`:

- [zone-vibe-mic-guard main CI](https://github.com/Mariotutal/zone-vibe-mic-guard/actions/runs/52572682520) passed: Swift tests, native build, staged install, universal package build, and package checks.
- [v0.3.0 tag CI](https://github.com/Mariotutal/zone-vibe-mic-guard/actions/runs/52572682789) passed the same hosted checks.
- [Homebrew tap CI](https://github.com/Mariotutal/homebrew-tap/actions/runs/52573098657) passed on Intel: `brew install --build-from-source` from the published archive, then formula smoke and staged-install tests.
- Locally on Apple Silicon/macOS 27.2.1: the published source archive built, downloaded release assets matched `SHA256SUMS`, `brew test mariotutal/tap/zone-vibe-mic-guard` passed, and the unsigned package check passed. These checks did not replace or reactivate the running helper.

Hosted Intel CI compiles and runs tests; it is not a substitute for physical Intel or older-macOS hardware validation.

## Stereo Guard 0.4.0 local preview

- Generalized the helper from Zone Vibe 100 to any Bluetooth or Bluetooth LE headset input.
- Added Stereo / Call diagnosis from the Bluetooth output format, and a read-only list of apps using a microphone.
- Added a menu bar app that talks to the helper and does not own enforcement.
- 17 Swift Testing tests passed locally.
- Live Core Audio probe on this Mac reported Stereo while Zone Vibe 100 was the output.
- Built and structurally checked `dist/StereoGuard-0.4.0-universal-preview-unsigned.pkg`.
- The previously installed Zone Vibe Mic Guard helper was left running and was not replaced during this preview build.

## Stereo Guard 0.5.0 local preview

- Confirmed on this Mac that hiding a device and changing whether it can be the default input are read-only Core Audio properties.
- Confirmed input volume is settable on the MacBook microphone and the Zone Vibe 100 input.
- Zone Vibe 100 did not report a battery level in `system_profiler`. `pmset -g accps` reported 60%. Logi Tune showed the same headset battery, with the Devices page at 70% during that check.
- Added fallbacks, allow lists, optional Continuity blocking, optional input-volume lock, `use-headset`, and headset battery display.
- Allowing Bluetooth headset microphones is a valid configuration; protection then leaves those inputs unchanged.
- 22 Swift Testing tests passed locally.
- Native helper reported Stereo playback and Zone Vibe 100 battery at 60%.
- Staged install with spaces and special characters in the path passed.
- Built and structurally checked `dist/StereoGuard-0.5.0-universal-preview-unsigned.pkg`.
- The previously installed Zone Vibe Mic Guard helper was left running and was not replaced.

## Stereo Guard 0.6.0 local preview

- Added keyboard shortcuts, Shortcuts URLs, AppleScript commands, notices, a Settings window, remembered disconnected microphones, and per-device Bluetooth connect or disconnect.
- 25 Swift Testing tests passed locally.
- Live helper listed paired Bluetooth devices without printing hardware addresses.
- `stereoguard://pause` and `stereoguard://resume` changed policy and then restored enabled protection.
- AppleScript `pause protection` and `resume protection` changed policy and then restored enabled protection.
- Settings showed protection choices, shortcut help, and paired Bluetooth devices including disconnected ones.
- Disconnecting already-disconnected LinkBuds S left Zone Vibe 100 connected, MacBook Pro Microphone as input, and Stereo playback.
- Carbon shortcuts registered. This session could not inject the global key chord, so the physical Control-Option-Command-P and Control-Option-Command-H presses still need a manual check.
- Notification Center authorization returned an error for this unsigned preview, so notices fall back to a short on-screen HUD.
- After `test-input`, the helper restored the MacBook microphone and a 360×84 Stereo Guard HUD appeared on screen.
- Built and structurally checked `dist/StereoGuard-0.6.0-universal-preview-unsigned.pkg`.
- Local install was upgraded to 0.6.0. Final routing: MacBook Pro Microphone input, Zone Vibe 100 output, Stereo, battery 60%.

## Stereo Guard 0.7.0 local preview

- Added Call-mode app diagnosis, lingering Call warning, output format display, actionable notices, Listening and Meeting profiles, pause until a call app quits, reconnect, custom shortcuts, low-battery notice, menu-login toggle, and Shortcuts actions.
- 26 Swift Testing tests passed locally.
- Live helper reported Stereo, `44.1 kHz, 2 channels`, and Zone Vibe 100 battery at 60%.
- Meeting profile paused protection, selected the Zone Vibe 100 microphone, and playback moved to Call mode at `16 kHz, 1 channel`.
- Listening profile restored the MacBook microphone. Playback returned to Stereo at `44.1 kHz, 2 channels`.
- Pause until a missing app name cleared on the next status check.
- AppleScript `get playback` returned `Stereo, 44.1 kHz, 2 channels`.
- Settings showed the login toggle, shortcut change buttons, and the new Shortcuts URLs.
- App Intents are compiled into the menu app. This Mac has Command Line Tools only, so the Shortcuts metadata file was not generated.
- Built and structurally checked `dist/StereoGuard-0.7.0-universal-preview-unsigned.pkg`.
- Local install was upgraded to 0.7.0. Final routing: MacBook Pro Microphone input, Zone Vibe 100 output, Stereo.

## Stereo Guard 0.8.0 local preview

Checked on macOS 27.2.1, Apple Silicon, Command Line Tools only. Live runs used a redirected home folder until the final install.

- 57 Swift Testing tests passed with `sh build.sh test`, including the enforcement loop with a fake audio system. `swift test` still cannot load the package manifest with this Mac's Command Line Tools.
- The new `status` reported the real 0.7.0 helper as needing an update, and took 0.14 s.
- A staged install kept 0.7.0 settings byte for byte. The staged helper reported version 0.8.0, and pause, resume, and fallback edits took effect.
- The menu app ran for 30 s without starting a process. It showed the "not protecting" notice after its helper was stopped.
- AppleScript returned playback, paused, and resumed. It received an error when no headset was available, and when the helper version differed.
- Menu contents and the Settings window were rendered from the real controllers and inspected.
- Built and structurally checked `dist/StereoGuard-0.8.0-universal-preview-unsigned.pkg`. It contains no App Intents metadata.
- The package was then installed on this Mac over 0.7.0 and the helper upgraded with `micguard install`, the command behind Update Helper. The saved settings files were unchanged and protection was active afterwards.
- On the installed copy, pause and resume worked from the command and from `stereoguard://` links, launchd restarted a killed helper within a second, and the menu app started no processes in 20 s.

Not tested for 0.8.0: restoring from a real headset; Call notices and headset attribution during a call; Bluetooth connect, disconnect, and reconnect; pressing the global shortcuts or recording a new one; sleep/wake, reboot, and an audio-service restart; a non-English Mac; Intel and older macOS.
