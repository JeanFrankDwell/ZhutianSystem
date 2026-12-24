# 独立验收本地成品。构建脚本也在替换已有产物之前调用此检查。
[CmdletBinding()]
param([string]$Directory = "$PSScriptRoot/../build")
$ErrorActionPreference = 'Stop'
$version = (Get-Content -LiteralPath "$PSScriptRoot/../VERSION" -Raw -Encoding UTF8).Trim()
$exe = Get-Item -LiteralPath "$Directory/ZhutianSystem.exe"
$zip = Get-Item -LiteralPath "$Directory/ZhutianSystem-v$version-Windows-x64.zip"
$meta = $exe.VersionInfo
foreach ($actual in $meta.FileVersion, $meta.ProductVersion) {
    if ($actual -notin $version, "$version.0") { throw "EXE 版本错误，期望 $version，实际 $actual" }
}
if (Test-Path -LiteralPath "$Directory/ZhutianSystem.pck") { throw '发现独立 PCK，预期为单文件 EXE。' }
$exeHash = (Get-FileHash -LiteralPath $exe.FullName -Algorithm SHA256).Hash
$zipHash = (Get-FileHash -LiteralPath $zip.FullName -Algorithm SHA256).Hash
$manifest = Get-Content -LiteralPath "$Directory/SHA256SUMS.txt" -Encoding ASCII
if ($manifest -notcontains "$exeHash  $($exe.Name)" -or $manifest -notcontains "$zipHash  $($zip.Name)") {
    throw '外部 SHA256SUMS.txt 与本次构建产物不符。'
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead($zip.FullName)
try {
    $binary = $archive.GetEntry($exe.Name)
    $checksum = $archive.GetEntry('SHA256SUMS.txt')
    if ($archive.Entries.Count -ne 2 -or !$binary -or !$checksum) { throw 'ZIP 应只包含 EXE 和 SHA256SUMS.txt。' }
    $stream = $binary.Open()
    try {
        $archivedHash = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash
    } finally { $stream.Dispose() }
    $reader = [IO.StreamReader]::new($checksum.Open())
    try {
        $inside = $reader.ReadToEnd().Trim()
    } finally { $reader.Dispose() }
    if ($archivedHash -ne $exeHash -or $inside -ne "$exeHash  $($exe.Name)") { throw 'ZIP 内 EXE 或校验值不一致。' }
} finally { $archive.Dispose() }
Write-Host "[PASS] Windows x64 v$version / EXE + ZIP / SHA-256"
