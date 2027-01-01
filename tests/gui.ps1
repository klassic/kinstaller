# Interactive desktop required. Creates one random per-user app and removes it.
param([string]$Compiler = $env:KLASSIC_EXE)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$Compiler = & (Join-Path $root 'tools\resolve-klassic.ps1') -Compiler $Compiler
$id = 'KInstallerTest.' + [guid]::NewGuid().ToString('N')
$name = 'KInstaller テスト ' + $id.Substring(15, 12)
$setup = Join-Path $root "build\$id-Setup.exe"
$install = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) "Programs\$id"
$app = Join-Path $install 'HelloKlassic.exe'
$license = Join-Path $install 'LICENSE-Klassic.txt'
$receipt = Join-Path $install '.kinstaller'
$uninstaller = Join-Path $install 'Uninstall.exe'
$userFile = Join-Path $install '保存データ.txt'
$link = Join-Path ([Environment]::GetFolderPath('Programs')) "$name.lnk"
$desktop = Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) "$name.lnk"
$key = "Software\Microsoft\Windows\CurrentVersion\Uninstall\KInstaller.$id"
$registry = "HKCU:\$key"

# std.gui handles Space in each BUTTON subclass. Address only a named, enabled
# button in the process we just launched, without moving the mouse or using SendKeys.
if (!('KInstallerButtons' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class KInstallerButtons {
    delegate bool Visit(IntPtr hwnd, IntPtr unused);
    [DllImport("user32")] static extern bool EnumWindows(Visit visit, IntPtr param);
    [DllImport("user32")] static extern bool EnumChildWindows(IntPtr hwnd, Visit visit, IntPtr param);
    [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out int pid);
    [DllImport("user32")] static extern int GetWindowLongW(IntPtr hwnd, int index);
    [DllImport("user32")] static extern bool IsWindowEnabled(IntPtr hwnd);
    [DllImport("user32", CharSet=CharSet.Unicode)]
    static extern int GetClassName(IntPtr hwnd, StringBuilder text, int size);
    [DllImport("user32", CharSet=CharSet.Unicode)]
    static extern IntPtr SendMessageTimeout(IntPtr hwnd, uint msg, int size, StringBuilder text,
        uint flags, uint timeout, out IntPtr length);
    [DllImport("user32")] static extern bool PostMessageW(IntPtr hwnd, int msg, IntPtr wp, IntPtr lp);
    [DllImport("kernel32", CharSet=CharSet.Unicode)]
    static extern uint GetFinalPathNameByHandle(Microsoft.Win32.SafeHandles.SafeFileHandle file,
        StringBuilder text, int size, uint flags);

    public static string FinalPath(Microsoft.Win32.SafeHandles.SafeFileHandle file) {
        var path = new StringBuilder(32768);
        uint count = GetFinalPathNameByHandle(file, path, path.Capacity, 0);
        if (count == 0 || count >= path.Capacity) return "";
        return path.ToString().StartsWith(@"\\?\") ? path.ToString(4, path.Length - 4) : path.ToString();
    }

    public static string Press(int process, string caption) {
        var labels = new StringBuilder();
        IntPtr found = IntPtr.Zero;
        EnumWindows((window, unused) => {
            int owner;
            GetWindowThreadProcessId(window, out owner);
            if (owner != process || !IsWindowEnabled(window)) return true;
            EnumChildWindows(window, (child, param) => {
                int pid;
                GetWindowThreadProcessId(child, out pid);
                if (pid != process || (GetWindowLongW(child, -16) & 0x10000000) == 0) return true;
                var type = new StringBuilder(30);
                GetClassName(child, type, type.Capacity);
                bool button = type.ToString().Equals("BUTTON", StringComparison.OrdinalIgnoreCase);
                if (!button && !type.ToString().Equals("STATIC", StringComparison.OrdinalIgnoreCase)) return true;
                var text = new StringBuilder(512);
                IntPtr length;
                SendMessageTimeout(child, 13, text.Capacity, text, 2, 250, out length); // WM_GETTEXT
                if (text.Length > 0) labels.Append(text).Append(" / ");
                if (button && text.ToString() == caption && (GetWindowLongW(child, -16) & 0x08000000) == 0)
                    found = child;
                return found == IntPtr.Zero;
            }, IntPtr.Zero);
            return found == IntPtr.Zero;
        }, IntPtr.Zero);
        int actual;
        if (found != IntPtr.Zero && GetWindowThreadProcessId(found, out actual) != 0 && actual == process &&
            PostMessageW(found, 0x100, (IntPtr)32, (IntPtr)1) &&
            PostMessageW(found, 0x101, (IntPtr)32, (IntPtr)(-1073741823))) return null;
        return "Visible controls: " + labels;
    }
}
'@
}

function Invoke-TestWindow([string]$Program, [string[]]$Buttons, [scriptblock]$WhileOpen) {
    $proc = Start-Process -FilePath $Program -WindowStyle Hidden -PassThru
    try {
        if ($WhileOpen) {
            if (!$proc.WaitForInputIdle(15000)) { throw "$Program did not become ready." }
            & $WhileOpen
        }
        foreach ($button in $Buttons) {
            $timer = [Diagnostics.Stopwatch]::StartNew()
            do {
                if ($proc.HasExited) { throw "$Program exited before '$button' (exit $($proc.ExitCode))." }
                $waiting = [KInstallerButtons]::Press($proc.Id, $button)
                if (!$waiting) { break }
                if ($timer.Elapsed.TotalSeconds -gt 30) { throw "Timed out waiting for '$button'. $waiting" }
                Start-Sleep -Milliseconds 100
            } while ($true)
        }
        if (!$proc.WaitForExit(15000)) { throw "$Program did not close." }
        if ($proc.ExitCode -ne 0) { throw "$Program failed with exit code $($proc.ExitCode)." }
    } finally {
        if (!$proc.HasExited) { $proc.Kill(); $proc.WaitForExit() }
        $proc.Dispose()
    }
}

function Assert-TestInstallation {
    $installed = Get-ItemProperty -LiteralPath $registry
    if ($installed.KInstallerId -ne $id -or $installed.DisplayName -ne $name -or
        $installed.DisplayVersion -ne '1.0.0' -or $installed.InstallLocation -ne $install -or
        $installed.UninstallString -ne ('"' + $uninstaller + '"') -or
        $installed.KInstallerReceiptHash -ne (Get-FileHash -LiteralPath $receipt).Hash -or
        $installed.KInstallerLinkHash -ne (Get-FileHash -LiteralPath $link).Hash) {
        throw 'Windows registration does not match the installed app.'
    }
    $target = (New-Object -ComObject WScript.Shell).CreateShortcut($link).TargetPath
    if ($target -ne $app) { throw "Unexpected shortcut target $target." }
    $lines = [IO.File]::ReadAllLines($receipt)
    $hash = (Get-FileHash -LiteralPath $uninstaller).Hash
    if ($lines[0] -ne "KInstaller/1 $hash" -or $lines[1] -ne $id) { throw 'Bad receipt header.' }
    foreach ($file in $app, $license) {
        $expected = (Get-FileHash -LiteralPath $file).Hash + [char]9 + [IO.Path]::GetFileName($file)
        if ($lines -notcontains $expected) { throw "Bad receipt digest for $file." }
    }
}

foreach ($path in $setup, $install, $link, $desktop, $registry) {
    if (Test-Path -LiteralPath $path) { throw "Test path already exists: $path" }
}
try {
    & (Join-Path $root 'build.ps1') -Compiler $Compiler -AppId $id -Name $name -Output $setup | Out-Null
    Invoke-TestWindow $setup @('キャンセル')
    foreach ($path in $install, $link, $desktop, $registry) {
        if (Test-Path -LiteralPath $path) { throw "Cancel left $path." }
    }
    Invoke-TestWindow $setup @('インストール', '起動する')
    $timer = [Diagnostics.Stopwatch]::StartNew()
    do {
        $child = Get-Process -Name HelloKlassic -ErrorAction SilentlyContinue |
            Where-Object { $_.Path -eq $app } | Select-Object -First 1
        if ($child) { break }
        Start-Sleep -Milliseconds 100
    } while ($timer.Elapsed.TotalSeconds -lt 15)
    if (!$child) { throw 'The launch button did not start the installed application.' }
    try {
        [void]$child.Handle
        while ([KInstallerButtons]::Press($child.Id, '閉じる')) {
            if ($child.HasExited -or $timer.Elapsed.TotalSeconds -gt 30) { throw 'Cannot close launched app.' }
            Start-Sleep -Milliseconds 100
        }
        if (!$child.WaitForExit(15000) -or $child.ExitCode -ne 0) { throw "Launch test failed. Exited=$($child.HasExited), code=$($child.ExitCode)" }
    } finally {
        if (!$child.HasExited) { $child.Kill(); $child.WaitForExit() }
        $child.Dispose()
    }
    Assert-TestInstallation
    [IO.File]::WriteAllText($userFile, $id)
    $before = (Get-FileHash -LiteralPath $receipt).Hash
    Invoke-TestWindow $app @('閉じる') {
        # Replacing a running executable must fail and restore the old uninstaller.
        Invoke-TestWindow $setup @('修復', 'OK', 'キャンセル')
        Assert-TestInstallation
        if ((Get-FileHash -LiteralPath $receipt).Hash -ne $before -or
            [IO.Directory]::GetDirectories($install, '.rollback-*').Length) {
            throw 'Rollback left an inconsistent installation.'
        }
    }
    [IO.File]::Delete($license)
    Invoke-TestWindow $setup @('修復', '閉じる')
    Assert-TestInstallation
    [IO.File]::AppendAllText($license, $id)
    # Track this specific uninstaller through its rename. Other Temp files are unrelated.
    $hash = (Get-FileHash -LiteralPath $uninstaller).Hash
    $file = [IO.File]::Open($uninstaller, 'Open', 'Read', 'ReadWrite, Delete')
    try {
        Invoke-TestWindow $uninstaller @('アンインストール', '閉じる')
        $moved = [KInstallerButtons]::FinalPath($file.SafeFileHandle)
    } finally { $file.Dispose() }
    $temp = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'Temp'
    if ([IO.Path]::GetDirectoryName($moved) -eq $temp -and
        [IO.Path]::GetFileName($moved) -match '^KInstaller-[a-f0-9-]{36}\.tmp$' -and
        (Get-FileHash -LiteralPath $moved).Hash -eq $hash) {
        [IO.File]::Delete($moved)
    }
    foreach ($path in $app, $receipt, $uninstaller, $link, $desktop, $registry) {
        if (Test-Path -LiteralPath $path) { throw "Uninstall left $path." }
    }
    if ([IO.File]::ReadAllText($userFile) -ne $id -or ![IO.File]::ReadAllText($license).EndsWith($id)) {
        throw 'Uninstall lost user data or a modified file.'
    }
    # A second install must leave the old user directory alone.
    $alternative = Join-Path (Split-Path $install) "$id (2)\$id"
    Invoke-TestWindow $setup @('インストール','閉じる')
    if ((Get-ItemProperty $registry).InstallLocation -ne $alternative) { throw 'Expected isolated folder.' }
    Invoke-TestWindow $setup @('アンインストール…','戻る','キャンセル')
    if (!(Test-Path $registry)) { throw 'Removing after cancel.' }
    Invoke-TestWindow $setup @('アンインストール…','アンインストール','閉じる')
    if ((Test-Path $alternative) -or (Test-Path $registry) -or [IO.File]::ReadAllText($userFile) -ne $id) {
        throw 'Maintenance removal failed.'
    }
    [IO.Directory]::Delete((Split-Path $alternative))
    Write-Host 'GUI install, launch, files-in-use rollback, repair, uninstall and file preservation passed.'
} finally {
    # Only known artifacts from this run. Never remove an entire tree.
    if (Test-Path -LiteralPath $registry) {
        $item = Get-ItemProperty -LiteralPath $registry
        if ($item.KInstallerId -eq $id -and $item.InstallLocation -eq $install) {
            [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKey($key)
        }
    }
    foreach ($path in $setup, $link, $desktop) { [IO.File]::Delete($path) }
    if ([IO.Directory]::Exists($install) -and
        !([IO.File]::GetAttributes($install) -band [IO.FileAttributes]::ReparsePoint)) {
        foreach ($path in $app, $receipt, $uninstaller, $userFile, $license) { [IO.File]::Delete($path) }
        if (![IO.Directory]::GetFileSystemEntries($install).Length) { [IO.Directory]::Delete($install) }
    }
}
