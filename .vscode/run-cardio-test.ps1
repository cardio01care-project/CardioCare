[CmdletBinding()]
param(
    [switch]$ShowPlan,
    [string]$DeviceId
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$launch = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'launch.json') |
    ConvertFrom-Json
$profiles = @($launch.configurations | Where-Object {
    $_.type -eq 'dart' -and $_.templateFor -eq 'lib/main.dart'
})
if ($profiles.Count -ne 1) {
    throw 'Expected exactly one CardioCare launch profile for lib/main.dart.'
}
$profile = $profiles[0]
$program = $profile.program.Replace('${workspaceFolder}', $root)
$toolArgs = @($profile.toolArgs | ForEach-Object { $_.Replace('${workspaceFolder}', $root) })
$defineFiles = @($toolArgs | Where-Object { $_.StartsWith('--dart-define-from-file=') })
if ($defineFiles.Count -ne 1 -or
    $defineFiles[0].Substring('--dart-define-from-file='.Length) -ne
    'config/env.test.json') {
    throw 'Expected exactly one Dart define file in launch.json.'
}
$tasks = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'tasks.json') |
    ConvertFrom-Json
$checks = @($tasks.tasks | Where-Object { $_.label -eq $profile.preLaunchTask })
if ($checks.Count -ne 1) { throw 'Missing or ambiguous launch validation task.' }
$check = $checks[0]
$checkArgs = @($check.args)

$runArgs = @('run', "--$($profile.flutterMode)") + $toolArgs + @('-t', $program)
if ($DeviceId) { $runArgs += @('-d', $DeviceId) }

Push-Location -LiteralPath $root
try {
    # Capture only the preflight result. The validation task never echoes the key.
    $validationOutput = & $check.command @checkArgs 2>&1
    $validationCode = $LASTEXITCODE
    if ($ShowPlan) {
        [pscustomobject]@{
            WorkingDirectory = $root
            LocalConfigValid = $validationCode -eq 0
            FlutterArguments = $runArgs
        } | ConvertTo-Json -Depth 3
        return
    }
    if ($validationCode -ne 0) {
        $validationOutput | Write-Host
        exit $validationCode
    }
    & flutter @runArgs
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
