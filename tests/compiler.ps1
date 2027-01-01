# Exercise the resolver in a disposable workspace without changing the real cache.
param([string]$Compiler = $env:KLASSIC_EXE)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$source = Join-Path $root 'tools\resolve-klassic.ps1'
$verified = & $source -Compiler $Compiler
$build = Join-Path $root 'build'
$work = Join-Path $build ('.compiler-' + [guid]::NewGuid().ToString('N'))
$resolver = Join-Path $work 'tools\resolve-klassic.ps1'
$cache = Join-Path $work 'build\toolchains'
$version = (& $verified --version) -replace '^klassic ', ''
$destination = Join-Path $cache "klassic-$version"
$exe = Join-Path $destination 'klassic.exe'

function Assert-RejectedCompiler([string]$Path, [string]$Expected) {
    $message = ''
    try { & $resolver -Compiler $Path 6>$null | Out-Null } catch { $message = $_.Exception.Message }
    if (!$message.Contains($Expected)) { throw "Expected '$Expected', got '$message'." }
}

try {
    [IO.Directory]::CreateDirectory((Split-Path $resolver)) | Out-Null
    Copy-Item -LiteralPath $source -Destination $resolver
    # Override only the resolver's network call, inside this test script's scope.
    function Invoke-WebRequest($Uri, $OutFile, $MaximumRetryCount, $RetryIntervalSec) {
        if ($Uri -notlike 'https://github.com/klassic/klassic/releases/download/*') { throw 'Unexpected source.' }
        [IO.File]::WriteAllText($OutFile, 'invalid archive')
    }
    Assert-RejectedCompiler '' 'archive SHA-256 mismatch'
    if ([IO.Directory]::GetFileSystemEntries($cache).Length) { throw 'Incomplete download left in cache.' }
    [IO.Directory]::CreateDirectory($destination) | Out-Null
    [IO.File]::WriteAllText($exe, 'invalid executable')
    Assert-RejectedCompiler '' 'Expected the official Klassic'
    Assert-RejectedCompiler $exe 'Expected the official Klassic'
    [IO.File]::Copy($verified, $exe, $true)
    if ((& $resolver -Compiler '') -ne $exe) { throw 'Offline cache lookup failed.' }
    Write-Host 'Klassic download rejection, executable validation and offline reuse passed.'
} finally {
    $actual = (Resolve-Path -LiteralPath $work).ProviderPath
    if ($actual -ne $work -or [IO.Path]::GetDirectoryName($actual) -ne $build) {
        throw "Unexpected test path: $actual"
    }
    Remove-Item -LiteralPath $actual -Recurse -Force
}
