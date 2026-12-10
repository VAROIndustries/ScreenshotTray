# ScreenshotTray

Windows tray app for grabbing recent screenshots without opening Explorer.

- Click the tray icon: a panel shows your 40 newest screenshots.
- Drag one or many into Claude, a browser or chat.
- Ctrl+C copies them: file list, quoted paths (Claude Code Ctrl+V), and the image (Claude Code Alt+V).
- Ctrl+A select all, Enter/double-click open, Esc hide. Right-click icon: Open folder, Exit.

Single PowerShell script, no install. Uses the Windows Screenshots folder (follows redirection).

## Run

    conhost --headless powershell -NoProfile -STA -ExecutionPolicy Bypass -File ScreenshotTray.ps1

Start at login: `powershell -NoProfile -ExecutionPolicy Bypass -File install-startup.ps1`
