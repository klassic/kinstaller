# Exercise the distributed EXE, configuration paths and Windows integration.
param([string]$Compiler = $env:KLASSIC_EXE)
$ErrorActionPreference = 'Stop'
$base = Split-Path $PSScriptRoot
$Compiler = & (Join-Path $base 'tools\resolve-klassic.ps1') -Compiler $Compiler
$id = 'KInstallerTest.' + [guid]::NewGuid().ToString('N')
$work = Join-Path $base "build\$id"
$dist = Join-Path $work 'dist'
$setup = Join-Path $work 'Test.exe'
$new = Join-Path $work 'Update.exe'
$config = Join-Path $work 'setup.json'
$root = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) "Programs\$id"
$key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\KInstaller.$id"
$desktop = Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) "$id.lnk"
$link = Join-Path ([Environment]::GetFolderPath('Programs')) "$id.lnk"
$log = Join-Path $work 'test setup.log'
function Invoke-Setup([string]$File, [string]$Flags, [int]$Expected) {
    $process = Start-Process -FilePath $File -ArgumentList $Flags -PassThru -WindowStyle Hidden
    try {
        if (!$process.WaitForExit(60000)) { $process.Kill(); throw "Timeout $Flags" }
        if ($process.ExitCode -ne $Expected) { throw "$Flags expected $Expected, got $($process.ExitCode)" }
    } finally { $process.Dispose() }
}
foreach ($path in $root,$work,$desktop,$link,$key) {
    if (Test-Path -LiteralPath $path) { throw "Test path exists: $path" }
}
[IO.Directory]::CreateDirectory($dist) | Out-Null
& $Compiler build --windowed (Join-Path $base 'examples\hello.kl') -o (Join-Path $dist 'Example.exe')
if ($LASTEXITCODE) { throw 'Fixture build failed.' }
[IO.File]::WriteAllText("$work\terms.txt", 'Sample terms')
[IO.File]::WriteAllText($config, (@{AppId=$id;Version='1.9';SourceDir='dist';Entry='Example.exe';Output='Test.exe';LicenseFile='terms.txt'} | ConvertTo-Json))
& "$base\build.ps1" -Config $config -Compiler $Compiler | Out-Null
& "$base\build.ps1" -Config $config -Compiler $Compiler -Version 1.10 -Output $new | Out-Null
$ok = '/quiet /acceptlicense'
Invoke-Setup $setup '/quiet /typo' 87
Invoke-Setup $setup '/quiet /repair' 1605
Invoke-Setup $setup '/quiet' 87
if (Test-Path $root) { throw 'Invalid options or missing consent installed files.' }
Invoke-Setup $setup ($ok + ' /desktop /log "' + $log + '"') 0
if (!(Test-Path $desktop) -or !(Test-Path $link) -or ![IO.File]::ReadAllText($log).Contains('100%  OK')) { throw 'Missing links or log.' }
Invoke-Setup $setup ($ok + ' /log "' + $log + '"') 1622
Invoke-Setup $new "$ok /repair" 1638
Invoke-Setup $new $ok 0
Invoke-Setup $setup $ok 1638
$installed = Get-ItemProperty -LiteralPath $key
if ($installed.DisplayVersion -ne '1.10' -or $installed.EstimatedSize -lt 1 -or
    $installed.InstallDate -notmatch '^\d{8}$' -or $installed.QuietUninstallString -ne ('"' + $root + '\Uninstall.exe" /quiet') -or
    !(Test-Path $desktop)) { throw 'Incorrect upgrade metadata.' }
[IO.File]::Delete("$root\License-Agreement.txt")
Invoke-Setup $new "$ok /repair" 0
if ([IO.File]::ReadAllText("$root\License-Agreement.txt") -ne 'Sample terms') { throw 'Repair failed.' }
[IO.File]::Delete("$root\Uninstall.exe")
Invoke-Setup $new '/quiet /uninstall' 0
foreach ($path in $root,$key,$desktop,$link) {
    if (Test-Path -LiteralPath $path) { throw "Uninstall left $path" }
}
$actual = (Resolve-Path -LiteralPath $work).ProviderPath
if ($actual -ne $work -or [IO.Path]::GetDirectoryName($actual) -ne (Join-Path $base 'build')) { throw 'Unexpected test path.' }
Remove-Item -LiteralPath $actual -Recurse -Force
Write-Host 'Quiet install, consent, upgrade, downgrade refusal, repair and removal passed.'
