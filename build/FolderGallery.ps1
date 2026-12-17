# Regenerate the icon catalogue from each palette and verify all ICO sizes.
# Render into an isolated folder so the installed desktop and icon cache stay intact.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Import-Module (Join-Path $root 'GameReady.Icons.psm1') -DisableNameChecking -Force
$stage = Join-Path ([IO.Path]::GetTempPath()) ('PCTuner-gallery-' + [guid]::NewGuid().ToString('N'))
$module = Get-Module GameReady.Icons
$oldDir = & $module { $script:IconDir }
& $module { param($d) $script:IconDir = $d } $stage

$themes = 'Vesper', 'Aurora', 'Outrun', 'Abyss', 'Solstice'
$samples = 'GameReady', 'Default', 'Games', 'PC Tools', 'Apps', 'Photos', 'Dev', 'Music', 'PDF', 'PNG', 'MP3', 'MP4', 'ZIP'
$files = [ordered]@{ PDF='Documents'; PNG='Photos'; MP3='Music'; MP4='Videos'; ZIP='Archives' }
$sheet = [Drawing.Bitmap]::new(1740, 738)
$g = [Drawing.Graphics]::FromImage($sheet)
$g.Clear([Drawing.ColorTranslator]::FromHtml('#0B0B12'))
$g.TextRenderingHint = 'AntiAliasGridFit'
$font = [Drawing.Font]::new('Segoe UI Semibold', 21, [Drawing.GraphicsUnit]::Pixel)
$label = [Drawing.Font]::new('Segoe UI', 17, [Drawing.GraphicsUnit]::Pixel)
$sf = [Drawing.StringFormat]::new()
$sf.Alignment = 'Center'
$sf.LineAlignment = 'Center'
$all = @(Get-GRIconCategories) + 'GameReady'
try {
    for ($i = 0; $i -lt $samples.Count; $i++) {
        $text = $samples[$i] -replace 'GameReady','PC Tuner' -replace 'Default','Folder'
        $g.DrawString($text, $label, [Drawing.Brushes]::Gainsboro, [Drawing.RectangleF]::new((151 + $i * 120), 8, 120, 52), $sf)
    }
    foreach ($theme in $themes + @('Terminal', 'Obsidian', 'Midnight', 'Stealth', 'Default')) {
        $dir = Update-GRIconPalette $theme
        $row = [array]::IndexOf($themes, $theme)
        if ($row -ge 0) {
            $y = 63 + 133 * $row
            $g.DrawString($theme, $font, [Drawing.Brushes]::White, 21, ($y + 45))
        }
        foreach ($k in ($all + @($files.Keys))) {
            $path = Join-Path $dir "$k.ico"
            if ($files.Contains($k)) {
                $path = Join-Path $dir "Files\$k.ico"
                New-GRFileIcon -Name $theme -Extension $k.ToLowerInvariant() -Category $files[$k] -Path $path
            }
            $bytes = [IO.File]::ReadAllBytes($path)
            if ([BitConverter]::ToUInt16($bytes,4) -ne 8) { throw "Wrong image count in $path" }
            $entry = 6
            foreach ($size in 256,128,96,64,48,32,24,16) {
                $length = [BitConverter]::ToInt32($bytes, $entry+8)
                $offset = [BitConverter]::ToInt32($bytes, $entry+12)
                $entry += 16
                $stream = [IO.MemoryStream]::new($bytes, $offset, $length)
                $img = [Drawing.Bitmap]::new($stream)
                try {
                    if ($img.Width -ne $size -or $img.Height -ne $size) { throw "Missing $size in $path" }
                    $index = [array]::IndexOf($samples,$k)
                    if ($row -ge 0 -and $size -eq 96 -and $index -ge 0) {
                        $g.DrawImageUnscaled($img, (163 + $index * 120), ($y + 11))
                    }
                } finally { $img.Dispose(); $stream.Dispose() }
            }
        }
        Write-Host "$theme passed $($all.Count + $files.Count) files in 8 sizes each."
    }
    [void][IO.Directory]::CreateDirectory((Join-Path $root 'docs'))
    $sheet.Save((Join-Path $root 'docs\folders.jpg'), [Drawing.Imaging.ImageFormat]::Jpeg)
} finally {
    $sf.Dispose(); $font.Dispose(); $label.Dispose(); $g.Dispose(); $sheet.Dispose()
    & $module { param($d) $script:IconDir = $d } $oldDir
    $resolved = (Resolve-Path -LiteralPath $stage -ErrorAction SilentlyContinue).Path
    if ($resolved -eq $stage -and [IO.Path]::GetFileName($resolved) -match '^PCTuner-gallery-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
