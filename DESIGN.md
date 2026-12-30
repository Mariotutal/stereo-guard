# Design decisions

## Product

Stereo Guard keeps Bluetooth playback in the higher-quality listening mode. It does that by restoring a preferred non-Bluetooth microphone when a Bluetooth headset becomes the system input. The first release was specialized to a Zone Vibe 100. The current design treats any Bluetooth or Bluetooth LE headset mic as the same problem. The GitHub repository is `stereo-guard`; version 0.3.0 remains the last Zone Vibe Mic Guard release.

The menu bar is the everyday interface. The login helper remains a separate background process so a closed or crashed menu cannot stop protection.

## Why native Swift

Swift calls Core Audio directly for device information, default-input changes, process objects, and notifications. Foundation supplies JSON, property-list serialization, files, and process execution. No third-party runtime is required.

## Architecture

```
Stereo Guard.app          menu bar, status, pause/resume, first-run enable
        |  status --json / pause / resume
        v
micguard LaunchAgent      enforcement, KeepAlive, wake and reconnect recovery
        |
        +-- Policy        pure decision from snapshot + configuration + pause
        +-- Quality       Bluetooth output stereo vs call-mode heuristic
        +-- Clients       which processes currently have an active input stream
        +-- Audio         Core Audio adapter
```

Enforcement never depends on the menu, the quality heuristic, or the client list. Those are diagnosis. If a heuristic is wrong, playback protection still works.

## macOS stability

- Event-driven Core Audio listeners, with a five-second fallback.
- Re-register listeners after wake and after a Core Audio service restart.
- Verify every microphone change and retry with capped backoff.
- Skip a single unreadable audio device instead of aborting the whole check.
- launchd KeepAlive restarts the helper if it exits. A run lock keeps a second helper from enforcing at the same time.
- Optional input-volume lock cannot delay microphone restoration.
- Menu status calls time out and do not freeze the menu bar.
- Leave output, output volume, and EQ unchanged.
- Change a Bluetooth connection only when the user asks to connect or disconnect a device.
- Input-volume lock is optional and applies only when the chosen microphone exposes a settable input volume.
- Do not record audio, request microphone permission, or use private APIs.
- Do not restart `coreaudiod` or change system Bluetooth settings.
- Process-object inspection is read-only and optional on older macOS.

macOS has no public API to freeze the default input or to disable a headset microphone. On the development Mac, `kAudioDevicePropertyIsHidden` and `kAudioDevicePropertyDeviceCanBeDefaultDevice` are read-only. Stereo Guard therefore restores the preferred input after a change. Paid tools that advertise Output Only still cannot stop every app from opening a headset mic.

Headset battery is read from `pmset -g accps` when macOS reports it. On this Mac that listing includes Zone Vibe 100. `system_profiler` omitted the same level. Battery is diagnosis only and is not used for enforcement.

## Policy

A device is blocked when it is a Bluetooth or Bluetooth LE input, an optional Continuity input, or an explicitly configured blocked UID. Preferred, fallback, and allow-listed microphones are never restored away. USB and other unblocked microphones are respected. If the preferred microphone is unavailable, the helper tries each fallback in order, then waits.

Pause lets the user keep a headset mic on purpose. Timed pauses expire automatically. `use-headset` pauses protection and selects a headset microphone.

Stable Core Audio UIDs are stored locally. Device names are used only for display. A saved microphone stays listed after it disconnects.

The menu bar app also owns global shortcuts, notices, the Settings window, Shortcuts actions, Shortcuts URLs, and AppleScript commands. Those controls call the helper. They do not enforce microphone policy themselves.

Call-mode diagnosis names the apps that currently have an input stream and says what to change in those apps. If Call mode stays on after the preferred microphone is restored, Stereo Guard reports that an app may have opened the headset microphone by name. Pause can last until a named app quits. Listening and Meeting profiles are helper commands: Listening resumes protection, and Meeting pauses protection and selects the headset microphone.

## Quality and clients

Playback quality is inferred from the current Bluetooth **output** device: stereo needs at least two output channels and a sample rate of 32 kHz or higher. The headset input can remain at 16 kHz while playback is still stereo, so input format is not used as the quality signal.

On macOS 14.2 and later, Core Audio process objects report which processes have an active input stream. Stereo Guard uses that list only to explain why sound may still be thin.

## Migration

Installing Stereo Guard copies a valid preferred-microphone choice forward and writes the new Bluetooth-wide rule. The older Zone Vibe Mic Guard login helper stays running until the new helper reports readiness. If the new install fails, the previous helper remains in place.

The menu login item is loaded after a successful install so the menu bar returns after login. Enforcement still does not depend on that menu process.

## Limits

App-specific microphone selection can still open a headset mic. Call apps should use System Default or the preferred Mac microphone. Signed/notarized distribution and a public Output Only API remain future work.
