# 不传 -Filter 时跑完整的 TDD 和四组历史回归。
[CmdletBinding()]
param(
    [string]$GodotPath = $env:GODOT,
    [string]$Filter = ''
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/local_build.ps1"
Invoke-LocalBuild -GodotPath $GodotPath -Filter $Filter
