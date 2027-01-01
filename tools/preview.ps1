# Render the real std.gui wizard with synthetic data. No installer is built or run.
# .\tools\preview.ps1 -State all -Output .\build\preview
# .\tools\preview.ps1 -State progress -Dark -Output .\build\progress-dark.png
param(
    [ValidateSet('initial','progress','completion','removing','upgrade','repair','downgrade','terms','blocked','dark','all')]
    [string[]]$State = @('initial'),
    [switch]$Dark,
    [string]$Output,
    [string]$Compiler = $env:KLASSIC_EXE
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$build = Join-Path $root 'build'
$work = Join-Path $build ('.preview-' + [guid]::NewGuid().ToString('N'))
$src = Join-Path $work 'src'
$exe = Join-Path $work 'Preview.exe'
if (!$Compiler) {
    $Compiler = Join-Path $root '..\klassic\target\release\klassic.exe'
    if (![IO.File]::Exists($Compiler)) { $Compiler = 'klassic.exe' }
}
if ($State -contains 'all') {
    $State = @('initial','progress','completion','removing','upgrade','repair','downgrade','terms','blocked')
    if (!$Dark) { $State += 'dark' }
}
if (!$Output) { $Output = Join-Path $build 'preview' }
$Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
$single = $Output -match '\.png$'
if ($single -and $State.Count -ne 1) { throw 'Use an output directory for multiple previews.' }

Add-Type -AssemblyName System.Drawing
if (!('KInstallerPreview' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class KInstallerPreview {
    delegate bool Visit(IntPtr hwnd, IntPtr arg);
    [StructLayout(LayoutKind.Sequential)]
    public struct Rect { public int Left, Top, Right, Bottom; }
    [DllImport("user32")] static extern bool EnumWindows(Visit visit, IntPtr arg);
    [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out int pid);
    [DllImport("user32", CharSet=CharSet.Unicode)]
    static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int size);
    [DllImport("user32")] public static extern bool ShowWindow(IntPtr hwnd, int cmd);
    [DllImport("user32")] public static extern bool GetWindowRect(IntPtr hwnd, out Rect bounds);
    [DllImport("user32")] public static extern uint GetDpiForWindow(IntPtr hwnd);
    [DllImport("user32")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr mode);
    [DllImport("user32")] public static extern bool PrintWindow(IntPtr hwnd, IntPtr dc, uint flags);
    [DllImport("dwmapi")] public static extern int DwmGetWindowAttribute(IntPtr hwnd, uint attribute, out Rect bounds, int size);

    public static IntPtr Find(int process) {
        IntPtr result = IntPtr.Zero;
        EnumWindows((window, unused) => {
            int pid;
            GetWindowThreadProcessId(window, out pid);
            if (pid != process) return true;
            var title = new StringBuilder(256);
            if (GetWindowText(window, title, title.Capacity) > 0 && title.ToString().Contains("Hello Klassic"))
                result = window;
            return result == IntPtr.Zero;
        }, IntPtr.Zero);
        return result;
    }
}
'@
}

function Save-WizardPreview([string]$Page, [string]$Theme, [string]$Path) {
    $proc = Start-Process -FilePath $exe -ArgumentList $Page,$Theme -WindowStyle Hidden -PassThru
    $previous = [KInstallerPreview]::SetThreadDpiAwarenessContext([IntPtr](-4))
    try {
        $timer = [Diagnostics.Stopwatch]::StartNew()
        do {
            if ($proc.HasExited) { throw "Preview exited with $($proc.ExitCode)." }
            if ($timer.Elapsed.TotalSeconds -gt 15) { throw 'Could not find the preview window.' }
            Start-Sleep -Milliseconds 100
            $hwnd = [KInstallerPreview]::Find($proc.Id)
        } while ($hwnd -eq [IntPtr]::Zero)
        if (!$proc.WaitForInputIdle(15000)) { throw 'The preview window did not initialize.' }
        [KInstallerPreview]::ShowWindow($hwnd, 4) | Out-Null # SW_SHOWNOACTIVATE
        Start-Sleep -Milliseconds 600
        if ($proc.HasExited -or [KInstallerPreview]::Find($proc.Id) -ne $hwnd) { throw 'Preview closed.' }
        $dpi = [KInstallerPreview]::GetDpiForWindow($hwnd)
        if ($dpi -ne 96) { Write-Warning "Native preview is at $dpi DPI. Use a 100% display for 96 DPI." }
        $r = [KInstallerPreview+Rect]::new()
        if (![KInstallerPreview]::GetWindowRect($hwnd, [ref]$r)) { throw 'Cannot measure preview window.' }
        $bitmap = [Drawing.Bitmap]::new($r.Right - $r.Left, $r.Bottom - $r.Top, [Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try {
            $graphics = [Drawing.Graphics]::FromImage($bitmap)
            try {
                $dc = $graphics.GetHdc()
                try {
                    if (![KInstallerPreview]::PrintWindow($hwnd, $dc, 2)) { throw 'PrintWindow failed.' }
                } finally { $graphics.ReleaseHdc($dc) }
            } finally { $graphics.Dispose() }
            # DWMWA_EXTENDED_FRAME_BOUNDS excludes the transparent resize border.
            $frame = [KInstallerPreview+Rect]::new()
            if ([KInstallerPreview]::DwmGetWindowAttribute($hwnd, 9, [ref]$frame, 16) -ne 0) { $frame = $r }
            $area = [Drawing.Rectangle]::new($frame.Left - $r.Left, $frame.Top - $r.Top,
                $frame.Right - $frame.Left, $frame.Bottom - $frame.Top)
            $image = $bitmap.Clone($area, $bitmap.PixelFormat)
            try { $image.Save($Path, [Drawing.Imaging.ImageFormat]::Png) } finally { $image.Dispose() }
        } finally { $bitmap.Dispose() }
        Get-Item -LiteralPath $Path
    } finally {
        [KInstallerPreview]::SetThreadDpiAwarenessContext($previous) | Out-Null
        if (!$proc.HasExited) { $proc.Kill(); $proc.WaitForExit() }
        $proc.Dispose()
    }
}

function Write-PreviewModule([string]$File, [string]$Text) {
    [IO.File]::WriteAllText((Join-Path $src $File), $Text, [Text.UTF8Encoding]::new($false))
}

try {
    $assets = [IO.Directory]::CreateDirectory((Join-Path $src 'assets'))
    Get-ChildItem -LiteralPath (Join-Path $root 'assets') -File -Filter '*.png' | Copy-Item -Destination $assets.FullName
    Copy-Item -LiteralPath (Join-Path $root 'src\manifest.kl') -Destination $src
    $wizard = [IO.File]::ReadAllText((Join-Path $root 'src\wizard.kl'))
    $hook = @'
  if(args().contains("progress") || args().contains("completion") || args().contains("terms")) after(win, 50, () => click(commit))
  run()
'@
    if (!$wizard.Contains('  run()')) { throw 'Cannot find wizard event loop.' }
    Write-PreviewModule 'wizard.kl' ($wizard.Replace('  run()', $hook))

    # Only the presentation and manifest code come from the app. All external
    # interactions (paths, shell, install, removal) are replaced in this build.
    Write-PreviewModule 'files.kl' @'
module files
export def emptyFolder(path: String): Boolean = true
export def pathKind(path: String): Int = 0
export def localAppData(): String = "C:\\Users\\User\\AppData\\Local"
export def exeFolder(): String = localAppData() + "\\Programs\\HelloKlassic"
export def withName(path: String, use: (Long) => 'a): 'a = __fail("not available in preview")
export def withBuffer(size: Long, use: (Long) => 'a): 'a = __fail("not available in preview")
'@
    Write-PreviewModule 'shell.kl' @'
module shell
export def installedPath(id: String): String = if(args().contains("upgrade") || args().contains("repair") || args().contains("downgrade")) "C:\\Apps\\" + id else ""
export def registeredHash(id: String): String = ""
export def registeredVersion(id: String): String = if(args().contains("repair")) "1.0.0" else if(args().contains("downgrade")) "2.0.0" else "0.9.0"
export def hasDesktop(id: String): Boolean = true
export def launchApp(folder: String, entry: String): Unit = ()
'@
    Write-PreviewModule 'engine.kl' @'
module engine
import manifest.{Product}
export def existingParent(path: String): String = path
export def uninstall(app: Product, root: String, expected: String, report: (Int, String) => Boolean, fromSetup: Boolean): String = ""
export def spaceAt(path: String, fresh: Boolean): Long = if(args().contains("blocked")) 1024L else 137438953472L
'@
    Write-PreviewModule 'main.kl' @'
import std.gui
import manifest.{Product}
import wizard.{showWizard}

setTheme(if(args().contains("dark")) "dark" else "light")
scriptDialogs(None)
val app = Product { id = "HelloKlassic"; name = "Hello Klassic"; version = "1.0.0"
  publisher = "KInstaller"; entry = "HelloKlassic.exe"; hashes = %[]; description = "" }
showWizard(app, args().contains("removing"), 11534336L, (folder, expected, desktop, report) => {
  val end = Time#nowMillis() + (if(args().contains("progress")) 15000L else 0L)
  while(report(62, "コピーしています…  HelloKlassic.exe") && Time#nowMillis() < end) sleep(40)
  ""
}, if(args().contains("terms")) "Hello Klassic  サンプル利用規約\n\nこの契約書は表示確認用のサンプルです。" else "")
'@
    & $Compiler build --windowed --icon (Join-Path $assets.FullName 'installer.png') (Join-Path $src 'main.kl') -o $exe
    if ($LASTEXITCODE -ne 0) { throw 'Preview build failed.' }
    $outDir = if ($single) { Split-Path $Output } else { $Output }
    [IO.Directory]::CreateDirectory($outDir) | Out-Null
    foreach ($page in $State) {
        $theme = if ($Dark -or $page -eq 'dark') { 'dark' } else { 'light' }
        $suffix = if ($Dark -and $page -ne 'dark') { '-dark' } else { '' }
        $path = if ($single) { $Output } else { Join-Path $Output "$page$suffix.png" }
        Save-WizardPreview $page.ToLowerInvariant() $theme $path
    }
} finally {
    if (Test-Path -LiteralPath $work) {
        $actual = (Resolve-Path -LiteralPath $work).ProviderPath
        if ($actual -ne $work -or [IO.Path]::GetDirectoryName($actual) -ne $build) {
            throw "Unexpected preview path: $actual"
        }
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
