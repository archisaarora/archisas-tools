# Windows version: plan (not started)

Saved 2026-12-09 to pick up later.

## Decided
- **Separate app**, not a port of the Swift code. The Mac app stays as it is.
- **Background process**: lives in the system tray, starts at login, and has no taskbar window.
- **Panel** drops from a hover strip at the top-centre of the screen (Windows laptops have no notch). It keeps the Mac behaviour: hovering opens it, moving away closes it if you haven't touched it, and the hotkey still works.
- **Built by GitHub Actions** on a Windows runner each push. You download the .exe from the run and test it on a Windows PC.
- **Stack**: C# / .NET. WinUI 3 is preferred (Mica/Acrylic glass); WPF is the fallback.

## Still to decide
- What the first version includes. Suggested: the shell (tray, hover panel, settings, start at login), then Timer, Clipboard, Shelf, Notes, Keep Awake, Color Picker and Text Grab. PDF Merge/Sign, Convert, Compress, Mirror and Now Playing come later.

## Windows equivalents
| Tool | Windows equivalent |
|---|---|
| Text Grab | Windows.Media.Ocr |
| PDF Merge / Sign | PDFium or PdfPig + a PDF writer |
| Convert / Compress | bundled ffmpeg + cwebp |
| Now Playing | GlobalSystemMediaTransportControlsSessionManager |
| Keep Awake | SetThreadExecutionState |
| Clipboard | AddClipboardFormatListener |
| Hotkeys | RegisterHotKey |
| Mirror | Windows.Media.Capture |
| Hover detection | low-level mouse hook or polling GetCursorPos |

The design rules in the Mac app still apply: small monochrome line icons, compact glass panels and spring motion.
