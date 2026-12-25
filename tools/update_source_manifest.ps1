# Rebuild SOURCE_MANIFEST.sha256 from tracked and untracked non-ignored files.
# Usage (from the repository root): .\tools\update_source_manifest.ps1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$manifest = Join-Path $root 'SOURCE_MANIFEST.sha256'
Push-Location $root
try {
    $paths = @(& git ls-files --cached --others --exclude-standard)
    if ($LASTEXITCODE -ne 0) {
        throw 'git ls-files failed; manifest was not written.'
    }

    $lines = foreach ($relative in $paths) {
        if ($relative -eq 'SOURCE_MANIFEST.sha256') {
            continue
        }
        $full = Join-Path $root $relative
        if (!(Test-Path -LiteralPath $full -PathType Leaf)) {
            throw "Missing file from git file list: $relative"
        }
        $hash = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
        "$hash  $relative"
    }

    if (!$lines) {
        throw 'No files found for manifest.'
    }

    $lines = @($lines | Sort-Object)
    [IO.File]::WriteAllLines($manifest, [string[]]$lines, [Text.UTF8Encoding]::new($false))
    Write-Host "[OK] $manifest ($($lines.Count) files)"
}
finally {
    Pop-Location
}
