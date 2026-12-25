# 先运行全量测试，再导出和验证 Windows x64 免安装版本。
[CmdletBinding()]
param(
    [string]$GodotPath = $env:GODOT,
    [string]$TemplateDir
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/local_build.ps1"

function New-WindowsPackage([string]$Exe, [string]$Project, [string]$Work, [string]$Version) {
    $out = (New-Item -ItemType Directory -Path "$Work/package").FullName
    $binary = Join-Path $out 'ZhutianSystem.exe'
    Write-Host "[export] Windows x64 v$Version"
    Invoke-CheckedGodot $Exe $Project @('--export-release','Windows Desktop',$binary)
    if (!(Test-Path -LiteralPath $binary -PathType Leaf)) { throw 'Godot 未生成 EXE。' }

    $zipName = "ZhutianSystem-v$Version-Windows-x64.zip"
    $zip = Join-Path $out $zipName
    $sum = Join-Path $out 'SHA256SUMS.txt'
    $hash = (Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash
    "$hash  ZhutianSystem.exe" | Set-Content -LiteralPath $sum -Encoding ASCII
    Compress-Archive -LiteralPath $binary,$sum -DestinationPath $zip
    $zipHash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    "$zipHash  $zipName" | Add-Content -LiteralPath $sum -Encoding ASCII

    & "$ProjectRoot/tests/test_windows_package.ps1" -Directory $out
    foreach ($file in $binary, $zip, $sum) {
        Move-Item -LiteralPath $file -Destination $BuildRoot -Force
    }
    Write-Host "[OK] $BuildRoot\$zipName"
}

if (!$TemplateDir) {
    $TemplateDir = "$env:APPDATA/Godot/export_templates/4.8.stable"
    if (!(Test-Path -LiteralPath "$TemplateDir/windows_release_x86_64.exe")) {
        $TemplateDir = "$BuildRoot/.cache/Godot/export_templates/4.8.stable"
    }
}
if (!(Test-Path -LiteralPath "$TemplateDir/version.txt" -PathType Leaf) -or
    (Get-Content -LiteralPath "$TemplateDir/version.txt" -Raw).Trim() -ne '4.8.stable') {
    throw '导出模板版本应为 4.8.stable。请安装匹配的模板或用 -TemplateDir 指定目录，详见 docs/development/handoff-0.8.md。'
}
foreach ($name in 'windows_release_x86_64.exe','windows_release_x86_64_console.exe') {
    if (!(Test-Path -LiteralPath "$TemplateDir/$name" -PathType Leaf)) {
        throw "Windows 模板不完整，缺少 $name"
    }
}
$TemplateDir = (Resolve-Path -LiteralPath $TemplateDir).Path
Invoke-LocalBuild -GodotPath $GodotPath -TemplateDir $TemplateDir
