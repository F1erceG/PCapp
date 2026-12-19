# Publisher only. Run from Windows PowerShell under the release owner's profile.
param([switch]$Publish,[switch]$InitKey,[switch]$KeyOnly)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Security
$root = Split-Path $PSScriptRoot
$public = Join-Path $root 'update-key.xml'
$secret = Join-Path $env:LOCALAPPDATA 'PC Tuner Publisher\signing-key.dpapi'
$version = [IO.File]::ReadAllText((Join-Path $root 'VERSION')).Trim()
if ($version -notmatch '^\d{1,5}\.\d{1,5}\.\d{1,5}$') { throw 'Expected a numeric major.minor.patch VERSION.' }
$rsa = [Security.Cryptography.RSACryptoServiceProvider]::new(3072)
$rsa.PersistKeyInCsp = $false
try {
    if ($InitKey) {
        if ([IO.File]::Exists($secret) -or [IO.File]::Exists($public)) { throw 'Signing keys already exist. Refusing to overwrite.' }
        [void][IO.Directory]::CreateDirectory((Split-Path $secret))
        [IO.File]::WriteAllBytes($secret,[Security.Cryptography.ProtectedData]::Protect($rsa.ExportCspBlob($true),$null,'CurrentUser'))
        [IO.File]::WriteAllText($public,$rsa.ToXmlString($false))
    }
    $rsa.ImportCspBlob([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($secret),$null,'CurrentUser'))
    if ($rsa.ToXmlString($false) -cne [IO.File]::ReadAllText($public).Trim()) { throw 'Publisher key differs from the trusted key.' }
    if ($KeyOnly) { return }
    $zip = Join-Path (Split-Path $root) 'PC-Tuner-portable.zip'
    $meta = Join-Path (Split-Path $root) 'update.json'
    & (Join-Path $root 'Make portable zip.ps1') -OutFile $zip
    $sha = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    $size = (Get-Item -LiteralPath $zip).Length
    $info = [Text.Encoding]::ASCII.GetBytes("PCapp|$version|$size|$sha")
    $signature = [Convert]::ToBase64String($rsa.SignData($info,'SHA256'))
    $compact = Join-Path (Split-Path $root) 'PC-Tuner-update.pkg'
    & (Join-Path $root 'Make portable zip.ps1') -OutFile $compact -Compact
    Import-Module (Join-Path $root 'GameReady.Update.psm1') -DisableNameChecking -Force
    $assets = & (Get-Module GameReady.Update) { param($dir) Get-GRAssetDigest $dir } $root
    if (-not $assets) { throw 'Missing artwork in release.' }
    $smallHash = (Get-FileHash -LiteralPath $compact -Algorithm SHA256).Hash
    $smallSize = (Get-Item -LiteralPath $compact).Length
    $payload = [Text.Encoding]::ASCII.GetBytes("PCapp|$version|$smallSize|$smallHash|assets|$assets")
    $small = [ordered]@{ version=$version; size=$smallSize; sha256=$smallHash; assets=$assets
        signature=[Convert]::ToBase64String($rsa.SignData($payload,'SHA256')) }
    [IO.File]::WriteAllText($meta,([ordered]@{ version=$version; size=$size; sha256=$sha; signature=$signature; compact=$small } | ConvertTo-Json))
} finally { $rsa.Dispose() }
& (Join-Path $PSScriptRoot 'Test-Release.ps1') -Zip $zip -Metadata $meta
& (Join-Path $PSScriptRoot 'Test-Explorer.ps1')
& (Join-Path $PSScriptRoot 'Test-Fullscreen.ps1')
& (Join-Path $PSScriptRoot 'Test-YouTube.ps1')
if (-not $Publish) { return }

if (git -C $root status --porcelain --untracked-files=normal) { throw 'Commit the reviewed files before publishing.' }
$commit = git -C $root rev-parse HEAD
if ($LASTEXITCODE -or -not $commit) { throw 'No Git commit.' }
$remote = git -C $root ls-remote https://github.com/F1erceG/PCapp.git refs/heads/main
if (-not $remote -or $commit -ne ($remote -split '\s+')[0]) { throw 'Push the reviewed commit to PCapp main first.' }
$lines = @('protocol=https','host=github.com','username=F1erceG','','')
$cred = ($lines -join [Environment]::NewLine) | git credential fill | ConvertFrom-StringData
if (-not $cred.password) { throw 'Sign into GitHub with Git Credential Manager first.' }
$headers = @{ Authorization = 'Bearer ' + $cred.password; Accept = 'application/vnd.github+json'; 'User-Agent' = 'PCapp-publisher' }
$api = 'https://api.github.com/repos/F1erceG/PCapp/releases'
$notes = [IO.File]::ReadAllText((Join-Path $root CHANGELOG.md)).Split(@('## v'),[StringSplitOptions]::None)[1]
if (-not $notes.StartsWith($version + ' ')) { throw 'Start the changelog with the current version.' }
$notes = $notes.Substring($notes.IndexOf([char]10)).Trim() + [Environment]::NewLine + [Environment]::NewLine + 'SHA-256  ' + $sha
$body = @{ tag_name="v$version"; name="PC Tuner $version"; target_commitish=$commit; body=$notes; draft=$true } | ConvertTo-Json
$draft = Invoke-RestMethod -Uri $api -Method Post -Headers $headers -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($body))
foreach ($file in $zip,$compact,$meta) {
    $filename = Split-Path $file -Leaf
    $mime = if ($file -eq $meta) { 'application/json' } elseif ($file -eq $compact) { 'application/octet-stream' } else { 'application/zip' }
    $url = "https://uploads.github.com/repos/F1erceG/PCapp/releases/$($draft.id)/assets?name=$filename"
    $asset = Invoke-RestMethod -Uri $url -Method Post -Headers $headers -ContentType $mime -InFile $file -TimeoutSec 300
    if ($asset.state -ne 'uploaded' -or $asset.size -ne (Get-Item -LiteralPath $file).Length) { throw "Asset upload failed for $filename" }
    if ($asset.digest -and $asset.digest -ne ('sha256:' + (Get-FileHash -LiteralPath $file).Hash)) { throw 'Asset digest differs.' }
}
$release = Invoke-RestMethod -Method Patch -Uri "$api/$($draft.id)" -Headers $headers -ContentType 'application/json' -Body '{"draft":false,"make_latest":"true"}'
$release.html_url
