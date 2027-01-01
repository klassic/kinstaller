# Return only the absolute path on the success stream. Shared by local builds and CI.
param([string]$Compiler = $env:KLASSIC_EXE)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'KInstaller requires Windows.' }

$version = '0.17.0'
$archiveHash = '930177e13eff8de9486b26e14aee3767ba7ab3c6da9e0560b720d36dcac58c57'
$exeHash = '861e0c3e2e85b1ce311797726d60314ced24571e485ed9b54d2a060fa291d828'
$url = "https://github.com/klassic/klassic/releases/download/v$version/klassic-v$version-x86_64-pc-windows-msvc.zip"

function Assert-KlassicExecutable([string]$Path) {
    if (![IO.File]::Exists($Path) -or
        ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) -or
        (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $exeHash) {
        throw "Expected the official Klassic $version executable at '$Path'. Check -Compiler or KLASSIC_EXE. For a damaged cache, move the version directory aside and retry."
    }
}

if ($Compiler) {
    $path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Compiler)
    Assert-KlassicExecutable $path
    return $path
}

$build = Join-Path (Split-Path $PSScriptRoot) 'build'
$cache = Join-Path $build 'toolchains'
$destination = Join-Path $cache "klassic-$version"
$exe = Join-Path $destination 'klassic.exe'
foreach ($folder in $build, $cache, $destination) {
    if ((Test-Path -LiteralPath $folder) -and
        ([IO.File]::GetAttributes($folder) -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Refusing linked compiler cache directory: $folder"
    }
}
if (![IO.Directory]::Exists($destination)) {
    $stage = Join-Path $cache ('.download-' + [guid]::NewGuid().ToString('N'))
    $zip = Join-Path $stage 'klassic.zip'
    $unpacked = Join-Path $stage 'unpacked'
    [IO.Directory]::CreateDirectory($stage) | Out-Null
    try {
        Write-Host "Downloading Klassic $version from $url"
        Invoke-WebRequest -Uri $url -OutFile $zip -MaximumRetryCount 2 -RetryIntervalSec 2
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $archiveHash) {
            throw "Klassic $version archive SHA-256 mismatch. Download rejected."
        }
        Expand-Archive -LiteralPath $zip -DestinationPath $unpacked
        Assert-KlassicExecutable (Join-Path $unpacked 'klassic.exe')
        # Publish a complete directory. A concurrent build may have won the race.
        try { [IO.Directory]::Move($unpacked, $destination) }
        catch [IO.IOException] { if (![IO.Directory]::Exists($destination)) { throw } }
    } finally {
        $actual = (Resolve-Path -LiteralPath $stage).ProviderPath
        if ($actual -ne $stage -or [IO.Path]::GetDirectoryName($actual) -ne $cache) {
            throw "Unexpected download path: $actual"
        }
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
Assert-KlassicExecutable $exe
return $exe
