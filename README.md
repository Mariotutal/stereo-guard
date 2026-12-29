# Zone Vibe Mic Guard

Keep your Mac's built-in microphone selected when a Logitech Zone Vibe 100 reconnects over Bluetooth.

Using a Bluetooth headset's microphone can reduce music playback quality. This small local helper restores the MacBook microphone whenever the **system default input** becomes **Zone Vibe 100**.

## Behavior

- Watches Core Audio device and default-input changes, with a five-second fallback.
- Starts automatically at login through a per-user LaunchAgent.
- Restores only a Zone Vibe input selection; other microphones are respected.
- Leaves output device, volume, and Spotify EQ alone.
- Does not capture audio, access the network, or require administrator privileges.

The source matches the headset's device name and uses the built-in microphone's standard Core Audio UID. It contains no personal headset identifiers or home paths. If you renamed the headset, change the `Zone Vibe 100` name checks in `Sources/MicGuard.swift` before installing.

## Requirements

- macOS with a MacBook built-in microphone (`BuiltInMicrophoneDevice`).
- Xcode Command Line Tools (`xcode-select --install` if needed).
- Python 3, used only by the setup script; the running helper is a compiled Swift executable.

Tested locally on macOS 27.2.1 with a Zone Vibe 100. Earlier macOS versions have not been verified.

## Install

Clone this repository, open its folder in Terminal, and run:

```sh
python3 manage.py install
python3 manage.py status
```

Run as your normal user, without `sudo`. Installing again replaces the helper and restarts its login service.

The executable, source, documentation, and logs are installed in:

```text
~/Library/Application Support/ZoneVibeMicGuard/
```

The login service is registered at:

```text
~/Library/LaunchAgents/local.zonevibe.micguard.plist
```

macOS must allow this background item to run for automatic restoration to work.

## Check and troubleshoot

```sh
python3 manage.py status
tail -n 20 "$HOME/Library/Application Support/ZoneVibeMicGuard/helper.log"
```

Disconnect and reconnect the headset. The input should return to **MacBook Pro Microphone**, and output should remain **Zone Vibe 100**. Restoration normally follows the device notification; the fallback may take about five seconds.

Apps explicitly configured to use the headset mic can bypass the system default. Choose **System Default** or **MacBook Pro Microphone** in those apps. The helper is not a global microphone lock and does not alter app-specific choices.

## Uninstall

From the cloned repository:

```sh
python3 manage.py uninstall
```

If you no longer have the clone:

```sh
launchctl bootout "gui/$(id -u)/local.zonevibe.micguard"
rm "$HOME/Library/LaunchAgents/local.zonevibe.micguard.plist"
rm -r "$HOME/Library/Application Support/ZoneVibeMicGuard"
```

## Build and stage without changing system settings

```sh
python3 manage.py install --stage-root /tmp/micguard-test-home
```

This compiles the source and generates a test installation without activating a login service. The binary also supports `--status` for inspection and `--once` to restore a currently selected Zone Vibe input. `--test-zone-input` deliberately selects the headset mic to test a running helper; it changes the system input.

## References

- [Apple: reduced sound quality when using Bluetooth headphones](https://support.apple.com/en-ie/102217)
- [Core Audio default input device](https://developer.apple.com/documentation/coreaudio/kaudiohardwarepropertydefaultinputdevice)

## License

[MIT](LICENSE) — Copyright (c) 2026 Mariotutal.
