# Stereo Guard

Keep Bluetooth headphones in stereo on a Mac, and choose how strict that protection should be.

When a headset microphone becomes the Mac’s input, Bluetooth can drop into a lower-quality call mode. Stereo Guard switches the system microphone back to the MacBook, or to another microphone you choose. It works with Zone Vibe 100, AirPods, and other Bluetooth headsets.

The previous version of this project was **Zone Vibe Mic Guard**. Version 0.3.0 remains available as that earlier, Zone Vibe-only release.

## Why this exists

Bluetooth headphones have two listening modes:

- **Stereo**: higher-quality playback
- **Call mode**: lower quality, used when the headset microphone is active

macOS often selects a newly connected headset as both the speaker and the microphone. After that, music, videos, and games can sound thin until the headset microphone is unused again. Apple describes this in [If sound quality is reduced when using Bluetooth headphones with your Mac](https://support.apple.com/en-us/102217).

Stereo Guard keeps a microphone you choose selected so the headset can stay in stereo for listening.

## What you need

- A Mac with macOS 13 or newer
- Bluetooth headphones or a headset
- Your normal user account

No Apple Developer account, Python, or administrator password is required for the free install routes.

## What you can choose

Stereo Guard is meant to be adjustable:

- Pick the preferred microphone
- Add fallback microphones, used only when the preferred one is unavailable
- Always allow, or always block, a specific microphone
- Use the headset microphone now; this pauses protection and selects that mic
- Pause for 15 minutes, 30 minutes, 1 hour, or until you resume
- Block or allow Bluetooth headset microphones
- Block or allow the iPhone Continuity microphone
- Lock the preferred microphone’s input volume, if that device exposes a volume control
- Connect or disconnect a paired Bluetooth device
- Switch between Listening and Meeting profiles
- Pause until a call app quits
- Reconnect the last audio headset
- Open Settings for the less common choices, including custom shortcuts and menu login

The menu bar is the everyday place for these choices. The same options are available from Terminal, Shortcuts, and AppleScript.

## What Stereo Guard does

- Restores your preferred microphone when a blocked microphone becomes the Mac’s input
- Leaves speakers, output volume, and EQ unchanged
- Works with any Bluetooth or Bluetooth LE headset, not only Zone Vibe 100
- Respects USB and other microphones you have not chosen to block
- Shows **Stereo**, **Call**, **Paused**, or **Mic** in the menu bar, and says so when protection is not working
- Shows the headset battery level when macOS reports it
- Lists apps that are currently using a microphone
- Keeps a saved microphone visible after it disconnects
- Shows sample rate and channel count next to Stereo or Call
- Names the app that is using a microphone when playback drops to Call
- Warns when Call mode stays on after the preferred microphone is restored
- Can notify you when playback drops to Call or when the preferred microphone is restored, using Notification Center or a short on-screen notice
- Lets a Call notice pause protection, use the headset microphone, or keep protecting
- Warns when the current headset battery is low
- Starts at login and keeps running if the menu is closed

The helper command is still named `micguard`. That name is the background program Stereo Guard uses.

## What it cannot do

These limits are real, and Stereo Guard does not pretend otherwise:

- It cannot hide a headset microphone or mark a Bluetooth device Output Only. On this Mac, those Core Audio properties are read-only for a normal app.
- It cannot stop a call app that opens the headset microphone by name.
- It does not record audio or use the network.
- It changes a Bluetooth connection only when you ask it to connect or disconnect a device.

If sound is still thin, set the call app’s microphone to **System Default** or **MacBook Pro Microphone**.

## Install

### Download the installer

1. Download the latest installer from [Releases](https://github.com/Mariotutal/stereo-guard/releases). Until a newer package is published, the current public package may still be the earlier Zone Vibe Mic Guard 0.3.0 preview.
2. Open the package and install it.
3. Open **Stereo Guard** from the Applications folder in your home folder.
4. In the menu bar, choose **Enable**.

This preview is unsigned. If macOS blocks it, open **System Settings → Privacy & Security** and choose **Open Anyway**. [Apple’s instructions](https://support.apple.com/en-gb/102445).

### Homebrew

```sh
brew tap mariotutal/tap
brew install --build-from-source mariotutal/tap/zone-vibe-mic-guard
micguard install
```

The Homebrew formula name stays `zone-vibe-mic-guard` until a Stereo Guard release is published.

### Build from source

```sh
git clone https://github.com/Mariotutal/stereo-guard.git
cd stereo-guard
sh build.sh
.build/native/micguard install
```

More install details are in [docs/INSTALL.md](docs/INSTALL.md).

## Everyday use

Leave Stereo Guard running. The menu bar title is the current state:

- **Stereo**: Bluetooth playback is in the higher-quality mode
- **Call**: playback has dropped to call mode
- **Paused**: protection is off for now
- **Mic**: protection is on, and the current output is not a Bluetooth headset
- **Off**: the helper is not running, so nothing is protected
- **Update**: the helper is from another version; choose **Update Helper**
- **Check**: protection needs attention; the menu says why

Open the menu to see the current microphone, output device, headset battery when macOS reports it, apps using a microphone, and the choices above.

Keyboard shortcuts:

- **Control-Option-Command-P**: pause or resume protection
- **Control-Option-Command-H**: use the headset microphone

Those shortcuts can be changed in Settings. Settings can also assign a shortcut to connect or disconnect a Bluetooth device.

Shortcuts and AppleScript can use `stereoguard://pause`, `stereoguard://resume`, `stereoguard://listening`, `stereoguard://meeting`, `stereoguard://use-headset`, `stereoguard://reconnect`, and `stereoguard://settings`. `stereoguard://connect?name=NAME` and `stereoguard://disconnect?name=NAME` change one Bluetooth device. Other apps on the Mac can open these links too. AppleScript can also run `pause protection`, `start listening`, `start meeting`, `reconnect headset`, and `get playback`. AppleScript waits for the action and receives an error if it fails.

Closing the menu does not stop protection. The login helper keeps running.

## Update

Install the new version, quit the old menu, open Stereo Guard again, and choose **Update Helper**. Your settings are kept.

## If you already use Zone Vibe Mic Guard

Enable Stereo Guard from the new menu, or run `micguard install` from the new helper. Stereo Guard stops the older login item, keeps your preferred microphone if that choice is still valid, and then blocks Bluetooth headset microphones in general.

Your current Zone Vibe helper can stay installed until you choose to enable Stereo Guard.

## Terminal controls

```sh
micguard devices
micguard configure --preferred-input-uid 'PREFERRED_MIC_UID'
micguard configure --add-fallback-input-uid 'FALLBACK_MIC_UID'
micguard configure --add-allowed-input-uid 'HEADSET_MIC_UID'
micguard configure --block-continuity
micguard configure --lock-input-volume current
micguard use-headset
micguard listening
micguard meeting
micguard pause --minutes 30
micguard pause --until-app 'zoom.us'
micguard resume
micguard bluetooth
micguard connect --name 'DEVICE_NAME'
micguard disconnect --name 'DEVICE_NAME'
micguard reconnect
micguard status
```

Use the UID printed by `devices`. Device names can change; the UID is the stable identifier.

After a package install, the same commands live at:

```sh
"$HOME/Library/Application Support/StereoGuard/micguard" status
```

## Remove

From the menu bar, choose **Remove Helper**. This also deletes your Stereo Guard settings. Then move Stereo Guard from the home Applications folder to Trash.

From Terminal:

```sh
"$HOME/Library/Application Support/StereoGuard/micguard" uninstall
```

Uninstalling does not change the microphone or speakers that are currently selected.

## Privacy

Stereo Guard reads audio device names, paired Bluetooth device names, accessory battery levels reported by macOS, and which apps have an active microphone stream. It stores your microphone choices only on this Mac. It does not record sound, request microphone permission, or send data anywhere.

## License

[MIT](LICENSE)
