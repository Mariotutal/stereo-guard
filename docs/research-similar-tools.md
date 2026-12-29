# Similar tools: Bluetooth headset mic vs playback quality on macOS

Research date: 29 December 2026.

This note covers macOS (and, where relevant, non-macOS) tools that address the same problem as Zone Vibe Mic Guard: when a Bluetooth headset microphone becomes the system input, playback quality drops because the link leaves the high-quality listening path and enters a two-way call path.

Sources are limited to owning primary pages: Apple Support, vendor manuals and help centers, official product sites, and GitHub READMEs. Where a README is thin, a few claims are taken from the project’s own source files and labeled as such. Secondary write-ups, Reddit, and Stack Exchange are not used as evidence.

This research was collected against the earlier Zone Vibe Mic Guard. The current product in this repo is Stereo Guard: it restores a preferred non-Bluetooth microphone when any Bluetooth headset takes system input, leaves output alone, shows Stereo/Call mode in the menu bar, and can list apps using a microphone. See [README.md](../README.md) and [DESIGN.md](../DESIGN.md).

## The problem, as Apple states it

Apple’s support article **If sound quality is reduced when using Bluetooth headphones with your Mac** describes the symptom and the cause without naming Bluetooth profiles:

- If you listen with Bluetooth headphones and then open an app that uses the headphones’ microphone, **audio quality and volume are reduced**. Static or popping can appear.
- Bluetooth has **two modes**: one for higher-quality listening, and one for speaking through the microphone and listening at the same time. When Bluetooth switches to the second mode, quality stays reduced until the microphone is no longer in use.
- Apple’s user-facing recovery is: quit apps that use the headset mic (video conferencing, chat); close System Settings / Sound if that pane is showing; if quality is still reduced, reselect the headphones by switching to internal speakers and then back to the Bluetooth device.

Source: [Apple Support 102217](https://support.apple.com/en-us/102217) (published 23 April 2025).

Apple’s article does **not** name A2DP, HFP, SCO, AAC, or SBC. Those names appear in vendor and project documentation below. Apple also does **not** document a system setting that prevents a Bluetooth headset from becoming the default input.

## Mechanism families

Tools in this space cluster into a few mechanisms. None of the macOS sources below claim they can carry the headset’s own Bluetooth microphone and high-quality stereo playback at the same time.

| Mechanism | What it does | Typical tools |
| --- | --- | --- |
| Restore / pin default input | After macOS (or an app) changes the default input, set it back to a preferred non-headset mic | Most open-source guards; AirBuddy Audio Input Lock; ToothFairy after connect |
| Disable / hide headset input | Tell macOS not to use the headset microphone, or mark the Bluetooth device output-only | ToothFairy “Improve sound quality…”, SoundSource 6 Output Only |
| Toggle headset mic | Turn a connected headset’s microphone input on or off | AirBuddy Toggle Mic Input |
| Per-app input | User (or the app) selects a different mic inside Zoom, Meet, etc. | Apple’s recovery path; many READMEs tell users to set apps to System Default |
| Codec / profile force | Directly select AAC/A2DP or disable HFP | Not claimed by the macOS tools reviewed; MagicPods Auto disable HandsFree is a Windows feature |
| Sample-rate matching | Change the output device’s sample rate to match a track | LosslessSwitcher (different problem) |

Most restore-default tools document the same limit: they change the **system default** input. An app that opens the headset mic by name can still trigger the low-quality path.

## Commercial macOS tools

### ToothFairy (C-Command)

**1. Problem they claim to solve.** macOS normally uses the SCO or SBC codec when it expects the Bluetooth device’s microphone to be used. That is appropriate for a VoIP call, but lower quality than a listen-only codec such as AAC when the user only wants music, video, or a game.

**2. Mechanism.** Per-device checkbox **Improve sound quality by disabling audio input from device**. ToothFairy “will tell macOS not to use the device’s microphone,” which lets macOS use the higher-quality output codec. Version history also describes restoring the previous or built-in input after a device connects. This is **disable headset input / restore default input at connect time**, not a documented continuous lock against later app-driven switches. Recovery after an app override is **disconnect and reconnect** the device.

**3. Feature list (relevant plus surrounding product).** Menu-bar connect/disconnect per Bluetooth device; battery status; per-device hotkeys; launch at login; hide Dock icon; shell scripts on connect/disconnect; AppleScript; the sound-quality checkbox under Advanced. Requirements: macOS 10.13 and later. Distributed via the Mac App Store and Setapp.

**4. UX.** Menu bar icons per device; settings window; Advanced sheet for the sound-quality option. No CLI is documented. No pause timer is documented. Fallback input is described in 2.8.6: with multiple Bluetooth devices, ToothFairy prefers the built-in microphone or a previous device rather than another device the user told it not to use. No A2DP/HFP quality indicator is documented. No identification of the offending app is documented.

**5. Limits they admit.**

- Calls and Siri still need audio input. Depending on the app, macOS may use the Mac’s internal mic (Siri), another Bluetooth mic that was not disabled, or the Bluetooth device’s own mic (FaceTime), switching to SCO and **overriding** ToothFairy’s System Settings change.
- After that happens, the user disconnects and reconnects via ToothFairy to return to AAC.
- The option is per device; another Bluetooth device without the option can still be used as input.
- HomePod is not supported (not a Bluetooth audio device).

**6. Sources.**

- [ToothFairy product page](https://c-command.com/toothfairy/)
- [Manual](https://c-command.com/toothfairy/manual)
- [§4.7 Improve sound quality by disabling audio input from device](https://c-command.com/toothfairy/help/improve-sound-quality-b)
- [ToothFairy 2.8.8 manual PDF](https://c-command.com/downloads/manual/ToothFairyManual-2.8.8.pdf)

### SoundSource 6 Output Only (Rogue Amoeba)

**1. Problem they claim to solve.** When AirPods (or other Bluetooth devices) connect, macOS selects them as both default output and default input. Activating the AirPods microphone switches them to **headset mode**, which reduces output sample rate so input and output share the same bandwidth, and therefore reduces audio quality.

**2. Mechanism.** In the Audio Devices window, Bluetooth devices that support both input and output get a **Mode** dropdown: **Input & Output** or **Output Only**. Output Only “will prevent the AirPods microphone from being used as an input device.” The user must use another input, such as the built-in or an external microphone. The manual also says Output Only can improve quality by using higher-quality codecs. This is **disable headset mic / output-only mode**, plus SoundSource’s broader device control. Hiding a device is a separate feature: SoundSource “will also attempt to prevent the device from being used as the Mac’s default input, default output, or sound effects device.”

**3. Feature list (product, not only Output Only).** Menu-bar audio control; per-app volume, output, and effects; system input/output/sound-effects controls; Audio Devices window (volume, sample rate, locks, shortcuts); Preferred Device Order; Quick Configs; hide devices; Output Only for Bluetooth; Shortcuts; Super Volume Keys; AirPlay. SoundSource 6 requires macOS 15 or later and is listed as compatible with macOS 15, 26, and 27.

**4. UX.** Lives in the menu bar. Output Only is set in Audio Devices (gear menu or Cmd-Shift-D). 6.1.0 added a more prominent help message when a Bluetooth device is Output Only. No CLI is documented. No timed pause specific to Output Only is documented; the user can switch Mode back to Input & Output. Preferred Device Order can choose fallback inputs/outputs. No A2DP/HFP indicator is documented for this feature. Recent Noise Indicator names apps that produce **output** audio, not apps that opened a headset mic.

**5. Limits they admit.**

- Output Only requires a different microphone for input.
- Bluetooth access is optional but needed for full Bluetooth device control; without it, Bluetooth devices are not shown in SoundSource.
- ARK plugin, system audio access, and microphone access are required for SoundSource to operate.
- Release notes record regressions: Output Only preference not always applied (fixed in 6.0.4); Output Only not respected by Quick Configs (fixed in 6.0.2); Output Only devices incorrectly listed in input Preferred Device Order (fixed in 6.2.0).

**6. Sources.**

- [Using AirPods as an output-only device](https://www.rogueamoeba.com/support/knowledgebase/?showArticle=SoundSource-AirPods-Output-Only)
- [SoundSource Manual — Audio Devices](https://www.rogueamoeba.com/support/manuals/soundsource/?page=audio-devices)
- [SoundSource Manual — Menu Bar Controls](https://www.rogueamoeba.com/support/manuals/soundsource/?page=menu-bar-controls)
- [SoundSource Manual — Permissions](https://www.rogueamoeba.com/support/manuals/soundsource/?page=permissions)
- [What’s New in Version 6](https://rogueamoeba.com/soundsource/whatsnew.php)
- [SoundSource product page](https://www.rogueamoeba.com/soundsource/)
- [Release notes](https://rogueamoeba.com/support/releasenotes/?product=SoundSource)
- [Current Software Status](https://www.rogueamoeba.com/status/)

### AirBuddy 3: Audio Input Lock and Toggle Mic Input

**1. Problem they claim to solve.** Audio Input Lock keeps the Mac on a chosen microphone when another app, Control Center, or System Settings tries to switch input. Toggle Mic Input turns a connected headset’s microphone on or off. The help center presents both as ways to control microphone input. AirBuddy 3 dropped Connection Modes; recreating “change the mic when AirPods connect” is now a Shortcuts automation.

**2. Mechanism.**

- **Audio Input Lock:** restore / pin a preferred input, with an optional fallback when the preferred device is unavailable. This is default-input enforcement, not a documented codec force.
- **Toggle Mic Input:** turn a **supported** headset’s microphone input on or off via shortcut or Shortcuts. The help pages do not describe the Core Audio or Bluetooth API used.

**3. Feature list (relevant).** Settings → Audio → Lock audio input; preferred and fallback input; keyboard shortcut to toggle the lock; Shortcuts action **Set Audio Input Lock**; optional Action HUD notification when a user-initiated switch is blocked; shortcut **Toggle Mic Input**; Shortcuts actions to configure headset audio; AppleScript (off by default) including toggling mic input or Audio Input Lock. AirBuddy 3 requires macOS 14+, Intel or Apple silicon, Bluetooth Low Energy.

**4. UX.** Settings UI, global shortcuts, Shortcuts, AppleScript, Action HUD. No CLI is documented. Pause is “turn Lock audio input off” or the toggle shortcut; no timed pause is documented. Fallback input is documented. Clicking a lock notification can allow the change. No A2DP/HFP quality indicator is documented. Notifications are **not** shown for every automatic route change; they target user-initiated changes from Control Center or System Settings.

**5. Limits they admit.**

- Toggle Mic Input works “while a supported headset is connected.” Headset support is strongest for Apple/Beats chips; third-party headsets get limited information and controls that macOS exposes. The mic-toggle page does not list Zone Vibe or other Logitech models.
- Audio Input Lock notifications skip most automatic route changes.
- Connection Modes from AirBuddy 2 are gone; connect-time mic changes need a personal automation.
- AppleScript access is off by default.

**6. Sources.**

- [How to use Audio Input Lock](https://support.airbuddy.app/articles/how-to-use-audio-input-lock/)
- [How to control microphone input with AirBuddy](https://support.airbuddy.app/articles/how-to-enable-disable-microphone-input-using-airbuddy/)
- [Shortcuts actions](https://support.airbuddy.app/articles/how-to-use-the-shortcuts-actions-provided-by-airbuddy/)
- [AppleScript](https://support.airbuddy.app/articles/how-to-automate-airbuddy-with-applescript/)
- [Minimum system requirements](https://support.airbuddy.app/articles/what-are-the-minimum-system-requirements-for-airbuddy/)
- [Which headsets are supported](https://support.airbuddy.app/articles/which-headsets-are-supported-by-airbuddy/)
- [AirBuddy product page](https://airbuddy.app/)

## Open-source and near-clone tools named in the brief

### InputDeviceGuard (Pototoooo)

**1. Problem.** macOS may choose a newly connected Bluetooth headset as default input. An app that initializes an input engine can then switch the headset from stereo A2DP to HFP/SCO call mode, reducing output quality even when the user did not choose the headset mic.

**2. Mechanism.** Keep default **input** on the physical Mac microphone. Never change default **output**. Restore default input via Core Audio. Enforcement does not depend on the HFP heuristic.

**3. Features.** Menu-bar app; Core Audio default-input and device-list watching; built-in mic identified by transport and stable UID; immediate reaction plus brief retries; A2DP/HFP quality indicator; temporary headset-mic allow for 15 minutes, one hour, or the login session; `SMAppService` login item; shortcuts to Sound settings, Login Items, logs, uninstall; recoverable uninstall to Trash; duplicate-instance prevention. macOS 13+. Source install compiles locally and ad-hoc signs. MIT.

**4. UX.** Menu bar (README says UI labels are currently Simplified Chinese). CLI-style flags: `--status`, `--login-status`, `--once`. Logs under `~/Library/Logs/InputDeviceGuard/`. Pause is the timed “Temporarily Use Headset Microphone” options. Fallback mics are not documented; the preferred input is the built-in Mac mic. Quality indicator is documented, based on Bluetooth output channel count and nominal sample rate, described as a status heuristic. Offending-app identification is not documented.

**5. Limits they admit.** Requires Xcode or Command Line Tools to install from source. UI currently Simplified Chinese. HFP/SCO detection is a heuristic. Does not record audio or request microphone permission.

**6. Sources.** [github.com/Pototoooo/InputDeviceGuard](https://github.com/Pototoooo/InputDeviceGuard) README.

### MicLock (WantbeFree)

**1. Problem.** macOS switching input to a Bluetooth headset mic can force low-quality two-way headset mode, making music, calls, games, and meetings sound compressed or telephone-like. Named cases include AirPods, Sony WH-1000XM, reconnect after sleep, and USB/XLR mics disappearing after sleep.

**2. Mechanism.** Watch Core Audio default input; restore Primary, then Fallback 1–3, then a safe non-wireless input. Does **not** alter Bluetooth codecs or process microphone audio. FAQ: macOS and meeting apps can still change default input, so MicLock watches and reapplies preferred order rather than “just disabling” the headset mic.

**3. Features.** Menu-bar app; live input level and volume while the menu is open; mute/unmute; debounce during Bluetooth reconnects; wake refresh; Refresh Devices; Revive Audio (`killall coreaudiod` with admin approval); saved disconnected devices kept by UID; launch at login. macOS 13+, Apple Silicon. Developer ID signed and notarized. Homebrew cask. README license section says MIT; GitHub metadata in search results also showed The Unlicense — the README is the owning project statement used here.

**4. UX.** Menu bar, no Dock icon. No CLI documented. No timed pause documented. Three fallback slots plus safe non-wireless fallback. No A2DP/HFP indicator documented. Troubleshooting tells the user to confirm the active input is not the headset mic. Does not name the offending app.

**5. Limits they admit.** Does not improve Bluetooth microphone quality. Apple Silicon only. Input volume slider disabled if the device exposes no Core Audio volume. Hardware mute / phantom power are separate from Core Audio mute. Menu-bar icon can be hidden by macOS 26 menu-bar settings. Live level meter requires microphone access because it samples input while the menu is open (samples discarded).

**6. Sources.**

- [github.com/WantbeFree/MicLock](https://github.com/WantbeFree/MicLock) README
- [MicLock landing page](https://wantbefree.github.io/MicLock/)

### MicGuard (pszypowicz)

**1. Problem.** Bluetooth audio devices such as AirPods taking over the default microphone on macOS.

**2. Mechanism.** Menu-bar app watches default input through Core Audio and switches back to the preferred microphone. Restore default input. No CLI.

**3. Features.** Auto mode (default) and Manual mode; optional fallback microphone; Launch at Login; hideable menu-bar icon; Settings shows default input and output; English, Polish, Swedish; settings in `cz.szypowi.micguard` defaults; status distributed notification for integrations such as SketchyBar; unified logging. macOS 15+ on Apple Silicon. Homebrew, DMG, or source. Release builds Developer ID signed and notarized. MIT.

**4. UX.** Menu bar + Settings window. No command-line tool (explicit). No timed pause documented; quitting stops enforcement. Fallback mic documented. No A2DP/HFP indicator documented. No offending-app identification documented. Auto mode treats a post-settle switch to an already-connected input as the user’s choice and saves it as preferred.

**5. Limits they admit.** Preferred mic missing: keeps watching; pick a fallback to protect input meanwhile. Device rename: treated as disconnected until picked again. Duplicate Core Audio events on Bluetooth connect/disconnect are normal. `LSMultipleInstancesProhibited` does not apply if the binary is started directly. No files to edit and no CLI.

**6. Sources.** [github.com/pszypowicz/MicGuard](https://github.com/pszypowicz/MicGuard) README.

### HiFi Guard (jaretcaceres)

**1. Problem.** When any app opens a Bluetooth headset microphone, macOS switches the headset from A2DP (stereo, 44.1/48 kHz) to HFP (mono, 16 kHz). Music or game audio becomes muffled and mono.

**2. Mechanism.** Routing policy: never auto-select a Bluetooth mic. If the headset has a USB base/dongle, prefer USB for output and mic. If Bluetooth-only, keep A2DP and move the mic to the best other input (USB or built-in). Also sets highest sample rate on wired/USB devices. Restore / prefer non-Bluetooth (or USB twin) routes.

**3. Features.** Device priority lists; identify the app forcing the Bluetooth mic; HUD on every change; global hotkey ⌃⌥⌘H; launch at login; Liquid Glass menu on macOS 26+; event-driven Core Audio, no polling. macOS 14+, Apple silicon or Intel. Release may be unnotarized. MIT. Rust.

**4. UX.** Menu bar, HUD, hotkey. `--state` prints menu state as JSON; not a full user CLI. Hotkey toggles the guard. Fallback is “best other input” / priority lists. Quality is implied by A2DP vs call mode in the problem statement; a dedicated quality badge is not listed in the README feature bullets. **Identifies the offending app** (example: Discord with a hard-coded input) and how to fix it.

**5. Limits they admit.** Bluetooth Classic has no profile that carries stereo audio and a microphone together. LE Audio can, but both Mac and headset must support it. Headset mic over Bluetooth means call mode. USB base/dongle is the path if the headset mic is required. Release not notarized yet.

**6. Sources.** [github.com/jaretcaceres/hifi-guard](https://github.com/jaretcaceres/hifi-guard) README.

### Switcher (Bobronium)

**1. Problem.** Bluetooth lacks bandwidth for high-quality audio and microphone input together. Connecting AirPods may switch the system to HFP, which is lower quality than A2DP.

**2. Mechanism.** README: automatically switch sound input to a non-Bluetooth microphone when AirPods connect. Restore default input.

**3. Features (README).** Homebrew or DMG; ad-hoc signature; launch at login. The README does not list further controls.

**4. UX.** README does not document menu bar, CLI, notifications, pause, fallback, quality indicator, or offending-app identification. **Source inspection** of `Switcher/SwitcherApp.swift` (not the README) shows a `MenuBarExtra` with Enable toggle, a switch counter, and Quit; monitoring polls now-playing elapsed time every 0.5 s via private MediaRemote and calls `switchToBuiltInMic()`; preferred-device helpers exist in code but the menu UI shown does not expose a device picker. Treat source findings as implementation evidence, not README claims.

**5. Limits they admit (README).** Manual Sound-settings fix does not persist. Ad-hoc signature requires allowing the app in System Settings. README does not document app-override limits.

**6. Sources.**

- [github.com/Bobronium/Switcher](https://github.com/Bobronium/Switcher) README
- [SwitcherApp.swift](https://github.com/Bobronium/Switcher/blob/main/Switcher/SwitcherApp.swift) (source; UX details not in README)

### Steadymic (mAu888)

**1. Problem.** When macOS switches output to a headset with a microphone (AirPods or other Bluetooth headphones) and also switches input to the headset mic, playback drops to a low-quality call codec. Keeping input on another device keeps playback at full quality and saves headset battery because the headset does not send audio back.

**2. Mechanism.** Force default input to a chosen microphone, or to an ordered fallback chain. Restore / pin default input.

**3. Features (README).** Menu-bar app; pick forced input or fallback chain; compiled releases; build requires macOS 14+; tests via Xcode or `swift test`. GitHub license file is The Unlicense. The repo is a fork (GitHub metadata).

**4. UX.** README: menu bar. **Source inspection** of `MenuContent.swift` and `SteadymicApp.swift`: Pause toggle; device list; Advanced fallback editor; hide menu-bar icon; Settings; filled vs outline mic icon; tooltip status including paused / failed switch / forcing device; disconnected device shown as not connected, with stand-in device text. `OverrideNotificationCenter.swift` exists; notification copy was not fully reviewed. No CLI in README. No A2DP/HFP indicator in README. No offending-app identification in README.

**5. Limits they admit (README).** README does not list operational limits beyond the Bluetooth call-codec problem. Source UI shows a failed-switch message and “no input to use until reconnect.”

**6. Sources.**

- [github.com/mAu888/Steadymic](https://github.com/mAu888/Steadymic) README
- [MenuContent.swift](https://github.com/mAu888/Steadymic/blob/master/Steadymic/MenuContent.swift)
- [SteadymicApp.swift](https://github.com/mAu888/Steadymic/blob/master/Steadymic/SteadymicApp.swift)

### AutoMicLock (BFMIX)

**1. Problem.** Connecting Bluetooth headphones makes macOS switch both output and input to that device. Activating the headset mic forces HFP/HSP, muffling playback.

**2. Mechanism.** If macOS switches input to the Bluetooth headset, force input back to the Mac’s built-in microphone. Restore default input to built-in. README says it sets the `kAudioDeviceTransportTypeBuiltIn` device via Core Audio.

**3. Features.** Auto-switch prevention; launch at login; Sparkle auto-updates; Core Audio event listeners; `SMAppService`. DMG or curl install script. MIT. Website linked from README.

**4. UX.** Menu bar; click the icon to enable the lock. No CLI documented. No timed pause documented. No fallback mics documented (built-in only). No quality indicator documented. No offending-app identification documented.

**5. Limits they admit.** Network use is limited to update checks. README does not document app-level mic overrides. Claims “permanently selected” built-in mic; no USB-mic preference is documented.

**6. Sources.** [github.com/BFMIX/AutoMicLock](https://github.com/BFMIX/AutoMicLock) README.

### tws-mic-switcher (whoavidwivedi)

**1. Problem.** When Bluetooth headphones connect, macOS routes both default output and default input to the device. When an app accesses the microphone, the link drops from A2DP stereo to HFP/SCO; the README states 16 kHz mono output in HFP.

**2. Mechanism.** Hold default input on the Mac’s built-in microphone when Bluetooth headphones connect. Restore default input. Output is never altered.

**3. Features.** Connect-time routing; re-check at daemon start, wake, and reconnect; respect a deliberate Bluetooth-mic selection until the device reconnects; event-driven Core Audio + IOKit power notifications; USB mics left untouched; silent launchd daemon; optional menu bar via `tws-mic-switcher menubar`. CLI: `status`, `switch`, `disable`/`enable`, `update`, logs. Apple Silicon `arm64` binary per README. Local Swift compile. MIT. LaunchAgent.

**4. UX.** Headless by default, no notifications. Optional menu bar. CLI pause is `disable` / `enable` (not timed). Built-in mic only; USB left alone rather than used as fallback. No quality indicator documented. No offending-app identification documented.

**5. Limits they admit.** Manual Bluetooth-mic selection is respected until reconnect. README claim that holding built-in input means “macOS never activates the Bluetooth headset microphone profile” is stronger than Apple’s article, which ties the quality drop to **use** of the headset mic; this note records the claim without treating it as Apple documentation. `arm64` only per technical details. Older LaunchAgent path bug on v1.1.0 and earlier.

**6. Sources.** [github.com/whoavidwivedi/tws-mic-switcher](https://github.com/whoavidwivedi/tws-mic-switcher) README.

### Mic Lock (prof2k/mic-lock)

**1. Problem.** AirPods and other Bluetooth headsets sound worse when their mic becomes active. The README cites Apple’s two-mode description and Bluetooth SIG A2DP vs HFP.

**2. Mechanism.** User chooses one input; the app restores it whenever macOS or another app changes the default input. Restore / pin default input.

**3. Features.** Enforcement starts when an input is selected; background agent survives closing the visible app; optional menu-bar icon; optional Open at login; if the selected input disconnects, wait and restore when it returns. Apple silicon, macOS 13+. Ad-hoc signed beta, not notarized. Does not record audio; no microphone-recording permission.

**4. UX.** App window plus optional menu-bar icon. No CLI documented. No timed pause documented. No fallback chain documented (waits for the selected device). No quality indicator documented. No offending-app identification documented.

**5. Limits they admit.** First launch may need Open Anyway. Helper may appear under Login Items. README does not document per-app headset-mic overrides.

**6. Sources.** [github.com/prof2k/mic-lock](https://github.com/prof2k/mic-lock) README.

### MicLock for macOS (jusin-lab / liuzhengyi) — similarly named clone

Not in the original name list, but it uses the MicLock name and the same restore-input approach.

**1. Problem.** AirPods becoming default input on reconnect activates the Bluetooth hands-free path and can reduce playback quality.

**2. Mechanism.** Continuously restore preferred microphone; do not change output. Polls Core Audio default input every two seconds.

**3. Features.** Menu bar; badges for built-in / AirPods-Bluetooth / other / unavailable; CLI (`mic-status`, `mic-list`, `mic-pick`, `mic-set`, `mic-fix`, `mic-off`, `mic-on`, `mic-quit`, `mic-start`, logs); two per-user LaunchAgents; SwitchAudioSource dependency for source install. macOS Tahoe 26+, Apple Silicon. Ad-hoc signed, not notarized. MIT.

**4. UX.** Menu bar + CLI. Pause via `mic-off` / outlined mic icon. No timed pause documented. No fallback chain documented. Badges show current input class, not an A2DP/HFP codec readout. No offending-app identification. README: apps that select their own mic can override; set those apps to System Default.

**5. Limits they admit.** Only global default input. Tahoe 26+ and Apple Silicon. Community build not notarized. Polling every two seconds.

**6. Sources.** [github.com/liuzhengyi/miclock-macos](https://github.com/liuzhengyi/miclock-macos) README (also published as jusin-lab/miclock-macos).

## Other notable similar tools

### AirPods Sound Quality Fixer (milgra)

The widely cited original menu-bar fixer. Forces default input to the built-in mic (or a user-selected input) so macOS does not mix down output; claims battery benefit because AirPods need not send audio back. Menu bar. README is short: no pause, CLI, quality indicator, or app identification. Last compiled release linked from the README is 1.0. Vendor page `milgra.com/airpods-sound-quality-fixer.html` returned 404 on 29 December 2026.

Sources: [github.com/milgra/airpodssoundqualityfixer](https://github.com/milgra/airpodssoundqualityfixer) README.

### AirPodsSanity (Gaulomatic)

Inspired by AirPods Sound Quality Fixer. User marks one or more output devices as “AirPods.” When those come online, the selected input or the current system input is maintained. Restore / hold input. DMG install; quarantine `xattr` workaround. README is intentionally thin on UX, pause, fallbacks, and limits. Windows is unsupported.

Sources: [github.com/Gaulomatic/AirPodsSanity](https://github.com/Gaulomatic/AirPodsSanity) README.

### PodFidelity (adrbn)

Positions itself as a maintained successor to AirPods Sound Quality Fixer. When Bluetooth headphones are both output and input, switch input to the built-in mic (or a physical USB/Thunderbolt mic; virtual last; if the headset is the only mic, do nothing). Menu bar; one-click mic picker; “Keep AirPods in Hi-Fi” toggle; hide menu-bar icon; launch at login; update check. Acts only when Bluetooth is both output and input; deliberate choices otherwise left alone. macOS 13+. Unsigned. MIT. Limit: while protection is on, calls use the Mac/chosen mic; turn Hi-Fi off to use the AirPods mic.

Sources: [github.com/adrbn/podfidelity](https://github.com/adrbn/podfidelity) README.

### MicKeeper (fratayaydn)

When input switches to AirPods/Bluetooth or an iPhone Continuity mic, switch back to the previous real mic or the built-in one. Optional pinned mic (also how to use AirPods on purpose). Optional input-level lock. Settings window shows current mic, level, and intervention count. No menu-bar icon. `mickeeperd --status` CLI. Apple silicon, macOS 13+. Developer ID signed and notarized. Limits: apps that pick AirPods internally still use them; macOS reports a user switch to AirPods the same as an automatic one, so MicKeeper switches back unless the user picks AirPods in MicKeeper.

Sources: [github.com/fratayaydn/mickeeper](https://github.com/fratayaydn/mickeeper) README.

### NoMicSwitch (marks-zyz)

Headless daemon. Pins default input to built-in mic or a UID-selected device; optionally locks input volume (default 100%). Event-driven Core Audio. Pause by stopping the LaunchAgent / `brew services`. Limit stated: macOS has no API to lock default input, so the tool reverts rather than prevents; while running, the user cannot pick another mic without pausing. Also handles Continuity iPhone mic. Public domain (Unlicense).

Sources: [github.com/marks-zyz/NoMicSwitch](https://github.com/marks-zyz/NoMicSwitch) README.

### InputGuard (thisisjsimon)

Restores preferred input when macOS switches to a Bluetooth headset. README emphasizes keeping the preferred **mic** for call/recording quality more than playback codec, but the trigger is the same Bluetooth takeover. Menu-bar-friendly background app; “Smart Logic” to allow USB switches and learn a new preferred device; macOS 15+. README does not document pause, CLI, fallback chain, quality indicator, or app identification.

Sources: [github.com/thisisjsimon/InputGuard](https://github.com/thisisjsimon/InputGuard) README.

### SteadyMic / MicPin (TaWerKa111)

Pins preferred input when AirPods connect. Menu bar; built-in fallback if pinned mic disconnects; retry then 30-second pause if another app keeps switching; launch at login. Limit: calling apps that hardcode AirPods need System Default. Inspired by NoMicSwitch. Distinct from mAu888/Steadymic.

Sources: [github.com/TaWerKa111/MicPin](https://github.com/TaWerKa111/MicPin) README.

### HiFi Guard (saifcs50-cs50) — second project with the same name

Moves default input off Bluetooth earbuds to built-in/USB/other non-Bluetooth mic. Panel shows high-quality vs call mode, names any app holding the earbuds mic, and lets the user switch devices. Also per-app volume and anti-duck. Limits: headset mic always means call quality; Zoom can pick the earbuds mic by name; private TCC APIs and an undocumented duck log line; System Audio Recording permission for sliders; author tested on Intel only. macOS 15+.

Sources: [github.com/saifcs50-cs50/hifi-guard](https://github.com/saifcs50-cs50/hifi-guard) README.

### cli-fix-my-mic / mic-guard (yigitkonur)

Headless Swift daemon. Finds built-in mic by transport; blocks Bluetooth and Continuity input; USB left alone; re-asserts built-in mic for 5 seconds after a change. Modes: always block, or pause 1 hour if the user switches back to AirPods within 10 seconds of a revert. CLI: `mic-guard pause`, `pause 30`, `resume`, `status`. LaunchAgent. macOS 12+. Closest CLI/pause analogue to Zone Vibe Mic Guard among the extra tools found.

Sources: [github.com/yigitkonur/cli-fix-my-mic](https://github.com/yigitkonur/cli-fix-my-mic) README.

## MagicPods and LosslessSwitcher

### MagicPods

Official sites document MagicPods for **Windows** and **Linux**, not macOS. The Windows help page **Poor sound and microphone quality** explains A2DP vs HandsFree, and offers **Auto disable HandsFree** so the headphone microphone is no longer available. That is a Windows profile-disable mechanism. It is relevant as a non-macOS analogue, not as a Mac tool for Zone Vibe.

Sources:

- [magicpods.app](https://magicpods.app/) (Windows)
- [magicpods.app/linux](https://magicpods.app/linux/)
- [Poor sound and microphone quality](https://help.magicpods.app/issue-mic-low-quality/)

### LosslessSwitcher

LosslessSwitcher matches an audio device’s sample rate (and optionally bit depth) to the current Apple Music lossless track. It does not address Bluetooth headset-mic takeover, A2DP vs HFP, or default-input restore. It is **not relevant** to this problem except as a similarly named Mac audio utility.

Sources: [github.com/vincentneo/LosslessSwitcher](https://github.com/vincentneo/LosslessSwitcher) README.

## Comparison against Stereo Guard

| Capability | Stereo Guard (this repo) | Closest documented matches |
| --- | --- | --- |
| Restore preferred mic when a Bluetooth headset takes default input | Yes, any Bluetooth / Bluetooth LE headset | Most open-source guards; AirBuddy Audio Input Lock |
| Leave output / volume / EQ alone | Yes | InputDeviceGuard, tws-mic-switcher, NoMicSwitch (`--no-volume`) |
| Timed pause | Yes (`pause --minutes`) | InputDeviceGuard; cli-fix-my-mic |
| Menu bar Stereo / Call status | Yes | InputDeviceGuard quality heuristic; saifcs50 HiFi Guard panel |
| List apps using a microphone | Yes, on macOS 14.2+ via Core Audio process objects | jaretcaceres HiFi Guard; saifcs50 HiFi Guard |
| CLI and LaunchAgent helper | Yes | tws-mic-switcher, NoMicSwitch, cli-fix-my-mic |
| Disable headset mic / Output Only | No public API used | ToothFairy, SoundSource 6, AirBuddy Toggle Mic Input |
| Continuity iPhone microphone | Not blocked unless configured | NoMicSwitch, cli-fix-my-mic, MicKeeper |
| Fallback mics | Preferred device must be alive; other selections respected | MicLock, MicGuard, Steadymic, AirBuddy, PodFidelity |

DESIGN.md already records the same architectural limit many READMEs admit: this helper is reactive, handles system-default input, and cannot stop an app that opens the headset mic directly. Output-only modes in commercial utilities may be a stronger preventive approach, subject to device and macOS support.

## Source index

### Apple

- https://support.apple.com/en-us/102217

### Commercial

- https://c-command.com/toothfairy/
- https://c-command.com/toothfairy/manual
- https://c-command.com/toothfairy/help/improve-sound-quality-b
- https://c-command.com/downloads/manual/ToothFairyManual-2.8.8.pdf
- https://www.rogueamoeba.com/soundsource/
- https://rogueamoeba.com/soundsource/whatsnew.php
- https://www.rogueamoeba.com/support/knowledgebase/?showArticle=SoundSource-AirPods-Output-Only
- https://www.rogueamoeba.com/support/manuals/soundsource/?page=audio-devices
- https://www.rogueamoeba.com/support/manuals/soundsource/?page=menu-bar-controls
- https://www.rogueamoeba.com/support/manuals/soundsource/?page=permissions
- https://www.rogueamoeba.com/support/releasenotes/?product=SoundSource
- https://www.rogueamoeba.com/status/
- https://airbuddy.app/
- https://support.airbuddy.app/articles/how-to-use-audio-input-lock/
- https://support.airbuddy.app/articles/how-to-enable-disable-microphone-input-using-airbuddy/
- https://support.airbuddy.app/articles/how-to-use-the-shortcuts-actions-provided-by-airbuddy/
- https://support.airbuddy.app/articles/how-to-automate-airbuddy-with-applescript/
- https://support.airbuddy.app/articles/what-are-the-minimum-system-requirements-for-airbuddy/
- https://support.airbuddy.app/articles/which-headsets-are-supported-by-airbuddy/

### Named open-source / near-clones

- https://github.com/Pototoooo/InputDeviceGuard
- https://github.com/WantbeFree/MicLock
- https://wantbefree.github.io/MicLock/
- https://github.com/pszypowicz/MicGuard
- https://github.com/jaretcaceres/hifi-guard
- https://github.com/Bobronium/Switcher
- https://github.com/mAu888/Steadymic
- https://github.com/BFMIX/AutoMicLock
- https://github.com/whoavidwivedi/tws-mic-switcher
- https://github.com/prof2k/mic-lock
- https://github.com/liuzhengyi/miclock-macos

### Other notable

- https://github.com/milgra/airpodssoundqualityfixer
- https://github.com/Gaulomatic/AirPodsSanity
- https://github.com/adrbn/podfidelity
- https://github.com/fratayaydn/mickeeper
- https://github.com/marks-zyz/NoMicSwitch
- https://github.com/thisisjsimon/InputGuard
- https://github.com/TaWerKa111/MicPin
- https://github.com/saifcs50-cs50/hifi-guard
- https://github.com/yigitkonur/cli-fix-my-mic

### Out of scope or different platform

- https://magicpods.app/
- https://magicpods.app/linux/
- https://help.magicpods.app/issue-mic-low-quality/
- https://github.com/vincentneo/LosslessSwitcher
