<#
Runs the real Dart -> FRB -> core checks against the checked-in release.
Requests and persistence remain local to the test's temporary runtime.
Node verifies all six release artifacts, App version and FRB version first.
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
if ($args.Count -ne 0) { throw 'Usage: run_rust_host_tests.ps1 (no arguments)' }
$AppDir = Split-Path -Parent $PSScriptRoot
$Library = & node (Join-Path $PSScriptRoot 'check_so_freshness.cjs') --host-library
if ($LASTEXITCODE -ne 0) { throw 'Precompiled core verification failed' }
$env:FQAPP_RUST_HOST_LIB = $Library
Write-Host "==> verified precompiled host core: $Library"
Push-Location -LiteralPath $AppDir
try {
    flutter test --no-pub test/rust_host_integration_test.dart
    if ($LASTEXITCODE -ne 0) { throw 'Host integration tests failed' }
}
finally { Pop-Location }
