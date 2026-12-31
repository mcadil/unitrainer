$ErrorActionPreference = "Stop"

if (-not (Get-Command dart -ErrorAction SilentlyContinue)) {
    Write-Error "ERROR: 'dart' was not found on PATH. Install Flutter/Dart and add flutter\bin to your User PATH."
    exit 1
}

& dart run "$PSScriptRoot\tool\build.dart" @args
exit $LASTEXITCODE
