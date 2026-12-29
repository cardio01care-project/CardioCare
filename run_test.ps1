param([switch]$CheckOnly)

$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath $PSScriptRoot
try {
    & dart tool/check_test_config.dart config/env.test.json
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    if ($CheckOnly) { return }
    & flutter run --debug --flavor production -t lib/main.dart --dart-define-from-file=config/env.test.json
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
