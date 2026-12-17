# Test the saved order and restoration in temporary registry keys and never touch Explorer.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$module = Import-Module (Join-Path $root 'GameReady.Explorer.psm1') -DisableNameChecking -PassThru -Force
$testName = 'Software\PC-Tuner-Test-' + [guid]::NewGuid().ToString('N')
$test = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($testName)
$temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N')+'.json')
try {
    & $module {
        param($key,$backup)
        $script:CU = $key.CreateSubKey('User')
        $script:LM = $key.CreateSubKey('Machine')
        $script:ViewBackup = $backup
        $machine = $script:LM.CreateSubKey("$script:Types\{generic}")
        $machine.SetValue('CanonicalName','Generic')
        $machine.CreateSubKey('TopViews\{top}').Dispose()
        $view = $script:CU.CreateSubKey("$script:Bags\123\Shell\{generic}")
        $view.SetValue('GroupView',1)
        $view.SetValue('Sort',[byte[]]@(1,2))
        $view.SetValue('ColInfo',[byte[]]@(10,20))
        if ((Set-GRExplorerOrder -SkipWindows) -ne 2) { throw 'View count' }
        if ($view.GetValue('GroupView') -ne 0 -or $view.GetValue('Sort').Length -ne 44) { throw 'Sort format' }
        $top = $script:CU.OpenSubKey("$script:Types\{generic}\TopViews\{top}")
        if ($top.GetValue('SortByList') -ne 'prop:System.ItemNameDisplay') { throw 'Missing A-Z default' }
        $top.Dispose()
        [void](Set-GRExplorerOrder -SkipWindows)
        [void](Set-GRExplorerOrder -Restore -SkipWindows)
        if (($view.GetValue('Sort') -join ',') -ne '1,2' -or ($view.GetValue('ColInfo') -join ',') -ne '10,20' -or $view.GetValue('GroupView') -ne 1) { throw 'Restore error' }
        if ($script:CU.OpenSubKey("$script:Types\{generic}\TopViews\{top}")) { throw 'Sort override still present' }
        $view.Dispose(); $machine.Dispose(); $script:CU.Dispose(); $script:LM.Dispose()
    } $test $temp
    Write-Host 'Explorer A-Z, reapply, columns and restore passed.'
} finally {
    $test.Dispose()
    [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree($testName,$false)
    if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
}
