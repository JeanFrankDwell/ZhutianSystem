# 由 run_tests.ps1 和 build_windows.ps1 共用。目录相对于脚本解析。
$ProjectRoot = Split-Path -Parent $PSScriptRoot
$BuildRoot = Join-Path $ProjectRoot 'build'

function Resolve-GodotConsole([string]$GodotPath) {
    if (!$GodotPath) {
        $GodotPath = Join-Path $ProjectRoot '../Godot_v4.8-stable_win64_console.exe'
        if (!(Test-Path -LiteralPath $GodotPath)) { $GodotPath = 'godot' }
    }
    $command = Get-Command -Name $GodotPath -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$command) { throw '找不到 Godot，请用 -GodotPath 指定 Godot 4.8 stable 控制台程序。' }
    $exe = $command.Source
    $version = & $exe --version
    if ($LASTEXITCODE -ne 0 -or "$version" -notmatch '^4\.8\.stable(\.|$)') {
        throw "需要 Godot 4.8 stable，实际为 $version"
    }
    Write-Host "Godot $version"
    return $exe
}

function Invoke-CheckedGodot([string]$Exe, [string]$Project, [string[]]$Options, [string]$Summary = '') {
    # Windows PowerShell 5.1 会把 stderr 中的迁移警告也包装成 NativeCommandError。
    $previous = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        $output = & $Exe --headless --path $Project @Options 2>&1
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previous }
    $log = $output -join "`n"
    if ($code -ne 0 -or $log -match '(?m)^\s*(SCRIPT ERROR|ERROR):' -or ($Summary -and $log -notmatch $Summary)) {
        Write-Host $log
        throw "Godot 执行失败或缺少成功汇总 (退出码 $code) $Options"
    }
    $output | Where-Object { "$_" -match '测试汇总|TDD 通过|^WARNING: (?!\[SaveManager\])|^\[PASS\] (unit|integration)/' } | ForEach-Object { Write-Host $_ }
}

function Invoke-GameTests([string]$Exe, [string]$Project, [string]$Filter) {
    Invoke-CheckedGodot $Exe $Project @('--import')
    $suites = @('run_tests')
    if (!$Filter) { $suites += 'test_runner','test_mvp06','test_mvp07','test_mvp08' }
    foreach ($suite in $suites) {
        $options = @('--fixed-fps', '60', '--script', "res://tests/$suite.gd")
        if ($Filter) { $options += '--', $Filter }
        $summary = if ($suite -eq 'run_tests') { 'TDD 通过 [1-9]\d*，失败 0，引擎错误 0' } else { '测试汇总：通过 [1-9]\d* 项，失败 0 项' }
        Write-Host "[$suite] $Filter"
        Invoke-CheckedGodot $Exe $Project $options $summary
    }
}

function Invoke-LocalBuild([string]$GodotPath, [string]$Filter, [string]$TemplateDir) {
    $exe = Resolve-GodotConsole $GodotPath
    $version = (Get-Content -LiteralPath "$ProjectRoot/VERSION" -Raw -Encoding UTF8).Trim()
    if ($version -notmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$' -or
        ($version.Split('.') | Where-Object { [int]$_ -gt 65535 })) {
        throw 'VERSION 应为三段数字，每段为 0 至 65535。'
    }

    # 在独立副本中导入资源、测试和导出，隔离本机缓存、玩家存档和 AI 设置。
    New-Item -Path $BuildRoot -ItemType Directory -Force | Out-Null
    [IO.File]::WriteAllText("$BuildRoot/.gdignore", '')
    $work = Join-Path $BuildRoot ('.work-' + [guid]::NewGuid().ToString('N'))
    $project = Join-Path $work 'project'
    $appData = $env:APPDATA
    $encoding = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
        New-Item -ItemType Directory -Path $project -Force | Out-Null
        $env:APPDATA = (New-Item -ItemType Directory -Path "$work/appdata").FullName
        foreach ($item in 'project.godot','export_presets.cfg','assets','data','resources','scenes','scripts','ui','tests') {
            Copy-Item -LiteralPath "$ProjectRoot/$item" -Destination $project -Recurse
        }
        $config = "$project/project.godot"
        $text = [IO.File]::ReadAllText($config)
        if ($text -notmatch '(?m)^config/version="[^"]*"') { throw 'project.godot 缺少 config/version' }
        $text = $text -replace '(?m)^config/version="[^"]*"', ('config/version="' + $version + '"')
        [IO.File]::WriteAllText($config, $text)
        Invoke-GameTests $exe $project $Filter
        if ($TemplateDir) {
            $dest = "$env:APPDATA/Godot/export_templates/4.8.stable"
            New-Item -ItemType Directory -Path $dest -Force | Out-Null
            foreach ($item in 'version.txt','windows_release_x86_64.exe','windows_release_x86_64_console.exe') {
                Copy-Item -LiteralPath "$TemplateDir/$item" -Destination $dest
            }
            New-WindowsPackage $exe $project $work $version
        }
    } finally {
        [Console]::OutputEncoding = $encoding
        $env:APPDATA = $appData
        if (Test-Path -LiteralPath $work) {
            $dir = Get-Item -LiteralPath $work -Force
            if ($dir.Parent.FullName -eq $BuildRoot -and $dir.Name -match '^\.work-[a-f0-9]{32}$' -and !$dir.LinkType) {
                Remove-Item -LiteralPath $dir.FullName -Recurse -Force
            }
        }
    }
}
