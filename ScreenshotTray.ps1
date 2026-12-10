# ScreenshotTray: tray icon -> popup of recent screenshots. Drag one or many out (Claude, browser, chat).
# Click tray icon to toggle. Ctrl+A select all, Ctrl+C copy files, Enter opens, Esc hides.
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()

$dir   = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders').'{b7bede81-df94-4682-a7d8-57a52620b86f}'
if (-not $dir) { $dir = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Screenshots' }
$dir   = [Environment]::ExpandEnvironmentVariables($dir)
$count = 40   # ponytail: newest N only; add paging if you ever need older ones

$mutex = New-Object Threading.Mutex($false, 'Global\ScreenshotTray')
if (-not $mutex.WaitOne(0)) { exit }   # already running

$tw, $th = 200, 125
$imgs = New-Object Windows.Forms.ImageList
$imgs.ImageSize = New-Object Drawing.Size($tw, $th)
$imgs.ColorDepth = 'Depth32Bit'
$cache = @{}   # path|mtime -> image key

function Get-Thumb([IO.FileInfo]$f) {
    $key = "$($f.FullName)|$($f.LastWriteTimeUtc.Ticks)"
    if ($cache.ContainsKey($key)) { return $key }
    try {
        # Read via stream so the file is not left locked.
        $bytes = [IO.File]::ReadAllBytes($f.FullName)
        $ms = New-Object IO.MemoryStream(,$bytes)
        $src = [Drawing.Image]::FromStream($ms)
        $bmp = New-Object Drawing.Bitmap($tw, $th)
        $g = [Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = 'HighQualityBicubic'
        $s = [Math]::Min($tw / $src.Width, $th / $src.Height)
        $w = [int]($src.Width * $s); $h = [int]($src.Height * $s)
        $g.DrawImage($src, [int](($tw - $w) / 2), [int](($th - $h) / 2), $w, $h)
        $g.Dispose(); $src.Dispose(); $ms.Dispose()
        $imgs.Images.Add($key, $bmp)
        $cache[$key] = $true
    } catch { return $null }   # half-written or non-image file: skip it
    $key
}

$form = New-Object Windows.Forms.Form
$form.Text = 'Screenshots'
$form.FormBorderStyle = 'SizableToolWindow'
$form.ShowInTaskbar = $false
$form.TopMost = $true
$form.KeyPreview = $true
$form.StartPosition = 'Manual'
$form.Size = New-Object Drawing.Size(700, 620)

$lv = New-Object Windows.Forms.ListView
$lv.Dock = 'Fill'
$lv.View = 'LargeIcon'
$lv.LargeImageList = $imgs
$lv.MultiSelect = $true
$lv.HideSelection = $false
$form.Controls.Add($lv)

function Refresh-List {
    $lv.BeginUpdate(); $lv.Items.Clear()
    Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue |
        Where-Object Extension -in '.png', '.jpg', '.jpeg', '.gif', '.bmp', '.webp' |
        Sort-Object LastWriteTime -Descending | Select-Object -First $count |
        ForEach-Object {
            $k = Get-Thumb $_
            if ($k) {
                $it = New-Object Windows.Forms.ListViewItem($_.LastWriteTime.ToString('MMM d  h:mm:ss tt'), $k)
                $it.Tag = $_.FullName
                $it.ToolTipText = $_.Name
                [void]$lv.Items.Add($it)
            }
        }
    $lv.EndUpdate()
}

function Selected { [string[]]@($lv.SelectedItems | ForEach-Object Tag) }

# One payload, three formats, so each target takes the one it understands:
# FileDrop for Explorer/chat apps, Bitmap for Claude Code Alt+V and image pastes,
# quoted paths as Text for Claude Code Ctrl+V (it attaches image paths it sees).
function New-ClipData([string[]]$paths) {
    $d = New-Object Windows.Forms.DataObject
    $sc = New-Object Collections.Specialized.StringCollection; $sc.AddRange($paths)
    $d.SetFileDropList($sc)
    $d.SetText((($paths | ForEach-Object { "`"$_`"" }) -join ' '))
    try { $d.SetImage([Drawing.Image]::FromStream((New-Object IO.MemoryStream(,[IO.File]::ReadAllBytes($paths[0]))))) } catch {}  # ponytail: bitmap is first image only; text carries the rest
    $d
}

$script:dragging = $false
$lv.Add_ItemDrag({
    $paths = Selected
    if (-not $paths) { return }
    $data = New-ClipData $paths
    $script:dragging = $true
    [void]$lv.DoDragDrop($data, 'Copy')
    $script:dragging = $false
})
$lv.Add_DoubleClick({ Selected | ForEach-Object { Start-Process $_ } })

$form.Add_KeyDown({
    param($s, $e)
    if ($e.KeyCode -eq 'Escape') { $form.Hide() }
    elseif ($e.Control -and $e.KeyCode -eq 'A') { foreach ($i in $lv.Items) { $i.Selected = $true } }
    elseif ($e.Control -and $e.KeyCode -eq 'C') {
        $p = Selected
        if ($p) { [Windows.Forms.Clipboard]::SetDataObject((New-ClipData $p), $true) }
    }
    elseif ($e.KeyCode -eq 'Enter') { Selected | ForEach-Object { Start-Process $_ } }
})
# Click-away hides it, but not mid-drag (drop target steals focus).
$form.Add_Deactivate({ if (-not $script:dragging) { $form.Hide() } })
$form.Add_FormClosing({ param($s, $e) if ($e.CloseReason -eq 'UserClosing') { $e.Cancel = $true; $form.Hide() } })

function Show-Popup {
    Refresh-List
    $wa = [Windows.Forms.Screen]::FromPoint([Windows.Forms.Cursor]::Position).WorkingArea
    $form.Location = New-Object Drawing.Point(($wa.Right - $form.Width - 8), ($wa.Bottom - $form.Height - 8))
    $form.Show(); $form.Activate(); $lv.Focus()
    if ($lv.Items.Count) { $lv.Items[0].Selected = $true; $lv.Items[0].Focused = $true }
}

$tray = New-Object Windows.Forms.NotifyIcon
# Drawn at runtime so there is no .ico to ship: a blue photo card (mountains + sun) inside crop corners.
function New-TrayIcon {
    $b = New-Object Drawing.Bitmap(32, 32)
    $g = [Drawing.Graphics]::FromImage($b)
    $g.SmoothingMode = 'AntiAlias'
    $card = New-Object Drawing.Drawing2D.GraphicsPath
    $r = 5; $x = 4; $y = 6; $w = 24; $h = 20
    $card.AddArc($x, $y, $r*2, $r*2, 180, 90); $card.AddArc($x+$w-$r*2, $y, $r*2, $r*2, 270, 90)
    $card.AddArc($x+$w-$r*2, $y+$h-$r*2, $r*2, $r*2, 0, 90); $card.AddArc($x, $y+$h-$r*2, $r*2, $r*2, 90, 90)
    $card.CloseFigure()
    $g.FillPath((New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(0, 120, 212))), $card)
    $g.SetClip($card)
    $g.FillPolygon([Drawing.Brushes]::White, [Drawing.Point[]]@((New-Object Drawing.Point(4, 26)), (New-Object Drawing.Point(13, 15)), (New-Object Drawing.Point(19, 21)), (New-Object Drawing.Point(22, 18)), (New-Object Drawing.Point(28, 26))))
    $g.ResetClip()
    $g.FillEllipse((New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(255, 200, 40))), 19, 9, 6, 6)
    # Crop corners: reads as "screenshot", not just "photo".
    # Blue, not white: must show on both light and dark taskbars.
    $pen = New-Object Drawing.Pen([Drawing.Color]::FromArgb(0, 120, 212), 2.5)
    $pen.StartCap = $pen.EndCap = 'Round'
    $g.DrawLines($pen, [Drawing.Point[]]@((New-Object Drawing.Point(1, 7)), (New-Object Drawing.Point(1, 1)), (New-Object Drawing.Point(7, 1))))
    $g.DrawLines($pen, [Drawing.Point[]]@((New-Object Drawing.Point(25, 31)), (New-Object Drawing.Point(31, 31)), (New-Object Drawing.Point(31, 25))))
    $g.Dispose()
    [Drawing.Icon]::FromHandle($b.GetHicon())
}
$tray.Icon = New-TrayIcon
$form.Icon = $tray.Icon
$tray.Text = 'Screenshots'
$tray.Visible = $true
$tray.Add_MouseClick({
    param($s, $e)
    if ($e.Button -ne 'Left') { return }
    if ($form.Visible) { $form.Hide() } else { Show-Popup }
})
$menu = New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Open folder', $null, { Start-Process explorer.exe $dir })
[void]$menu.Items.Add('Exit', $null, { $tray.Visible = $false; [Windows.Forms.Application]::Exit() })
$tray.ContextMenuStrip = $menu

[Windows.Forms.Application]::Run()
$tray.Dispose(); $mutex.ReleaseMutex()
