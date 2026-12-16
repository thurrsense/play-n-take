# PlayNTake

**English** · [Русский](README.ru.md)

Record a track or a Mac app and drag a clip into Ableton Live as **WAV** or **MIDI**.

**VST3** · macOS 14.2+ · Apple Silicon · 24-bit stereo WAV

[Installation](#installation) · [First sample](#first-sample) · [Editor](#editor) · [Analysis](#analysis) · [Troubleshooting](#troubleshooting)

![PlayNTake showing a waveform selection, detected notes, and an A minor chord](Editor.png)

I made this for myself so I wouldn’t have to download a whole track just for a few seconds of audio. Then I thought someone else might find it useful too.

Got questions or ideas? Share them in a [PR](https://github.com/thurrsense/play-n-take/pulls). Want to do things your own way? Feel free to fork it. I think it’s a good starting point.

## Installation

1. Open [Releases](https://github.com/thurrsense/play-n-take/releases). Under **Assets**, download the file ending in **`-macOS-arm64.zip`**.
2. Quit Live and unzip the archive. In Finder, press `⇧⌘G` to open each folder below. Create any missing folders.
3. Copy both components to their destinations.

| Component | Destination |
| --- | --- |
| `PlayNTake Capture.app` | `~/Applications/` |
| `PlayNTake.vst3` | `~/Library/Audio/Plug-Ins/VST3/` |

> This beta hasn’t been notarized by Apple, so macOS may block it from running.

<details>
<summary>Build from source</summary>

Install the Xcode Command Line Tools, then run these commands from the project root. Skip the first command if you already have JUCE 8.0.6 in `JUCE/`.

```sh
git clone --depth 1 --branch 8.0.6 https://github.com/juce-framework/JUCE.git JUCE
make -j5
make test
```

Quit Live and install both components. The plug-in looks for **PlayNTake Capture** at the exact path below.

```sh
mkdir -p "$HOME/Applications" "$HOME/Library/Audio/Plug-Ins/VST3"
ditto "build/PlayNTake Capture.app" "$HOME/Applications/PlayNTake Capture.app"
ditto build/PlayNTake.vst3 "$HOME/Library/Audio/Plug-Ins/VST3/PlayNTake.vst3"
```

</details>

In Live, open **Settings → Plug-Ins**, enable **Use VST3 Plug-In System Folders**, and click **Rescan**.

## Without Ableton

Run `make standalone` and open `build/PlayNTake.app`. Standalone captures audio directly. When macOS asks, allow **PlayNTake** to record system audio. The VST3 uses a separate permission for **PlayNTake Capture**. **Pin** keeps the window on top. Click the waveform in the menu bar or press `⌥S` to show or hide the window. Right-click the icon to quit.

Recording starts off. If you enable **Capture** or start recording, hiding the window keeps it running. Switch off **Capture**, click **Stop** or quit the app to stop it.

## First sample

1. Add PlayNTake to an audio track and choose an **Input**.
   - **Waveform icon** — capture the track at this point in the effects chain.
   - **Monitor icon** — capture one app, a stereo output or all Mac audio except Live. Start playback in the app first so it appears in the list.
2. Click **Record**, then **Stop**. The first time you capture Mac audio, allow **PlayNTake Capture** to record system audio.
3. Drag across the waveform to select a passage. Drag the selection from its center onto an audio track, or use **Drag WAV**. Use **Drag MIDI** to drop the detected notes onto a MIDI track.

**History** defaults to **0 s** for manual recording. Click **Capture** to start with 10 seconds or the last length used in this session. Switch it off to return to manual mode. Choose **5, 10, 15, or 30 s** to keep a rolling buffer and grab something you just heard. Zooming or selecting freezes the view while capture continues. Click **Resume** to return to the latest audio.

> Closing the plug-in window leaves capture running. Click **Stop** to end a manual recording or the **Capture** switch to stop buffering. Changing the source or history length clears the buffer.

## Editor

Drag a mono or stereo **WAV, AIFF, or MP3** from Finder into the plug-in to edit it without recording. The original file stays untouched.

- **Loop** repeats the current selection or the whole file during playback. WAV export always writes one pass.
- **Smart Slice** marks sharp attacks in the visible waveform. Click between markers to select a slice, then drag it to Live. Zoom in for finer timing or hold `Shift` and drag to select manually.

| Action | Control |
| --- | --- |
| Clear selection and keep zoom | `Esc` |
| Select the entire sample | `⌘A` |
| Fit selection to the waveform | `F` |
| Undo a selection, fit, Reverse or Auto Trim | `⌘Z` |
| Adjust a selection | Drag either edge |
| Start a new selection inside the current one | Hold `Shift` and drag |
| Zoom around the pointer | Pinch on the trackpad or scroll up or down over the waveform |
| Pan across the waveform | Hold `Shift` and scroll, or scroll horizontally |
| Start or stop playback | Click **▶** next to **Loop**, right-click the waveform, or press `Space` with the editor focused |
| Reset selection and zoom | Double-click the waveform |

**Auto Trim** removes quiet edges. **Reverse** flips the entire waveform and keeps the same audio selected. Playback moves left to right. Click again to restore the original order. Preview and WAV export apply 3 ms fades at both ends to reduce clicks. The original recording stays intact.

**Favorite** saves the selection or full clip as a WAV in the `Favorites` subfolder. **Finder** reveals the source file or, for buffered audio, the last saved WAV or save folder. Use **…** to change the shared save folder (default `~/Music/PlayNTake/`), open Favorites or access editor commands if Live intercepts shortcuts.

Dragging a selection inside the editor leaves the clip intact. WAV export starts when the pointer leaves the plug-in. Cancelling after that can leave a file on disk. Before moving a project, use **Collect All and Save** in Live.

## Analysis

Hover over the colored timeline to see up to four **Notes** and the **Chord** at that moment. **Key** and **BPM** describe the selection or the full take. Key detection needs at least 1.5 seconds of audio, tempo detection at least 3 seconds.

`?` marks an uncertain estimate. `--` means there is too little evidence. Dense mixes can lead to incorrect notes or tempo estimates. **Drag MIDI** uses the latest completed analysis of the original audio, before WAV edits. If no tempo is detected, the MIDI file uses 120 BPM.

## Troubleshooting

| Problem | What to try |
| --- | --- |
| Mac audio is silent | In macOS, open **System Settings → Privacy & Security → Screen & System Audio Recording** and allow **PlayNTake** for standalone or **PlayNTake Capture** for VST3 |
| An app is missing | Start playback in the app and select it again. Individual browser tabs are unavailable |
| The sample plays at a different speed in Live | Turn off **Warp** on the clip. BPM detection leaves WAV playback speed unchanged |
| Live intercepts the space bar | Use the play/stop button beside **Loop** or right-click the waveform |

<details>
<summary><strong>System audio and privacy</strong></summary>

The version of Live we tested lacks the `NSAudioCaptureUsageDescription` key, so PlayNTake Capture requests permission separately. It passes audio to the plug-in through shared memory. Analysis runs locally. PlayNTake does not record your screen or send audio over the network.

System-wide capture can include calls and notifications. If a selected app becomes unavailable, capture does not switch to the system mix. The helper checks who owns the shared memory but does not authenticate the requesting application.

</details>

<details>
<summary><strong>Developer tests and previews</strong></summary>

| Command | Result |
| --- | --- |
| `make test` | Tests recording, buffering, editing, export, and analysis |
| `make apptest && ./build/apptest` | Tests app capture with two quiet tones. Add `--output` to test the default stereo output |
| `build/PlayNTake.app/Contents/MacOS/PlayNTake --record-test` | Quit PlayNTake first. Checks for a 440 Hz test tone in the WAV produced by Record and Stop. |
| `make editor && ./build/editor` | Renders the editor screenshot to `Editor.png` |

</details>
