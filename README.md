# Stereo Guard

Keep Bluetooth headphones in stereo on a Mac.

When a headset microphone becomes the Mac’s input, Bluetooth can drop into a lower-quality call mode. Stereo Guard switches the system microphone back to the MacBook, or to another microphone you choose. It works with Zone Vibe 100, AirPods, and other Bluetooth headsets.

The previous version of this project was **Zone Vibe Mic Guard**. Version 0.3.0 remains available as that earlier, Zone Vibe-only release. Stereo Guard 0.4.0 is the current product.

## Why this exists

Bluetooth headphones have two listening modes:

- **Stereo**: higher-quality playback
- **Call mode**: lower quality, used when the headset microphone is active

macOS often selects a newly connected headset as both the speaker and the microphone. After that, music, videos, and games can sound thin until the headset microphone is unused again. Apple describes this in [If sound quality is reduced when using Bluetooth headphones with your Mac](https://support.apple.com/en-us/102217).

Stereo Guard keeps your preferred microphone selected so the headset can stay in stereo for listening.

## What you need

- A Mac with macOS 13 or newer
- Bluetooth headphones or a headset
- Your normal user account

No Apple Developer account, Python, or administrator password is required for the free install routes.

## What Stereo Guard does

- Restores your preferred microphone when a Bluetooth headset microphone becomes the Mac’s input
- Leaves speakers, volume, and EQ unchanged
- Works with any Bluetooth or Bluetooth LE headset, not only Zone Vibe 100
- Respects USB and other non-Bluetooth microphones
- Shows **Stereo**, **Call**, **Paused**, or **Mic** in the menu bar
- Lists apps that are currently using a microphone
- Starts at login and keeps running if the menu is closed

The helper command is still named `micguard`. That name is the background program Stereo Guard uses.

## What it does not do

- It does not record audio
- It does not use the network
- It does not change Bluetooth connections
- It cannot freeze the Mac’s microphone choice or disable a headset microphone; macOS has no public API for that
- It cannot stop a call app that opens the headset microphone by name

If sound is still thin, set that app’s microphone to **System Default** or **MacBook Pro Microphone**.

## Install

### Download the installer

1. Download the latest installer from [Releases](https://github.com/Mariotutal/stereo-guard/releases). Until a 0.4.0 release is published, the current public package is the earlier Zone Vibe Mic Guard 0.3.0 preview.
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

The Homebrew formula name stays `zone-vibe-mic-guard` until a Stereo Guard release is published. After that, the formula will be updated to the new product.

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

Open the menu to see the current microphone, output device, and any apps using a microphone.

To use the headset microphone on purpose, choose **Pause 30 minutes** or **Pause until I resume**.

Closing the menu does not stop protection. The login helper keeps running.

## If you already use Zone Vibe Mic Guard

Enable Stereo Guard from the new menu, or run `micguard install` from the new helper. Stereo Guard stops the older login item, keeps your preferred microphone if that choice is still valid, and then blocks Bluetooth headset microphones in general.

Your current Zone Vibe helper can stay installed until you choose to enable Stereo Guard.

## Choose a different microphone

```sh
micguard devices
micguard configure --preferred-input-uid 'PREFERRED_MIC_UID_FROM_DEVICES'
```

Use the UID printed by `devices`. Device names can change; the UID is the stable identifier.

## Pause, status, and removal

From Terminal, after install:

```sh
"$HOME/Library/Application Support/StereoGuard/micguard" status
"$HOME/Library/Application Support/StereoGuard/micguard" pause --minutes 30
"$HOME/Library/Application Support/StereoGuard/micguard" resume
"$HOME/Library/Application Support/StereoGuard/micguard" uninstall
```

From the menu bar, choose **Remove Helper**, then move Stereo Guard from the home Applications folder to Trash.

Uninstalling does not change the microphone or speakers that are currently selected.

## Privacy

Stereo Guard reads audio device names and which apps have an active microphone stream. It stores the preferred microphone identifier only on this Mac. It does not record sound, request microphone permission, or send data anywhere.

## Limits

- A call app can still open the headset microphone directly
- If the preferred microphone is unplugged or unavailable, Stereo Guard waits instead of guessing another one
- The Stereo / Call indicator is a reading of the current Bluetooth output format; protection itself does not depend on that reading
- The unsigned preview may need a one-time Open Anyway approval
- Signed and notarized distribution is future work

## License

[MIT](LICENSE)
