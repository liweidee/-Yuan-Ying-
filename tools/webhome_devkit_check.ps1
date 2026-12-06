param(
  [string]$DevKitPath = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($DevKitPath)) {
  $DevKitPath = $env:WEBHOME_DEVKIT_PATH
}
if ([string]::IsNullOrWhiteSpace($DevKitPath)) {
  throw "Pass -DevKitPath or set WEBHOME_DEVKIT_PATH."
}
if (-not (Test-Path -LiteralPath $DevKitPath -PathType Container)) {
  throw "WebHome DevKit directory does not exist: $DevKitPath"
}

$resolved = (Resolve-Path -LiteralPath $DevKitPath).Path
$env:WEBHOME_DEVKIT_PATH = $resolved

Write-Host "== WebHome DevKit integration check =="
Write-Host "DevKit: $resolved"

flutter test --no-pub tools/webhome_devkit_integration_test.dart
exit $LASTEXITCODE
