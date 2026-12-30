# Design decisions

## Product

Stereo Guard keeps Bluetooth playback in the higher-quality listening mode. It does that by restoring a preferred non-Bluetooth microphone when a Bluetooth headset becomes the system input. The first release was specialized to a Zone Vibe 100. The current design treats any Bluetooth or Bluetooth LE headset mic as the same problem. The GitHub repository is `stereo-guard`; version 0.3.0 remains the last Zone Vibe Mic Guard release.

The menu bar is the everyday interface. The login helper is a separate background process so a closed or crashed menu cannot stop protection.

## Why native Swift

Swift calls Core Audio directly for device information, default-input changes, process objects, and notifications. Foundation supplies JSON, property-list serialization, files, and process execution. No third-party runtime is required.

## Processes

| Process | Owns |
| --- | --- |
| `micguard run` (LaunchAgent) | Enforcement, KeepAlive, wake and reconnect recovery, device memory, the record of restores |
| `micguard COMMAND` (one-shot) | Settings changes, Use Headset, Bluetooth connect and disconnect, install, read-only `status` |
| Stereo Guard.app | Showing status, notices, shortcuts, Settings, and automation. It changes nothing except by running a command |

There is no XPC service. Changes are rare and small, so files plus a notification are enough, and Terminal and Homebrew users do not need the app.

## Modules

| Module | Contents |
| --- | --- |
| `StereoGuardCore` | Decisions and data: `Policy`, `GuardEngine`, `CallDiagnosis`, `StatusReport`, `NoticeTracker`, `Command`, `Configuration`, `Storage`, `Installer` |
| `StereoGuardSystem` | Core Audio, Bluetooth, battery, launchd, `StatusComposer`, and `GuardRuntime`, the enforcement loop |
| `MicGuard` | The `micguard` command: connects the two |
| `StereoGuardApp` | The menu app |

The app and the helper link the same two modules, so paths, settings, commands, and status are one definition.

## Enforcement and diagnosis

`GuardEngine` receives the configuration, the pause, the device list, and the time. `Policy.decide` does not accept playback quality, the client list, or battery, so diagnosis cannot become enforcement by accident. A test fails if the enforcement loop reads the client list.

`CallDiagnosis` and `NoticeTracker` only explain. "Call mode is still on" means Call with a non-Bluetooth microphone for five seconds after the last restore, because Bluetooth needs a moment to return to stereo. A drop to Call is announced after two seconds, and only while protection is on and the microphone was not chosen by the user.

## Status

The app composes status in its own process from Core Audio and the helper's files, when something changes and every ten seconds as a fallback. No command is spawned. The paired-device list is read when the menu or Settings opens, and battery every three minutes while playback is on Bluetooth.

The menu bar title reports protection first: **Off**, **Update**, **Check**, or **Paused**. Only a helper that is running, current, and healthy can show **Stereo**, **Call**, or **Mic**.

## Commands

Menu, Settings, shortcuts, notices, URLs, AppleScript, and App Intents all use `CommandCenter`. It runs the helper bundled in the app, one command at a time, off the main thread. Clicks show a failure on screen; automation receives it as an error.

Commands state the wanted result, such as "block Bluetooth" or "add this fallback", instead of the opposite of what the menu last saw. The two real toggles, `toggle-pause` and `toggle-connection`, are decided inside the command from the current state.

## Files

Everything is in `~/Library/Application Support/StereoGuard`. Each file has one kind of writer.

| File | Writer |
| --- | --- |
| `configuration.json`, `pause.json` | Commands, under `settings.lock`. The helper takes the same lock to clear a pause whose app has quit |
| `health.json`, `known-devices.json`, `last-audio-device.json` | The running helper |
| `menu-settings.json`, and the menu login item | The app |
| `micguard` | Install |

A damaged `pause.json` counts as "not paused", so it cannot switch protection off. Settings saved by a newer version are refused with a message that says so.

## Install and upgrade

Install works in place. The new helper is copied next to the old one, the service stops, and `rename` swaps the file. If the new helper does not report readiness, the previous helper, settings, and LaunchAgent are restored. No other file is touched, so a new kind of saved state cannot be lost by an upgrade.

`health.json` carries the helper's version. When it differs from the app's, the menu offers **Update Helper** and refuses other changes, because an older helper may not read newer settings. Enable, Update Helper, and Start Helper are the same operation.

The menu login item follows the choice saved in `menu-settings.json`. The installer does not write it.

Upgrading from Zone Vibe Mic Guard copies the preferred microphone and applies the Bluetooth-wide rule. The older helper and its folder are removed only after the new helper reports readiness.

## macOS stability

- Event-driven Core Audio listeners, with a five-second fallback in the helper.
- Re-register listeners after wake and after a Core Audio service restart.
- Verify every microphone change and retry with capped backoff.
- Before writing, check again that the input and the pause have not changed.
- Skip a single unreadable audio device instead of aborting the whole check.
- launchd KeepAlive restarts the helper if it exits. A run lock keeps a second helper from enforcing at the same time.
- Leave output, output volume, and EQ unchanged.
- Change a Bluetooth connection only when the user asks. The running helper has no Bluetooth code path.
- Input-volume lock is optional and applies only to the preferred microphone.
- Do not record audio, request microphone permission, or use private APIs.
- Do not restart `coreaudiod` or change system Bluetooth settings.

macOS has no public API to freeze the default input or to disable a headset microphone. On the development Mac, `kAudioDevicePropertyIsHidden` and `kAudioDevicePropertyDeviceCanBeDefaultDevice` are read-only. Stereo Guard therefore restores the preferred input after a change. Paid tools that advertise Output Only still cannot stop every app from opening a headset mic.

## Policy

A device is blocked when it is a Bluetooth or Bluetooth LE input, an optional Continuity input, or a microphone the user chose to block. Preferred, fallback, and allow-listed microphones are never restored away. USB and other unblocked microphones are respected. If the preferred microphone is unavailable, the helper tries each fallback in order, then waits.

First setup prefers the built-in microphone, then the microphone in use, then the only other one, so a Mac without a built-in microphone can be set up.

Use Headset Microphone and the Meeting profile pause protection and select a headset microphone, preferring the current output's own. An iPhone microphone is never treated as a headset.

## Quality, clients, and Bluetooth

Playback quality is inferred from the current Bluetooth **output** device: stereo needs at least two output channels and a sample rate of 32 kHz or higher. The headset input can remain at 16 kHz while playback is still stereo, so input format is not used as the quality signal.

On macOS 14.2 and later, Core Audio process objects report which processes have an active input stream and which devices they use. Helper processes are reported as the app that owns them. "Pause until it quits" is offered only for an app whose exit can be noticed.

Paired devices come from `system_profiler -json`, whose keys do not change with the Mac's language. Devices are identified by an opaque ID derived from the hardware address, which stays inside the helper. Battery is read from `pmset -g accps`; on the development Mac that listing includes Zone Vibe 100.

## Limits

App-specific microphone selection can still open a headset mic. Call apps should use System Default or the preferred Mac microphone.

The App Intents are compiled but not listed in the Shortcuts app: that needs metadata generated by Xcode, and packages are built with Command Line Tools. `stereoguard://` links and AppleScript do not have this limit.

Any app on the Mac can open a `stereoguard://` link. Those links can pause protection or change a Bluetooth connection, but cannot change saved microphone rules.

Signed and notarized distribution remains future work.
