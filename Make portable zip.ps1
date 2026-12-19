param([string]$OutFile = (Join-Path (Split-Path $PSScriptRoot) 'PC-Tuner-portable.zip'), [switch]$Compact)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'GameReady.Update.psm1') -Force -DisableNameChecking
Add-Type -AssemblyName System.IO.Compression.FileSystem, System.IO.Compression
$pending = $OutFile + '.' + [guid]::NewGuid().ToString('N')
try {
    $archive = [IO.Compression.ZipFile]::Open($pending, 'Create')
    try {
        foreach ($name in Get-GRPackageFiles $PSScriptRoot) {
            if ($Compact -and $name -match '^(Icons|Themes)\\') { continue }
            $source = Join-Path $PSScriptRoot $name
            $dest = 'PC Tuner/' + $name.Replace('\','/')
            $level = if ($name -match '\.(png|ico)$') { 'NoCompression' } else { 'Optimal' }
            [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $source, $dest, $level)
        }
    } finally { $archive.Dispose() }
    Move-Item -LiteralPath $pending -Destination $OutFile -Force
    Write-Host ('Made {0} ({1:N1} MB)' -f $OutFile, ((Get-Item -LiteralPath $OutFile).Length / 1MB))
} finally {
    if ([IO.File]::Exists($pending)) { [IO.File]::Delete($pending) }
}
