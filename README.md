# Archisa's Tools

Everyday tools that live in your MacBook's notch.

Hover the notch and a small arrow appears. Click it, pull down or press **⌃⌥Space**, and a frosted half circle grows out of the notch with your tools on it. Two of them are groups that open their own half circle: **Screen Tools** (Text Grab, Color Picker) and **File Tools** (PDF Merge, PDF Sign, Convert, Compress). Pick a tool and the half circle smoothly turns into that tool's panel. Click anywhere else and it slides back up into the notch.

It's yours: put your name in Settings and the panel says **"<your name>'s Tools"**.

<p align="center"><img src="docs/screenshots/home.png" width="80%"></p>

Everything runs on your Mac. Nothing is uploaded anywhere.

---

## The tools

| Tool | What it does |
|---|---|
| **Now Playing** | What's playing in Apple Music or Spotify, with album art, progress, play/pause and skip. macOS asks once to let it talk to the music app. |
| **Quick Notes** | A scratchpad that saves as you type and stays until you clear it. Copy all in one click. |
| **Keep Awake** | Stops your Mac sleeping for 30 min, 1, 2 or 4 hours, or with no limit. Choose whether the screen stays on too. The home square counts down while it's on. |
| **Mirror** | Check yourself before a call: your camera drops out of the notch in a rounded frame (black, silver, gold or any colour). Prefer something cuter? Switch to **Fancy** for an ornate hand mirror with twinkling sparkles. Click ⤢ to make it big on the left third of your screen, and ⤡ to send it back to the notch. Nothing is recorded, and the camera turns off when you close it. |
| **Color Picker** | Click any pixel on screen with the magnifier and its colour is copied as HEX, RGB or HSL. Keeps your last 12 colours. |
| **Timer** | Pomodoro (focus, short break, long break, with 4 sessions to a long break) or a plain timer. Type times like `7m`, `1h 20` or `1:30`. The countdown can sit right next to the notch while you work, and a chime plays when it's done. |
| **Text Grab** | Press **⌃⌥G**, drag a box around any text on screen, and it's copied. Works on images, videos, slides and locked PDFs. Hold ⌥ when you let go to keep line breaks. |
| **Clipboard** | The last 50 things you copied: text, links, colours, files and screenshots. Search, pin favourites, and paste with ↩. **Save** any item to a folder you choose, and it remembers that folder. Open it with **⌃⌥V**. Skips passwords from password managers. |
| **Shelf** | 3 parking spots. Drag a file up to the notch to park it, then drag it out wherever you need it later. |
| **PDF Merge** | Drop in several PDFs, click the pages you want and drag them into any order. |
| **PDF Sign** | Draw, type or photograph your signature once. Place it, plus today's date or any text, anywhere on any page. Saves a new PDF and never touches the original. |
| **Convert** | Drop any file and pick from the formats that make sense for it. Or drag a file, hold **⇧**, and drop it on a format in the ring that appears around your cursor. |
| **Compress** | Shrink a PDF, image or video under 25 MB, 10 MB, 5 MB or any size you type. Videos are re-encoded at exactly the quality the limit allows, keeping as much resolution as possible (no jump to blurry 640×480), with a live progress bar. Anything else is zipped. |

### What Convert can make

| From | To |
|---|---|
| Images | JPEG, HEIC, PNG, TIFF, GIF, BMP, PDF, ICNS (Mac app icon), WebP\*, AVIF\* |
| Video | MP4, MOV, MP3\* (just the audio), M4A, GIF, WebM\* |
| Audio | MP3\*, M4A, WAV, AIFF, CAF, FLAC\* |
| PDF | Word (DOCX), RTF, HTML, plain text, PNG or JPEG pages, MP3\* (read aloud) |
| Documents (Word, RTF, Markdown, HTML, text) | PDF, Word (DOCX), RTF, TXT, HTML, Markdown, Pages†, ODT, MP3\* (read aloud) |

\* needs the free add-ons below. † needs Apple's free Pages app; the first time, macOS asks to let Archisa Tools control Pages.

"Read aloud" uses your Mac's built-in voice to turn the text into an audio file. PDF to Word/RTF/HTML keeps the text and its styling; scanned PDFs have no text to keep, so use Text Grab on those.

<p>
<img src="docs/screenshots/mirror.png" width="49%">
<img src="docs/screenshots/keepAwake.png" width="49%">
<img src="docs/screenshots/files.png" width="49%">
<img src="docs/screenshots/convert-pdf.png" width="49%">
<img src="docs/screenshots/pdfMerge-filled.png" width="49%">
<img src="docs/screenshots/convert-filled.png" width="49%">
<img src="docs/screenshots/timer.png" width="49%">
<img src="docs/screenshots/settings-0.png" width="49%">
</p>

More pictures are in [`docs/screenshots`](docs/screenshots). Early design mockups are in [`mockups`](mockups).

---

## Install

**You need:** a Mac running macOS 14 Sonoma or newer (Apple Silicon or Intel).

Paste this in Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/archisaarora/archisas-tools/main/scripts/install.sh | bash
```

It downloads the ready-made app, puts **Archisa Tools.app** in `/Applications` and starts it. You don't need Xcode or any build tools. There's no Dock icon: hover the notch or press **⌃⌥Space**. Then open Settings (the gear in the middle of the half circle) → General → **Your name**.

The first time it runs, it turns on **launch at login** so it's always there. You can turn that off in Settings → General.

### Build it yourself instead

Needs Apple's Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/archisaarora/archisas-tools.git
cd archisas-tools
./scripts/install.sh --from-source
```

### Optional: the extra formats

WebP, AVIF, MP3 (including read aloud), FLAC and WebM use two free tools from [Homebrew](https://brew.sh):

```bash
brew install ffmpeg webp
```

Formats you can't make yet show up greyed out, with a note telling you what to install.

### Permissions

macOS asks for these the first time you use the tool that needs them:

| Permission | Needed for | Where |
|---|---|---|
| **Screen Recording** | Text Grab (it has to see the screen to read it) | System Settings → Privacy & Security → Screen & System Audio Recording |
| **Accessibility** | Clipboard auto-paste (it presses ⌘V for you) | System Settings → Privacy & Security → Accessibility |
| **Camera** | Mirror | System Settings → Privacy & Security → Camera |
| **Automation** | Now Playing (asks Music/Spotify what's playing), converting to Pages | System Settings → Privacy & Security → Automation |

Settings → General shows whether each one is on, with buttons that open the right page. After turning on Screen Recording, macOS may ask you to quit and reopen the app.

---

## Using it

| Do this | To |
|---|---|
| Hover the notch, then click the arrow or pull down | Open the panel |
| Two-finger swipe down on the notch | Open the panel |
| **⌃⌥Space** | Open or close the panel |
| **⌃⌥G** | Text Grab |
| **⌃⌥V** | Clipboard |
| **Esc**, or click anywhere else | Close |
| Drag a file onto the notch | Put it on the Shelf |
| Drag a file and hold **⇧** | Open the convert ring |

**In Clipboard:**

| Key | Does |
|---|---|
| ↑ / ↓ | Move through the list |
| ↩ | Paste the selected item |
| ⌘1–9 | Paste a pinned item |
| ⌘P | Pin the selected item |
| ⌘S | Save it to your folder |
| ⌘⌫ | Delete it |

Hover any item for the save, pin and delete buttons. To get a screenshot in there, press ⌃⇧⌘4 (this copies a screenshot instead of saving it), then save it from Clipboard wherever you like.

### Make it yours

Click the gear in the middle of the half circle.

- **Look:**
  - Light or dark mode.
  - Background, square and accent colours. Click the rainbow circle for any colour.
  - **See-through:** how much colour shows.
  - **Frost:** how blurry it is.
  - Corner roundness.
- **Keys:** change any shortcut, and turn open-on-hover, the hover arrow or the ⇧ convert ring on or off.
- **Grid:** reorder or hide tools. You can also drag tools around right on the half circle.
- **General:** your name, launch at login, when the Shelf clears itself, where converted files go, permissions, and Quit.

---

## Update, quit, uninstall

```bash
./scripts/install.sh                      # update: downloads the newest release (or rerun the curl line)
pkill -x ArchisaTools                     # quit (or Settings → General → Quit)
open "/Applications/Archisa Tools.app"    # start again
./scripts/uninstall.sh                    # remove the app, its saved data and its permissions
```

---

## Troubleshooting

**Text Grab or auto-paste stopped working after I rebuilt the app.**
The app is signed locally, so macOS treats each new build as a new app and forgets its permissions. Go to System Settings → Privacy & Security. Remove **Archisa Tools** from Screen Recording and Accessibility with the **–** button, then use the tool again to re-allow it.

**"Archisa Tools can't be opened."**
This can happen if you downloaded the zip in a browser instead of using the install command. Right-click the app, choose **Open**, then **Open** again. Or run:
```bash
xattr -dr com.apple.quarantine "/Applications/Archisa Tools.app"
```

**The text is hard to read.**
In Settings → Look, lower **See-through** or raise **Frost**.

**A shortcut does nothing.**
Another app may already use it. Pick a different one in Settings → Keys.

**My Mac has no notch.**
It still works. The panel drops from the middle of the menu bar.

**Building fails with "missing required module 'SwiftShims'" or "module cache path".**
The project folder was moved or copied along with its hidden `.build` folder. `./scripts/install.sh` now notices and starts fresh by itself; to fix it by hand, run `rm -rf .build` and try again.

**"No download available, building it here instead."**
There's no published release yet (or no internet), so it builds on your Mac instead. That needs Apple's Command Line Tools: `xcode-select --install`.

**Launch at login won't turn on.**
The app needs to be in `/Applications`. `./scripts/install.sh` puts it there.

---

## For developers

It's a plain Swift package, SwiftUI plus AppKit, with no dependencies.

```bash
swift build                              # debug build
swift run ArchisaTools                   # run without installing
swift run ArchisaTools --open timer      # open straight to a screen: home, files, screen, settings, mirror, notes, …
swift run ArchisaTools --snapshot shots  # draw every screen to PNGs in ./shots
swift run ArchisaTools --selftest        # run 47 checks on sample files, prints PASS/FAIL
./scripts/build.sh                       # build "build/Archisa Tools.app" (add --universal for Intel + Apple Silicon)
./scripts/release.sh                     # build universal, zip it and publish a GitHub release for install.sh
./scripts/setup-signing.sh               # once: sign builds with your own certificate so macOS keeps
                                         # permissions (Screen Recording etc.) across updates
```

```
Sources/ArchisaTools/
  App/      main, AppDelegate (start-up, shortcuts, launch at login), DevTools (--snapshot, --selftest)
  Core/     PanelController (the notch window, hover/scroll/click-to-open, resizing), Notch,
            HotKeys (global shortcuts), DragWatcher (shelf drop + ⇧ ring), Settings
  UI/       RootView (the panel shape and animation), HomeView (the half circle),
            SettingsView, Components, Fonts
  Tools/    Timer, TextGrab, Clipboard, Shelf, PDFMerge, PDFSign, Converter + ConvertView, Compress
Resources/  Info.plist, AppIcon.icns, Fonts (JetBrains Mono)
scripts/    build.sh, install.sh, uninstall.sh
```

Your data is stored here:
- Clipboard history and saved signature: `~/Library/Application Support/ArchisaTools/`
- Settings and shelf: `defaults read com.archisa.tools`

## Credits

- The interface uses [JetBrains Mono](https://www.jetbrains.com/lp/mono/). It's bundled in `Resources/Fonts` under the SIL Open Font License (see `Resources/Fonts/OFL.txt`).
- Icons are Apple's SF Symbols.
