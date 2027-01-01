# Regression tests for author input. A rejected build must preserve the previous setup.
param([string]$Compiler = $env:KLASSIC_EXE)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$Compiler = & (Join-Path $root 'tools\resolve-klassic.ps1') -Compiler $Compiler
$builder = Join-Path $root 'build.ps1'
$build = Join-Path $root 'build'
$work = Join-Path $build ('.check-' + [guid]::NewGuid().ToString('N'))
$dist = Join-Path $work 'dist'
$setup = Join-Path $work 'Previous.exe'
$argsForBuild = @{
    Compiler = $Compiler
    SourceDir = $dist
    Entry = 'Example.exe'
    AppId = 'dev.example.App'
    Output = $setup
}

function Test-RejectedBuild([string]$Expected, [hashtable]$Changes = @{}) {
    $options = $argsForBuild.Clone()
    foreach ($change in $Changes.GetEnumerator()) { $options[$change.Key] = $change.Value }
    $message = ''
    try { & $builder @options | Out-Null } catch { $message = $_.Exception.Message }
    if (!$message.Contains($Expected)) { throw "Expected rejection '$Expected'. Got '$message'." }
    if ([IO.File]::ReadAllText($setup) -ne 'previous') { throw 'Existing setup was changed.' }
}

try {
    [IO.Directory]::CreateDirectory($dist) | Out-Null
    [IO.File]::WriteAllText($setup, 'previous')
    $app = Join-Path $dist 'Example.exe'
    [IO.File]::WriteAllText($app, 'bad')
    Test-RejectedBuild 'Missing MZ header'
    Test-RejectedBuild 'was not found' @{Entry = 'example.exe'}
    Test-RejectedBuild 'Invalid Windows name' @{Entry = '..\escape.exe'}
    Test-RejectedBuild 'Invalid Windows name' @{AppId = 'COM1'}
    Test-RejectedBuild 'Invalid Windows name' @{AppId = 'app.'}
    Test-RejectedBuild 'AppId must start' @{AppId = '.hidden'}
    Test-RejectedBuild 'single lines' @{Publisher = ("first" + [char]10 + "second")}
    Test-RejectedBuild 'separate from' @{Output = $app}
    if ([IO.File]::ReadAllText($app) -ne 'bad') { throw 'Entry was overwritten.' }
    [IO.File]::WriteAllText($app, 'MZ')
    Test-RejectedBuild 'Incomplete PE'
    $json = Join-Path $work 'bad.json'
    [IO.File]::WriteAllText($json, '{"Versionn":"2.0"}')
    Test-RejectedBuild 'Unknown or invalid setting' @{Config=$json}
    [IO.File]::WriteAllText($json, '{}')
    Test-RejectedBuild 'replace a build input' @{LicenseFile=$setup}
    [IO.File]::Copy($Compiler, $app, $true)
    Test-RejectedBuild 'replace the compiler' @{Output = $Compiler}
    foreach ($name in 'Uninstall.exe', '.kinstaller', 'LICENSE-Klassic.txt') {
        $path = Join-Path $dist $name
        [IO.Directory]::CreateDirectory($path) | Out-Null
        $expected = switch ($name) {
            'Uninstall.exe' { 'Reserved' }
            '.kinstaller' { 'Invalid Windows name' }
            'LICENSE-Klassic.txt' { 'must be a file' }
        }
        Test-RejectedBuild $expected
        [IO.Directory]::Delete($path)
    }
    $link = Join-Path $dist 'junction'
    $outside = [IO.Directory]::CreateDirectory((Join-Path $work 'outside'))
    New-Item -ItemType Junction -Path $link -Target $outside.FullName | Out-Null
    try { Test-RejectedBuild 'linked item' } finally { [IO.Directory]::Delete($link) }
    Write-Host 'Invalid package tests passed.'
} finally {
    if (Test-Path -LiteralPath $work) {
        $actual = (Resolve-Path -LiteralPath $work).ProviderPath
        if ($actual -ne $work -or [IO.Path]::GetDirectoryName($actual) -ne $build) {
            throw "Unexpected test path: $actual"
        }
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
