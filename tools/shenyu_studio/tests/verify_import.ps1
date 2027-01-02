param([string]$Godot = "$PSScriptRoot/../../../../Godot_v4.8-stable_win64_console.exe")
$ErrorActionPreference = 'Stop'
$project = Join-Path $PSScriptRoot '../dist/check'
foreach ($building in @('main_temple', 'faith_furnace', 'island',
    'observatory', 'projection_gate', 'system_lab', 'ascension_platform', 'celestial_treasury', 'training_arena', 'divine_barrier')) {
    if (!(Test-Path -LiteralPath "$project/$building.glb")) { throw "Run npm run check:browser first ($building)." }
}
$oldData = $env:APPDATA
try {
    $env:APPDATA = (New-Item -ItemType Directory -Force -Path "$PSScriptRoot/../dist/check-user").FullName
    Set-Content -Encoding Ascii -LiteralPath "$project/project.godot" -Value @(
        'config_version=5', '[application]', 'config/name="ShenyuImportCheck"',
        'config/features=PackedStringArray("4.8", "Forward Plus")'
    )
    Copy-Item -LiteralPath "$PSScriptRoot/verify_import.gd" -Destination $project
    & $Godot --headless --path $project --import
    if ($LASTEXITCODE -ne 0) { throw 'Godot import failed.' }
    & $Godot --headless --path $project --script res://verify_import.gd
    if ($LASTEXITCODE -ne 0) { throw 'Godot asset verification failed.' }
} finally {
    $env:APPDATA = $oldData
}
