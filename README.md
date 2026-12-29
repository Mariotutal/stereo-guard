# Zone Vibe Mic Guard

A small Mac helper that keeps the MacBook microphone selected when a Zone Vibe 100 headset connects.

When the headset takes over the Mac microphone, music and video can sound thinner. Mic Guard switches the system microphone back to the MacBook so playback stays in better quality. Speakers, volume, and EQ stay as they are.

## What you need

- A Mac with macOS 13 or newer
- A Zone Vibe 100
- Your normal user account

## Install

Pick one method. After setup, the helper starts when you log in.

### 1. Download the installer

This is the easiest option. No Terminal or developer tools are required.

1. Download [the v0.3.0 installer](https://github.com/Mariotutal/zone-vibe-mic-guard/releases/download/v0.3.0/ZoneVibeMicGuard-0.3.0-universal-preview-unsigned.pkg).
2. Open the package and install it.
3. Open **Zone Vibe Mic Guard** from the Applications folder in your home folder.
4. Connect the headset and click **Enable / Update**.

This preview is unsigned. If macOS blocks it, open **System Settings → Privacy & Security** and choose **Open Anyway**. [Apple’s instructions](https://support.apple.com/en-gb/102445).

Pause, resume, and removal are in that same window.

### 2. Homebrew

```sh
brew tap mariotutal/tap
brew install --build-from-source mariotutal/tap/zone-vibe-mic-guard
```

Connect the headset, then:

```sh
micguard install
micguard status
```

### 3. Build from source

Install Apple’s free Command Line Tools first if needed: `xcode-select --install`.

```sh
git clone --branch v0.3.0 --depth 1 https://github.com/Mariotutal/zone-vibe-mic-guard.git
cd zone-vibe-mic-guard
sh build.sh
.build/native/micguard install
.build/native/micguard status
```

Connect the headset before the first install.

More install, update, and checksum details are in [docs/INSTALL.md](docs/INSTALL.md).

## Everyday use

Leave the helper running. If macOS switches the microphone to the Zone Vibe 100, Mic Guard switches it back to the MacBook microphone.

To use the headset microphone on purpose, pause Mic Guard first. In the setup app, click **Pause**. From Terminal:

```sh
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" pause --minutes 30
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" resume
```

Homebrew users can run `micguard pause --minutes 30` and `micguard resume`.

Check status:

```sh
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" status
```

A healthy setup shows the MacBook microphone as the input and the Zone Vibe 100 as the output.

## If sound still seems thin

Mic Guard only changes the Mac’s default microphone. A call or recording app can still choose the headset mic on its own. In that app, set the microphone to **System Default** or **MacBook Pro Microphone**.

Also confirm:

- Sound output is **Zone Vibe 100**
- Sound input is **MacBook Pro Microphone**

## Uninstall

If you used the installer, open **Zone Vibe Mic Guard**, click **Remove Helper**, then move the app from the home Applications folder to Trash.

From Terminal:

```sh
"$HOME/Library/Application Support/ZoneVibeMicGuard/micguard" uninstall
```

Homebrew users can then run:

```sh
brew uninstall mariotutal/tap/zone-vibe-mic-guard
```

## License

[MIT](LICENSE)
