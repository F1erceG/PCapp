# Windows PowerShell 5.1. Use only a disposable profile, local module copies and simulated shell state.
$ErrorActionPreference = 'Stop'
$app = Split-Path $PSScriptRoot
$root = Join-Path $PSScriptRoot ('OrganizerTest-' + [guid]::NewGuid().ToString('N'))
try {
    $code = Join-Path $root 'PC Tuner'
    $profilePath=Join-Path $root 'profile'
    $drive=Join-Path $root 'Drive'
    $docs=Join-Path $root 'OneDrive - Work\My Docs'
    foreach($p in $code,"$code\Themes","$drive\Tools","$profilePath\Downloads","$profilePath\Desktop","$profilePath\Pictures","$profilePath\Videos","$profilePath\Music","$docs\Custom","$docs\Invoices","$docs\Projects\deep","$docs\Mods\deep","$profilePath\Downloads\Archives","$profilePath\Desktop\Games","$profilePath\Downloads\PDF") { [void][IO.Directory]::CreateDirectory($p) }
    foreach ($file in 'Organize','Desktop','Core','Icons','FileIcons','Explorer','Themes','Update') {
        Copy-Item -LiteralPath (Join-Path $app "GameReady.$file.psm1") -Destination $code
    }
    $module=Import-Module "$code\GameReady.Organize.psm1" -DisableNameChecking -PassThru
    & $module {
        param($userPath,$docs,$drive)
        $script:Profile = $userPath
        $script:Desktop="$userPath\Desktop"
        $script:Documents=$docs
        $script:Pictures="$userPath\Pictures"
        $script:Downloads="$userPath\Downloads"
        $script:Videos="$userPath\Videos"
        $script:Music="$userPath\Music"
        $script:Drive=$drive
        function script:Get-GRColorDriveRoots { $script:Drive }
        function script:Update-GRShellIcons { }
        function script:Invoke-GRDesktopArrange { }
    } $profilePath $docs $drive
    function Assert-GRTest($test,$msg){ if(-not $test){ throw $msg }; Write-Host "PASS $msg" }
    $layout = Join-Path $code 'Themes\current.json'
    [IO.File]::WriteAllText($layout,'{"Name":"Stealth","Align":"Right","Palette":"Stealth"}')
    & $module {
        $script:layouts = 0
        function script:Set-GRDesktopLayout($GroupOf,$Align) {
            if ($Align -ne 'Left') { throw 'Incorrect alignment' }
            $script:layouts++
            29
        }
        Repair-GRDesktopAlignment
        Repair-GRDesktopAlignment
        if ($script:layouts -ne 1) { throw 'Expected a single alignment change' }
    }
    $saved = Get-Content -LiteralPath $layout -Raw | ConvertFrom-Json
    Assert-GRTest ($saved.Align -eq 'Left' -and $saved.Palette -eq 'Stealth') 'Migrate right-aligned Stealth once'
    Remove-Item -LiteralPath $layout
    [IO.File]::WriteAllText("$docs\desktop.ini","[.ShellClassInfo]`r`nLocalizedResourceName=Test`r`nInfoTip=@%SystemRoot%\system32\shell32.dll,-12690`r`nIconResource=%SystemRoot%\system32\imageres.dll,-112`r`n")
    $hash=(Get-FileHash "$docs\desktop.ini").Hash
    [IO.File]::WriteAllText("$docs\Custom\desktop.ini","[.ShellClassInfo]`r`nIconResource=C:\Windows\my own.ico,0`r`n")
    $custom=(Get-FileHash "$docs\Custom\desktop.ini").Hash
    [IO.File]::WriteAllText("$docs\roll.pdf",'Test')
    [IO.File]::WriteAllText("$profilePath\Pictures\Screenshot_1.jpg",'P')
    [IO.File]::WriteAllText("$profilePath\Videos\v.mp4",'V')
    [IO.File]::WriteAllText("$profilePath\Downloads\pack.zip",'same')
    [IO.File]::WriteAllText("$profilePath\Downloads\Archives\pack.zip",'same')
    [IO.File]::WriteAllText("$profilePath\Downloads\Archives\other.zip",'one')
    [IO.File]::WriteAllText("$profilePath\Downloads\other.zip",'two')
    [IO.File]::WriteAllText("$profilePath\Downloads\install.msi",'x')
    [IO.File]::WriteAllText("$profilePath\Downloads\thing.apk",'apk')
    $plan=@(Get-GROrganizePlan everything)
    Assert-GRTest (@(Get-GROrganizePlan Downloads).Count -eq 3) 'Downloads preview'
    Assert-GRTest (@(Get-GROrganizePlan Desktop).Count -eq 0) 'Desktop folders stay in place'
    $sorted = @($plan | Sort-Object { [IO.Path]::GetFileName($_.Source) }, Source)
    Assert-GRTest (($plan.Source -join '|') -ceq ($sorted.Source -join '|')) 'A-Z order'
    Assert-GRTest ((@($plan|Where-Object {$_.Source -notlike "$root\*"})).Count -eq 0) 'All paths isolated'
    Assert-GRTest ((@($plan|Where-Object Source -like '*pack.zip')).Count -eq 0) 'Skip identical duplicate'
    Assert-GRTest ((@($plan|Where-Object Source -like '*deep')).Count -eq 0) 'No recursion into code or mods'
    Assert-GRTest ((@($plan|Where-Object {$_.Action -eq 'Move' -and !$_.Default})).Count -eq 3) 'Three optional library moves'
    Assert-GRTest (-not (Test-Path -LiteralPath "$docs\Invoices\desktop.ini")) 'Preview did not write'
    Assert-GRTest (@($plan.Source | Sort-Object -Unique).Count -eq $plan.Count) 'Unique rows'
    Assert-GRTest (($plan | Where-Object Source -eq $docs).Category -eq 'Documents') 'Redirected classification'
    $n=Set-GRThemeFolderIcons Vesper
    Assert-GRTest ([IO.File]::ReadAllText("$docs\desktop.ini").Contains("IconResource=$code\Icons\Palettes\Vesper\Documents.ico,0")) 'New PC, theme before journal'
    Assert-GRTest ([IO.File]::ReadAllText("$profilePath\Desktop\Games\desktop.ini").Contains('Vesper\Games.ico')) 'Desktop folders themed'
    Assert-GRTest (-not (Test-Path "$drive\Tools\desktop.ini")) 'Root-drive icon requires explicit organizer'
    Assert-GRTest ((Get-FileHash "$docs\Custom\desktop.ini").Hash -eq $custom) 'Preserve custom icon'
    Assert-GRTest ((Set-GRThemeFolderIcons Vesper) -eq 0) 'Repeat theme idempotent'
    [IO.File]::WriteAllText("$code\Themes\current.json",'{"Name":"Vesper"}')
    $n=Invoke-GROrganize -Rows @($plan | Where-Object Default)
    Assert-GRTest (@(Get-GROrganizePlan 'folder colors').Count -eq 0) 'Already colored folders omitted'
    Assert-GRTest ((Invoke-GROrganize -Rows @($plan | Where-Object Action -eq 'Icon')) -eq 0) 'Stale preview does not rewrite matching icons'
    Assert-GRTest (@(Get-ChildItem "$code\OrganizeJournal" -Filter 'journal_*.json').Count -eq 1) 'No empty journal'
    Assert-GRTest ([IO.File]::ReadAllText("$profilePath\Downloads\Installers\desktop.ini").Contains('Vesper\Installers.ico')) 'New destination uses active theme'
    Assert-GRTest ([IO.File]::ReadAllText("$profilePath\Downloads\Mobile Devices\desktop.ini").Contains('Vesper\Mobile.ico')) 'Category has spaces'
    Assert-GRTest ([IO.File]::ReadAllText("$profilePath\Downloads\Archives\other (2).zip") -eq 'two') 'Distinct files never overwritten'
    Assert-GRTest ([IO.File]::ReadAllText("$drive\Tools\desktop.ini").Contains('Vesper\PC Tools.ico')) 'Drive root after explicit organizer'
    $n=Set-GRThemeFolderIcons Aurora
    Assert-GRTest ([IO.File]::ReadAllText("$profilePath\Downloads\Installers\desktop.ini").Contains('Aurora\Installers.ico')) 'Theme recolors organized folders'
    $n=Set-GRThemeFolderIcons Default
    Assert-GRTest (-not [IO.File]::Exists("$profilePath\Desktop\Games\desktop.ini")) 'Restored theme-only icon'
    Assert-GRTest ((Get-FileHash "$docs\desktop.ini").Hash -eq $hash) 'Byte-for-byte restoration'
    Assert-GRTest ([IO.File]::ReadAllText("$profilePath\Downloads\Installers\desktop.ini").Contains('\Icons\Installers.ico')) 'Organizer stays colored after default'
    [IO.File]::WriteAllText("$profilePath\Downloads\install.msi",'new')
    $n=Undo-GROrganize
    Assert-GRTest ([IO.File]::ReadAllText("$profilePath\Downloads\install.msi") -eq 'new') 'Undo never replaces an existing file'
    Assert-GRTest (Test-Path "$profilePath\Downloads\Installers\install.msi") 'Undo conflict leaves both files intact'
    [IO.File]::Delete("$profilePath\Downloads\install.msi")
    Assert-GRTest ((Undo-GROrganize) -eq 2) 'Retry reverses only pending move and folder'
    Assert-GRTest (-not (Test-Path "$profilePath\Downloads\Installers")) 'Undo removed new destination'
    Assert-GRTest (Test-Path "$profilePath\Downloads\install.msi") 'Undo restored files'
    Assert-GRTest (-not (Test-Path "$drive\Tools\desktop.ini")) 'Undo removed drive customization'
    Assert-GRTest (-not (Test-Path "$code\Themes\backup_folder_icons.json")) 'Theme backup cleared'
    [IO.File]::Delete("$code\Themes\current.json")
    $n=Set-GRThemeFolderIcons Standard
    Assert-GRTest ([IO.File]::ReadAllText("$docs\desktop.ini").Contains("\Icons\Documents.ico")) 'Standard palette without an active theme'
    $customPath="$profilePath\Downloads\Archives\desktop.ini"
    [IO.File]::SetAttributes($customPath, 'Normal')
    [IO.File]::AppendAllText($customPath, "[ViewState]`r`nMode=chosen-by-user`r`n",[Text.Encoding]::Unicode)
    $customHash=(Get-FileHash $customPath).Hash
    $n=Set-GRThemeFolderIcons Default
    Assert-GRTest ((Get-FileHash $customPath).Hash -eq $customHash) 'Post-apply custom metadata left untouched'
    Assert-GRTest ((Get-FileHash "$docs\desktop.ini").Hash -eq $hash) 'Known folder metadata restored'

    $icons = Import-Module "$code\GameReady.FileIcons.psm1" -DisableNameChecking -PassThru
    & $icons {
        param($path)
        $script:Files = Join-Path $path 'FileIcons'
        $script:registry = @{}
        function Get-FileIconState($extension) {
            if ($script:registry.ContainsKey($extension)) { return $script:registry[$extension] }
            [pscustomobject]@{ Kind='Missing'; IconKey=$false; ExtensionKey=$false; Value=$null }
        }
        function Set-FileIconState($extension,$state) { $script:registry[$extension] = $state }
        function Send-IconChange { }
        if ((Set-GRFileIcons Vesper) -ne 49) { throw 'Expected all 49 extension icons' }
        if ((Set-GRFileIcons Vesper) -ne 0) { throw 'Repeated file icon writes' }
        $script:registry.pdf = [pscustomobject]@{Kind='String';Value='my-pdf.ico';IconKey=$true;ExtensionKey=$true}
        if ((Set-GRFileIcons Aurora) -ne 48) { throw 'Independent file icon edit lost' }
        if ((Restore-GRFileIcons) -ne 48 -or $script:registry.pdf.Value -ne 'my-pdf.ico') { throw 'File icon restore' }
        Write-Host 'PASS 49 file types, reapply, shared icons and independent user edits'
        $script:added = @{}
        function Get-DocumentRegistration($extension) {
            if ($script:added.ContainsKey($extension)) { return }
            $item = @{ Id='AppXTest'; App='OpenAI.Codex_2p2nqsd0c76g0!App'; Chosen=$false; Default='' }
            switch ($extension) {
                'docx' { return $item }
                'tsv' { return $item }
                'txt' { $item.Chosen=$true; return $item }
                'xlsx' { $item.Default='Excel.Sheet.12'; return $item }
                'xls' { $item.App='Example.Editor_test!App'; return $item }
                'pptx' { return $item }
            }
        }
        function Get-EffectiveDocumentHandler($extension) {
            if ($script:added.ContainsKey($extension)) { return 'Unknown' }
            if ($extension -eq 'pptx') { return 'PowerPoint.Show.12' }
            'AppXTest'
        }
        function Add-DocumentAlternative($extension,$alternative) {
            $script:added[$extension]=$alternative
            $true
        }
        if ((Repair-GRDocumentHandlers) -ne 2 -or $script:added.docx -ne 'Unknown' -or
            $script:added.tsv -ne 'Applications\notepad.exe') { throw 'Incorrect document repair' }
        if ((Repair-GRDocumentHandlers) -ne 0 -or $script:added.Count -ne 2) { throw 'Duplicate or unrelated document repair' }
        Write-Host 'PASS automatic document repair, explicit defaults, existing editors and repeat launch'
    } $code

    $explorer = Import-Module "$code\GameReady.Explorer.psm1" -DisableNameChecking -PassThru
    & $explorer {
        function Get-ViewOrder {
            [pscustomobject]@{ Key='Mock folder'; Values=@{ SortByList='prop:System.ItemNameDisplay'; GroupBy='System.Null' } }
        }
        $script:CU = [pscustomobject]@{ Values=@{ SortByList='prop:System.DateModified'; ColumnWidth=142 } }
        $script:CU | Add-Member ScriptMethod OpenSubKey { $this }
        $script:CU | Add-Member ScriptMethod CreateSubKey { $this }
        $script:CU | Add-Member ScriptMethod GetValueNames { $this.Values.Keys }
        $script:CU | Add-Member ScriptMethod GetValueKind { 'String' }
        $script:CU | Add-Member ScriptMethod GetValue { param($name) $this.Values[$name] }
        $script:CU | Add-Member ScriptMethod SetValue { param($name,$value) $this.Values[$name] = $value }
        $script:CU | Add-Member ScriptMethod DeleteValue { param($name) $this.Values.Remove($name) }
        $script:CU | Add-Member ScriptMethod Dispose { }
        if ((Set-GRExplorerOrder -SkipWindows) -ne 1 -or $script:CU.Values.SortByList -ne 'prop:System.ItemNameDisplay') { throw 'A-Z order failed' }
        if ((Set-GRExplorerOrder -SkipWindows) -ne 0) { throw 'Repeated A-Z writes' }
        $script:CU.Values.GroupBy = 'Manual'
        if ((Set-GRExplorerOrder -Restore -SkipWindows) -ne 1 -or $script:CU.Values.SortByList -ne 'prop:System.DateModified' -or
            $script:CU.Values.ColumnWidth -ne 142 -or $script:CU.Values.GroupBy -ne 'Manual') { throw 'Undo A-Z and preserve user preferences' }
        Write-Host 'PASS A-Z order, repeat apply and user preferences'
    }

    $themes = Import-Module "$code\GameReady.Themes.psm1" -DisableNameChecking -PassThru
    & $themes {
        param($path)
        $script:TerminalSettings = Join-Path $path 'test-terminal.json'
        $backup = Join-Path $script:ThemeDir 'backup_terminal_settings.json'
        $json = '{"profiles":{"defaults":{"colorScheme":"Campbell"}},"schemes":[{"name":"GR personal"}]}'
        [IO.File]::WriteAllText($backup,$json)
        [IO.File]::WriteAllText($script:TerminalSettings,$json)
        foreach ($t in $script:Themes.Values) {
            if ((Set-GRTerminalScheme $t.Term.name) -ne 'ok') { throw 'Terminal theme apply' }
            $test = [IO.File]::ReadAllText($script:TerminalSettings) | ConvertFrom-Json
            if ($test.profiles.defaults.colorScheme -ne $t.Term.name -or $test.schemes.Count -ne 10) { throw 'Terminal scheme mismatch' }
        }
        $test.profiles.defaults | Add-Member -NotePropertyName opacity -NotePropertyValue 83
        [IO.File]::WriteAllText($script:TerminalSettings, ($test | ConvertTo-Json -Depth 20))
        [void](Set-GRTerminalScheme -Restore)
        $test = [IO.File]::ReadAllText($script:TerminalSettings) | ConvertFrom-Json
        if ($test.profiles.defaults.opacity -ne 83 -or $test.profiles.defaults.colorScheme -ne 'Campbell' -or
            $test.schemes.Count -ne 1 -or $test.schemes[0].name -ne 'GR personal') { throw 'Terminal restore lost edits' }
        Write-Host 'PASS all nine Terminal palettes, no duplicates, restored defaults with later preferences intact'

        # Simulate the shared glass already being correctly installed. Every write is a test failure.
        function Test-Path { $true }
        function Get-GRExplorerGlass { @{ Disabled=0; theme='Translucent Explorer11'; backgroundTranslucentEffect='acrylicblur'; backgroundTranslucentEffectRegion='' } }
        function Get-ItemProperty($path) {
            $id = ($path -split '\\')[5]
            @{ Disabled=0; theme=$script:WhMods[$id]; MaxScale=115; DisableVerticalBounce=1; DisableBounce=1
               'controlStyles[0].styles[0]'='WindhawkBlur'; 'controlStyles[1].styles[0]'='WindhawkBlur' }
        }
        function Set-ItemProperty { throw 'Matching glass was rewritten' }
        function Set-GRExplorerGlass { throw 'Matching Explorer glass was rewritten' }
        function New-Item { throw 'Unexpected registry change' }
        [void](Set-GRWindhawkMods)
        Write-Host 'PASS shared glass untouched'
    } $code
} finally {
    # Never follow links out of the disposable test tree.
    $resolved = [IO.Path]::GetFullPath($root)
    if ([IO.Path]::GetDirectoryName($resolved) -ne $PSScriptRoot -or [IO.Path]::GetFileName($resolved) -notmatch '^OrganizerTest-[0-9a-f]{32}$') {
        throw 'Unexpected test folder'
    }
    if ([IO.Directory]::Exists($resolved)) {
        $items = @(Get-ChildItem -LiteralPath $resolved -Recurse -Force)
        if ($items | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }) { throw 'Unexpected test link' }
        foreach ($item in $items | Sort-Object FullName -Descending) {
            if ($item.PSIsContainer) { $item.Attributes = 'Directory'; [IO.Directory]::Delete($item.FullName, $false) }
            else { Remove-Item -LiteralPath $item.FullName -Force }
        }
        [IO.Directory]::Delete($resolved, $false)
    }
}
