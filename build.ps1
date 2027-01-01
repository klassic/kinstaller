<#
.SYNOPSIS
Build a self-contained Windows x64 installer with Klassic 0.17.
.DESCRIPTION
With no arguments this builds the Hello Klassic demo. For another app, pass
a dedicated distribution folder. Every file in it will be shipped. The entry
must be the exact name of a top-level EXE. Keep AppId stable across updates.
.EXAMPLE
.\build.ps1 -SourceDir .\dist -Entry Notes.exe -AppId org.example.notes -Name "My Notes" -Publisher "Example" -Version 1.2.0
#>
[CmdletBinding()]
param(
    [string]$Config,
    [string]$LicenseFile,
    [string]$IconFile,
    [string]$SourceDir,
    [string]$Entry,
    [string]$AppId,
    [string]$Name,
    [string]$Publisher,
    [string]$Version = '1.0.0',
    [string]$Output,
    [string]$Compiler = $env:KLASSIC_EXE
)
$ErrorActionPreference = 'Stop'
if ($env:OS -ne 'Windows_NT') { throw 'Run this script on Windows.' }

function Assert-InstallerName([string]$Value) {
    if (!$Value -or $Value -ne $Value.Trim() -or
        $Value -match '(^\.|\.$|[\p{Cc}<>:"/\\|?*])' -or
        $Value -match '^(CON|CONIN\$|CONOUT\$|PRN|AUX|NUL|COM[1-9\u00b9\u00b2\u00b3]|LPT[1-9\u00b9\u00b2\u00b3]) *(\.|$)') {
        throw "Invalid Windows name: '$Value'"
    }
}

function Copy-InstallerFiles([IO.DirectoryInfo]$Source, [string]$Target) {
    # Validate each entry *before* descending. Dir#embedded follows links and
    # ignores dotfiles, both undesirable surprises in a distribution folder.
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($item in $Source.EnumerateFileSystemInfos()) {
        Assert-InstallerName $item.Name
        if (!$seen.Add($item.Name) -or $item.Name -eq 'Uninstall.exe' -or
            $item.Attributes -band ([IO.FileAttributes]'ReparsePoint, Hidden, System')) {
            throw "Reserved, duplicate, hidden or linked item: $($item.FullName)"
        }
        $dest = Join-Path $Target $item.Name
        if ($item -is [IO.DirectoryInfo]) {
            [IO.Directory]::CreateDirectory($dest) | Out-Null
            Copy-InstallerFiles $item $dest
        } else {
            if ($item.Length -gt 512MB) { throw "The maximum file size is 512 MiB: $($item.Name)" }
            [IO.File]::Copy($item.FullName, $dest)
        }
    }
}

function Build-WindowedApp([string]$Source, [string]$Destination, [string]$Icon) {
    & $Compiler build --windowed --icon $Icon $Source -o $Destination | Write-Host
    if ($LASTEXITCODE -ne 0) { throw "Klassic failed to build $Source (exit $LASTEXITCODE)." }
}

function Write-InstallerIndex([string]$Directory, [string]$Destination) {
    $paths = [IO.Directory]::GetFiles($Directory, '*', [IO.SearchOption]::AllDirectories)
    [string[]]$names = foreach ($path in $paths) { $path.Substring($Directory.Length + 1).Replace('\', '/') }
    [Array]::Sort($names, [StringComparer]::Ordinal)
    $lines = foreach ($relative in $names) {
        $hash = Get-FileHash -LiteralPath (Join-Path $Directory $relative) -Algorithm SHA256
        $hash.Hash.ToLowerInvariant() + [char]9 + $relative
    }
    [IO.File]::WriteAllText($Destination, ($lines -join [char]10), [Text.UTF8Encoding]::new($false))
}

if ($Config) {
    $file = Get-Item -LiteralPath $Config
    $settings = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($file.FullName))
    if ($settings -isnot [pscustomobject]) { throw 'Expected a JSON object.' }
    foreach ($field in $settings.PSObject.Properties) {
        if ($field.Name -notin 'SourceDir','Entry','AppId','Name','Version','Publisher','Output','LicenseFile','IconFile' -or
            $field.Value -isnot [string] -or [string]::IsNullOrWhiteSpace($field.Value)) {
            throw "Unknown or invalid setting: $($field.Name)"
        }
        if ($PSBoundParameters.ContainsKey($field.Name)) { continue }
        $setting = $field.Value
        if ($field.Name -in 'SourceDir','Output','LicenseFile','IconFile' -and ![IO.Path]::IsPathRooted($setting)) {
            $setting = Join-Path $file.DirectoryName $setting
        }
        Set-Variable -Name $field.Name -Value $setting
    }
    if (!$SourceDir) { throw 'Config requires SourceDir.' }
}
$demo = !$Config -and !$PSBoundParameters.ContainsKey('SourceDir')
if ($demo) {
    if ($Entry) { throw 'Specify -SourceDir when supplying -Entry.' }
    $Entry = 'HelloKlassic.exe'
    if (!$AppId) { $AppId = 'HelloKlassic' }
    if (!$Name) { $Name = 'Hello Klassic' }
    if (!$Publisher) { $Publisher = 'KInstaller' }
} else {
    if (!$SourceDir -or !$Entry -or !$AppId) { throw 'Specify -SourceDir, -Entry and -AppId together.' }
    if (!$Name) { $Name = $AppId }
    if (!$Publisher) { $Publisher = '-' }
}
if ($AppId -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9_.-]{0,59}\z') {
    throw 'AppId must start with a letter or digit and contain 1-60 ASCII letters, digits, dots, hyphens or underscores.'
}
foreach ($value in $AppId, $Entry, $Name) { Assert-InstallerName $value }
if ($Entry -notmatch '^.+\.exe$' -or $Entry -eq 'Uninstall.exe') { throw 'Entry must name a top-level EXE other than Uninstall.exe.' }
foreach ($value in $Publisher, $Version) {
    if ([string]::IsNullOrWhiteSpace($value) -or $value -match '\p{Cc}') {
        throw 'Publisher and Version must be non-empty single lines.'
    }
}
if (!$Compiler) {
    $Compiler = Join-Path $PSScriptRoot '..\klassic\target\release\klassic.exe'
    if (![IO.File]::Exists($Compiler)) { $Compiler = 'klassic.exe' }
}
$Compiler = (Get-Command $Compiler -CommandType Application | Select-Object -First 1).Source
$build = Join-Path $PSScriptRoot 'build'
if (!$Output) { $Output = Join-Path $build "$AppId-Setup.exe" }
$Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
Assert-InstallerName ([IO.Path]::GetFileName($Output))
if ($Output -notmatch '\.exe$') { throw 'Output must end in .exe.' }
if ((Test-Path -LiteralPath $Output) -and
    (Get-Item -LiteralPath $Output -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw 'Output cannot be a link.'
}
foreach ($inputPath in $Config,$LicenseFile,$IconFile) {
    if ($inputPath -and (Get-Item -LiteralPath $inputPath).FullName -eq $Output) { throw 'Output cannot replace a build input.' }
}
if ($Output -eq $Compiler) { throw 'Output cannot replace the compiler.' }
if (!$demo) {
    $source = Get-Item -LiteralPath $SourceDir -Force
    if ($source -isnot [IO.DirectoryInfo] -or $source.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'SourceDir must be a regular directory.'
    }
    $prefix = $source.FullName.TrimEnd('\') + '\'
    if ($Output.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -or
        "$build\".StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Choose a distribution folder separate from the build and output paths.'
    }
}

# Compile from a fresh snapshot. No caller-supplied strings become source code.
$stage = Join-Path $build ('.stage-' + [guid]::NewGuid().ToString('N'))
$src = Join-Path $stage 'src'
$payload = Join-Path $src 'payload'
try {
    [IO.Directory]::CreateDirectory($payload) | Out-Null
    Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'src') -Filter '*.kl' -File |
        Copy-Item -Destination $src
    $assets = Join-Path $PSScriptRoot 'assets'
    $images = [IO.Directory]::CreateDirectory((Join-Path $src 'assets'))
    Copy-Item -LiteralPath (Join-Path $assets 'setup.png') -Destination $images.FullName
    $program = Join-Path $payload $Entry
    if ($demo) {
        Build-WindowedApp (Join-Path $PSScriptRoot 'examples\hello.kl') $program (Join-Path $assets 'app.png')
    } else {
        Copy-InstallerFiles $source $payload
        if ((Get-ChildItem -LiteralPath $payload -File).Name -cnotcontains $Entry) {
            throw "Entry '$Entry' was not found. Match its spelling and case exactly."
        }
    }
    $inputFile = [IO.File]::OpenRead($program)
    try {
        if ($inputFile.ReadByte() -ne 77 -or $inputFile.ReadByte() -ne 90) {
            throw "Missing MZ header in '$Entry'. Supply a compiled Windows application."
        }
        $reader = [IO.BinaryReader]::new($inputFile)
        if ($inputFile.Length -lt 64) { throw 'Incomplete PE header.' }
        $inputFile.Position = 60
        $offset = $reader.ReadUInt32()
        if ($offset -lt 64 -or $offset -gt $inputFile.Length - 136) { throw 'Invalid PE offset.' }
        $inputFile.Position = $offset
        if ($reader.ReadUInt32() -ne 0x4550 -or $reader.ReadUInt16() -ne 0x8664 -or !$reader.ReadUInt16()) {
            throw 'Expected an x64 PE application.'
        }
        $inputFile.Position = $offset + 22
        if (($reader.ReadUInt16() -band 0x2002) -ne 2 -or $reader.ReadUInt16() -ne 0x20b) {
            throw 'Expected a PE32+ executable, not a DLL.'
        }
        $inputFile.Position = $offset + 92
        if ($reader.ReadUInt16() -notin 2,3) { throw 'Expected a GUI or console application.' }
    } finally { $inputFile.Dispose() }
    $terms = ''
    if ($LicenseFile) {
        $inputTerms = Get-Item -LiteralPath $LicenseFile
        if ($inputTerms.Length -gt 256KB) { throw 'LicenseFile exceeds 256 KiB.' }
        $terms = [Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes($inputTerms.FullName)).TrimStart([char]0xfeff)
        if ([string]::IsNullOrWhiteSpace($terms) -or $terms.Contains([char]0)) { throw 'Expected non-empty license text.' }
        $termsPath = Join-Path $payload 'License-Agreement.txt'
        if (Test-Path -LiteralPath $termsPath) { throw 'License-Agreement.txt is reserved with LicenseFile.' }
        [IO.File]::WriteAllText($termsPath, $terms, [Text.UTF8Encoding]::new($false))
    }
    [IO.File]::WriteAllText((Join-Path $src 'terms.txt'), $terms, [Text.UTF8Encoding]::new($false))
    $metadata = $AppId, $Name, $Version, $Publisher, $Entry -join [char]10
    [IO.File]::WriteAllText((Join-Path $src 'package.txt'), $metadata, [Text.UTF8Encoding]::new($false))
    $license = Join-Path $payload 'LICENSE-Klassic.txt'
    if ([IO.Directory]::Exists($license)) { throw 'LICENSE-Klassic.txt must be a file.' }
    if (![IO.File]::Exists($license)) {
        [IO.File]::Copy((Join-Path $PSScriptRoot 'LICENSE-Klassic.txt'), $license)
    }
    Write-InstallerIndex $payload (Join-Path $src 'index.txt')
    # Keep the receipt within the reader's bound, including its first line.
    $indexSize = (Get-Item -LiteralPath (Join-Path $src 'index.txt')).Length
    if ($indexSize + [Text.Encoding]::UTF8.GetByteCount($metadata) + 79 -gt 16MB) {
        throw 'The package index exceeds 16 MiB.'
    }
    $icon = if ($IconFile) { (Get-Item -LiteralPath $IconFile).FullName } else { Join-Path $assets 'installer.png' }
    Build-WindowedApp (Join-Path $src 'uninstall.kl') (Join-Path $src 'Uninstall.exe') $icon
    $setup = Join-Path $stage 'Setup.exe'
    Build-WindowedApp (Join-Path $src 'main.kl') $setup $icon
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Output)) | Out-Null
    $pending = "$Output.$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::Copy($setup, $pending)
        if ([IO.File]::Exists($Output)) {
            [IO.File]::Replace($pending, $Output, "$pending.bak")
            [IO.File]::Delete("$pending.bak")
        }
        else { [IO.File]::Move($pending, $Output) }
    } finally { [IO.File]::Delete($pending) }
    Write-Host "SHA256 $((Get-FileHash -LiteralPath $Output).Hash)  $Output"
    Get-Item -LiteralPath $Output
} finally {
    if (Test-Path -LiteralPath $stage) {
        $actual = (Resolve-Path -LiteralPath $stage).ProviderPath
        if ($actual -ne $stage -or [IO.Path]::GetDirectoryName($actual) -ne $build) {
            throw "Unexpected staging path: $actual"
        }
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
