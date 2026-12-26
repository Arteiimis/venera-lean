$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
if (-not (Test-Path -LiteralPath (Join-Path $root 'pubspec.yaml'))) {
    throw "Refusing to clean: $root is not the project root."
}
$build = Join-Path $root 'build'
if (-not (Test-Path -LiteralPath $build)) {
    Write-Host "Nothing to clean: $build"
    exit 0
}

try {
    Remove-Item -LiteralPath $build -Recurse -Force
}
catch {
    throw "Could not remove $build. Close Venera Lean and any process using its build outputs, then retry. $($_.Exception.Message)"
}
Write-Host "Removed $build (kept .dart_tool)"
