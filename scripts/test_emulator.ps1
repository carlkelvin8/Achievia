param(
    [string]$DeviceId = 'emulator-5554',
    [switch]$IncludeUnitTests
)

$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    if ($IncludeUnitTests) {
        & flutter test --reporter expanded
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    & flutter test integration_test/auth_smoke_test.dart -d $DeviceId --reporter expanded
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
