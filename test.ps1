# Run on Windows. GUI tests reserve a random ID in the current user's profile.
param(
    [string]$Compiler = $env:KLASSIC_EXE,
    [switch]$SkipGui
)
$ErrorActionPreference = 'Stop'
if (!$Compiler) {
    $Compiler = Join-Path $PSScriptRoot '..\klassic\target\release\klassic.exe'
    if (![IO.File]::Exists($Compiler)) { $Compiler = 'klassic.exe' }
}
$Compiler = (Get-Command $Compiler -CommandType Application | Select-Object -First 1).Source
Push-Location -LiteralPath $PSScriptRoot
try {
    & $Compiler --version
    foreach ($test in Get-ChildItem -LiteralPath tests -Filter '*.kl' -File | Sort-Object Name) {
        Write-Host "Running $($test.Name)"
        & $Compiler --deny-warnings $test.FullName
        if ($LASTEXITCODE -ne 0) { throw "Failed: $($test.Name) ($LASTEXITCODE)" }
    }
    & .\tests\build.ps1 -Compiler $Compiler
    & .\tests\quiet.ps1 -Compiler $Compiler
    if (!$SkipGui) { & .\tests\gui.ps1 -Compiler $Compiler }
} finally {
    Pop-Location
}
