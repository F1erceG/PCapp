# Run the shipping rules without opening Firefox or touching any user's tasks.
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
$module=Import-Module (Join-Path $root 'GameReady.YouTube.psm1') -Force -DisableNameChecking -PassThru
& $module {
    $source=(Get-GRHelperSource).Replace('internal static class YouTubeSkip','public static class YouTubeFixture')
    $test=$source.Substring(0,$source.LastIndexOf('}'))+@'
    public static void CheckRules(){
        foreach(string value in new[]{"https://www.youtube.com/watch?v=fixture","https://youtube.com/live/test","https://m.youtube.com/watch"})
            if(!WatchPage(value)) throw new Exception("Rejected YouTube watch page");
        foreach(string value in new[]{null,"","https://www.youtube.com/","http://www.youtube.com/watch",
              "https://youtube.com.example.org/watch","https://youtube.com@invalid.example/watch",
              "https://music.youtube.com/watch","https://youtube.com:8080/watch","https://youtube.com/watchlist"})
            if(WatchPage(value)) throw new Exception("Accepted unrelated page");
        if(!Ad("html5-video-player ad-showing") || !Ad("ad-interrupting html5-video-player ytp-fullscreen") ||
            Ad("html5-video-player") || Ad("html5-video-player not-ad-showing") || Ad("ad-showing"))
            throw new Exception("Incorrect ad detection");
        foreach(string cls in new[]{"ytp-skip-ad-button","ytp-ad-skip-button-modern ytp-button","ytp-button ytp-ad-skip-button"})
            if(!Skip(cls)) throw new Exception("Missed skip control");
        foreach(string cls in new[]{null,"","ytp-skip-ad-button-preview","ytp-ad-skip-button-container","ytp-next-button","ytp-button"})
            if(Skip(cls)) throw new Exception("Accepted unrelated button");
        var gate=new Attempts();
        if(!gate.Take(0) || gate.Take(100) || !gate.Take(800) || gate.Take(9000)) throw new Exception("Unbounded retry");
        gate.Clear();
        if(!gate.Take(9010)) throw new Exception("Missed next ad");
    }
}
'@
    Add-Type -TypeDefinition $test -ReferencedAssemblies $script:HelperRefs
    [YouTubeFixture]::CheckRules()
}
'PASS Firefox watch URLs, player and skip classes, exclusions and bounded retries'

& $module {
    $script:HelperDir=Join-Path ([IO.Path]::GetTempPath()) ('PC-Tuner-YouTube-Test-'+[guid]::NewGuid().ToString('N'))
    $script:Preference=Join-Path $script:HelperDir 'youtube.on'
    function Test-GRHelperReady { $false }
    function Get-ScheduledTask { throw 'Tried to set up a task without opt-in' }
    try {
        if ((Sync-GRYouTube).Enabled) { throw 'Unexpected auto-enable' }
        $program=Get-GRHelperProgram -Build
        if (-not [IO.File]::Exists($program)) { throw 'Helper build failed' }
        Set-GRHelperPreference $true
        if (-not (Get-GRYouTubeState).Enabled) { throw 'Lost opt-in' }
        Set-GRHelperPreference $false
        if ((Sync-GRYouTube).Enabled) { throw 'Opt-out ignored' }
    } finally {
        if ([IO.Directory]::Exists($script:HelperDir) -and [IO.Path]::GetDirectoryName($script:HelperDir) -eq [IO.Path]::GetTempPath().TrimEnd('\') -and [IO.Path]::GetFileName($script:HelperDir) -like 'PC-Tuner-YouTube-Test-*') {
            [IO.Directory]::Delete($script:HelperDir,$true)
        }
    }
}
'PASS YouTube worker build, opt-in and opt-out'
