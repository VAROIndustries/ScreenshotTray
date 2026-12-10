# Adds a Startup shortcut so ScreenshotTray launches hidden at login.
$s = (New-Object -ComObject WScript.Shell).CreateShortcut("$([Environment]::GetFolderPath('Startup'))\ScreenshotTray.lnk")
$s.TargetPath = "$env:WINDIR\System32\conhost.exe"
$s.Arguments = "--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File `"$PSScriptRoot\ScreenshotTray.ps1`""
$s.Save()
"Created $($s.FullName)"
