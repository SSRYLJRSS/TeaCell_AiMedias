# Launch the real installed TeaCell exe, wait for its main window, capture a PNG
# screenshot of the window (or whole screen), optionally dump the UIAutomation tree
# (to find out whether Flutter exposes readable UIA nodes), then close the window
# and confirm the process exits. Windows PowerShell 5.1 / PowerShell 7+; ASCII-only.
#
# Usage:
#   pwsh scripts/uat/launch-and-shot.ps1 -ExePath "$env:LOCALAPPDATA\TeaCell AI Media Manager\teacell_ai_media_manager.exe"
#   pwsh scripts/uat/launch-and-shot.ps1 -ExePath <exe> -DumpUia -NoClose
#
# Note: Flutter Windows accessibility/UIA exposure is probed here and reported
# honestly; if the tree only contains the top-level window, treat UIA text reads
# as unavailable and use screenshots (or the env-var diagnostic log suggestion in
# scripts/uat/README.md) instead.

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$ExePath,
    [string]$OutDir = '',
    [string]$RepoRoot = '',
    [int]$WaitTimeoutSec = 40,
    [int]$SettleMs = 4000,
    [int]$CloseTimeoutSec = 20,
    [string]$WindowTitle = '',
    [switch]$DumpUia,
    [switch]$WholeScreen,
    [switch]$NoClose,
    [switch]$ForceClose
)

. (Join-Path $PSScriptRoot 'common.ps1')
Assert-WindowsPlatform

$ErrorActionPreference = 'Stop'
$timestamp = Get-UatTimestamp
if (-not $RepoRoot) { $RepoRoot = Get-RepoRoot }
if (-not $OutDir) { $OutDir = Join-Path $RepoRoot ("build-cache\uat\evidence\launch-{0}" -f $timestamp) }
$shotPath = Join-Path $OutDir 'shot.png'
$uiaPath = Join-Path $OutDir 'uia-tree.txt'
$reportPath = Join-Path $OutDir 'report.json'

$report = [ordered]@{
    script    = 'scripts/uat/launch-and-shot.ps1'
    startedAt = Get-UatIsoNow
    exePath   = $ExePath
    checks    = New-Object 'System.Collections.Generic.List[object]'
    error     = $null
    result    = 'failed'
}

function Add-Check {
    param([string]$Name, [bool]$Passed, [string]$Detail)
    $report.checks.Add([ordered]@{ name = $Name; passed = $Passed; detail = $Detail })
}

$win32Source = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class UatWin32 {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [StructLayout(LayoutKind.Sequential)]
    public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
    [DllImport("user32.dll")]
    public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr lParam);
    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")]
    public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int GetClassName(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll")]
    public static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);
    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int cmd);
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")]
    public static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")]
    public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")]
    public static extern bool SetProcessDpiAwarenessContext(IntPtr value);

    public static string Title(IntPtr h) {
        var sb = new StringBuilder(512);
        GetWindowText(h, sb, sb.Capacity);
        return sb.ToString();
    }
    public static string Class(IntPtr h) {
        var sb = new StringBuilder(256);
        GetClassName(h, sb, sb.Capacity);
        return sb.ToString();
    }
    public static int[] GetRectArray(IntPtr h) {
        RECT r;
        if (!GetWindowRect(h, out r)) return null;
        return new int[] { r.Left, r.Top, r.Right, r.Bottom };
    }
    public static IntPtr FindMainWindow(uint pid, string titleFilter) {
        IntPtr best = IntPtr.Zero;
        long bestArea = 0;
        EnumWindows(delegate(IntPtr h, IntPtr l) {
            uint p;
            GetWindowThreadProcessId(h, out p);
            if (p != pid) return true;
            if (!IsWindowVisible(h)) return true;
            int[] r = GetRectArray(h);
            if (r == null) return true;
            int w = r[2] - r[0];
            int hgt = r[3] - r[1];
            if (w <= 0 || hgt <= 0) return true;
            string title = Title(h);
            if (!string.IsNullOrEmpty(titleFilter) && title.IndexOf(titleFilter, StringComparison.OrdinalIgnoreCase) < 0) return true;
            string cls = Class(h);
            if (cls == "FLUTTER_RUNNER_WIN32_WINDOW") { best = h; bestArea = (long)w * hgt; return false; }
            long area = (long)w * hgt;
            if (!string.IsNullOrEmpty(title) && area > bestArea) { best = h; bestArea = area; }
            return true;
        }, IntPtr.Zero);
        return best;
    }
}
'@
if (-not ('UatWin32' -as [type])) { Add-Type -TypeDefinition $win32Source }
try { [void][UatWin32]::SetProcessDpiAwarenessContext([IntPtr](-4)) } catch {
    try { [void][UatWin32]::SetProcessDPIAware() } catch { }
}

function Get-UiaTreeLines {
    param([IntPtr]$Hwnd, [string]$Path)
    $lines = New-Object 'System.Collections.Generic.List[string]'
    $count = 0
    try {
        Add-Type -AssemblyName UIAutomationClient
        Add-Type -AssemblyName UIAutomationTypes
        $root = [System.Windows.Automation.AutomationElement]::FromHandle($Hwnd)
        if ($null -eq $root) { return [ordered]@{ available = $false; nodeCount = 0; file = $null; error = 'AutomationElement.FromHandle returned null' } }
        $walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
        $stack = New-Object 'System.Collections.Generic.Stack[object]'
        $stack.Push([ordered]@{ element = $root; depth = 0 })
        while ($stack.Count -gt 0 -and $count -lt 1500) {
            $frame = $stack.Pop()
            $element = $frame.element
            $depth = [int]$frame.depth
            $count += 1
            $ctrlType = ''
            $name = ''
            $autoId = ''
            $className = ''
            $rect = ''
            try { $ctrlType = [string]$element.Current.ControlType.ProgrammaticName } catch { }
            try { $name = [string]$element.Current.Name } catch { }
            try { $autoId = [string]$element.Current.AutomationId } catch { }
            try { $className = [string]$element.Current.ClassName } catch { }
            try {
                $r = $element.Current.BoundingRectangle
                if (-not [double]::IsInfinity($r.X) -and -not [double]::IsNaN($r.X)) {
                    $rect = "[{0},{1},{2},{3}]" -f [int]$r.X, [int]$r.Y, [int]$r.Width, [int]$r.Height
                }
            } catch { }
            $lines.Add(("{0}|{1}|{2}|{3}|{4}|{5}" -f $depth, $ctrlType, ($name -replace "[\r\n]+", ' '), $autoId, $className, $rect))
            if ($depth -ge 12) { continue }
            try {
                $child = $walker.GetFirstChild($element)
                $children = New-Object 'System.Collections.Generic.List[object]'
                while ($null -ne $child) {
                    $children.Add($child)
                    $child = $walker.GetNextSibling($child)
                }
                for ($i = $children.Count - 1; $i -ge 0; $i--) {
                    $stack.Push([ordered]@{ element = $children[$i]; depth = ($depth + 1) })
                }
            } catch { }
        }
        Write-Utf8File -Path $Path -Text (($lines -join "`n") + "`n")
        return [ordered]@{ available = $true; nodeCount = $count; file = $Path; error = $null }
    } catch {
        return [ordered]@{ available = $false; nodeCount = $count; file = $null; error = $_.Exception.Message }
    }
}

try {
    if (-not (Test-Path -LiteralPath $ExePath -PathType Leaf)) { throw "ExePath not found: $ExePath" }
    $exeFull = (Resolve-Path -LiteralPath $ExePath).Path
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
    $report.exePath = $exeFull
    $report.environment = [ordered]@{
        computer  = $env:COMPUTERNAME
        os        = [System.Environment]::OSVersion.VersionString
        psVersion = $PSVersionTable.PSVersion.ToString()
        outDir    = $OutDir
    }
    $proc = Start-Process -FilePath $exeFull -WorkingDirectory (Split-Path -Parent $exeFull) -PassThru
    $report.pid = $proc.Id
    $deadline = (Get-Date).AddSeconds($WaitTimeoutSec)
    $hwnd = [IntPtr]::Zero
    while ((Get-Date) -lt $deadline) {
        if ($proc.HasExited) { break }
        $hwnd = [UatWin32]::FindMainWindow([uint32]$proc.Id, $WindowTitle)
        if ($hwnd -ne [IntPtr]::Zero) { break }
        Start-Sleep -Milliseconds 200
    }
    if ($proc.HasExited -and $hwnd -eq [IntPtr]::Zero) {
        $code = $null
        try { $code = $proc.ExitCode } catch { }
        Add-Check 'process_stayed_alive' $false ("exited early exitCode=$code within ${WaitTimeoutSec}s")
        throw "Process exited before a main window appeared (exitCode=$code)."
    }
    $windowFound = ($hwnd -ne [IntPtr]::Zero)
    Add-Check 'main_window_found' $windowFound ("hwnd=0x{0:X}" -f $hwnd.ToInt64())
    if (-not $windowFound) { throw "No visible main window for pid $($proc.Id) within ${WaitTimeoutSec}s." }

    try { if ([UatWin32]::IsIconic($hwnd)) { [void][UatWin32]::ShowWindow($hwnd, 9) } } catch { }
    try { [void][UatWin32]::SetForegroundWindow($hwnd) } catch { }
    Start-Sleep -Milliseconds $SettleMs

    # Re-resolve the window in case the first splash/placeholder window was replaced.
    $hwnd2 = [UatWin32]::FindMainWindow([uint32]$proc.Id, $WindowTitle)
    if ($hwnd2 -ne [IntPtr]::Zero) { $hwnd = $hwnd2 }
    $rect = [UatWin32]::GetRectArray($hwnd)
    $report.window = [ordered]@{
        hwnd   = ("0x{0:X}" -f $hwnd.ToInt64())
        title  = [UatWin32]::Title($hwnd)
        className = [UatWin32]::Class($hwnd)
        rect   = $rect
        wholeScreen = [bool]$WholeScreen
    }
    if ($WholeScreen -or $null -eq $rect) {
        Save-ScreenCapture -Path $shotPath | Out-Null
    } else {
        $w = [int]$rect[2] - [int]$rect[0]
        $h = [int]$rect[3] - [int]$rect[1]
        if ($w -le 0 -or $h -le 0) { Save-ScreenCapture -Path $shotPath | Out-Null }
        else { Save-ScreenCapture -Path $shotPath -X ([int]$rect[0]) -Y ([int]$rect[1]) -Width $w -Height $h | Out-Null }
    }
    $shotOk = Test-Path -LiteralPath $shotPath -PathType Leaf
    Add-Check 'screenshot_saved' $shotOk $shotPath
    $report.screenshot = $shotPath
    $report.screenshotBytes = if ($shotOk) { [int64](Get-Item -LiteralPath $shotPath).Length } else { 0 }

    if ($DumpUia) {
        $report.uia = Get-UiaTreeLines -Hwnd $hwnd -Path $uiaPath
    }

    if ($NoClose) {
        $report.keptOpen = $true
        $report.result = 'ok'
    } else {
        $closed = $proc.CloseMainWindow()
        $deadline = (Get-Date).AddSeconds($CloseTimeoutSec)
        while (-not $proc.HasExited -and (Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 200
        }
        if (-not $proc.HasExited) {
            [void][UatWin32]::PostMessage($hwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
            $deadline = (Get-Date).AddSeconds(5)
            while (-not $proc.HasExited -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 200 }
        }
        $forced = $false
        if (-not $proc.HasExited -and $ForceClose) {
            try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch { }
            $forced = $true
            Start-Sleep -Milliseconds 500
        }
        $exited = $proc.HasExited
        $exitCode = $null
        if ($exited) { try { $exitCode = $proc.ExitCode } catch { } }
        $report.close = [ordered]@{ closeMainWindowReturned = $closed; exited = $exited; exitCode = $exitCode; forced = $forced }
        Add-Check 'window_close_process_exited' $exited ("exited=$exited exitCode=$exitCode forced=$forced")
        if ($exited) { $report.result = 'ok' }
    }
} catch {
    $report.error = $_.Exception.Message
    [Console]::Error.WriteLine("ERROR: $($_.Exception.Message)")
}

$failed = @($report.checks | Where-Object { -not $_.passed })
if ($failed.Count -gt 0) { $report.result = 'failed' }
$report.finishedAt = Get-UatIsoNow
try { Write-JsonFile -Path $reportPath -Object $report } catch { [Console]::Error.WriteLine("WARN: failed to write report ${reportPath}: $($_.Exception.Message)") }

Write-Output ("result=$($report.result) pid=$($report.pid)")
if ($report.window) { Write-Output ("window=$($report.window.title) rect=$($report.window.rect -join ',')") }
if ($report.screenshot) { Write-Output ("screenshot=$($report.screenshot) bytes=$($report.screenshotBytes)") }
if ($report.uia) { Write-Output ("uia_available=$($report.uia.available) nodes=$($report.uia.nodeCount) error=$($report.uia.error)") }
foreach ($check in $failed) { Write-Output ("FAILED: " + $check.name + " - " + $check.detail) }
Write-Output ("report=$reportPath")
if ($report.result -ne 'ok') { exit 1 }
exit 0
