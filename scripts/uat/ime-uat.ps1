# IME UAT evidence collector for the real installed TeaCell exe (X-08/X-09/X-10).
# It reuses the SendInput + TSF profile-switch approach proven on the spike app
# (prototypes/flutter-spike/scripts/ime-auto.ps1) and collects screenshots,
# Win32 focus details and (if available) UIA focused-element text at each step.
#
# IMPORTANT: the real app has no JSON probe log like the spike app had. This
# script therefore does NOT auto-claim PASS for the IME text behavior: it writes
# evidence and leaves verdict = "manual_review_required" so screenshots/UIA text
# (or an optional -ProbeLogPath diagnostic log) are reviewed honestly.
# The screenshots are taken from the window rect; clicking the input field needs
# explicit physical-pixel coordinates via -InputX/-InputY (use launch-and-shot
# first to locate it), unless UIA finds an Edit control.
# Windows PowerShell 5.1 / PowerShell 7+ compatible; ASCII-only.
#
# Usage:
#   pwsh scripts/uat/ime-uat.ps1 -ExePath <exe> -Ime MicrosoftPinyin -InputX 700 -InputY 540 -Scale 100
#   pwsh scripts/uat/ime-uat.ps1 -ExePath <exe> -Ime SogouPinyin -InputX 700 -InputY 540 -Scale 150
#   pwsh scripts/uat/ime-uat.ps1 -ExePath <exe> -Ime SogouPinyin -NoLaunch -ProbeLogPath <jsonl>

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$ExePath,
    [ValidateSet('MicrosoftPinyin','SogouPinyin')][string]$Ime = 'MicrosoftPinyin',
    [ValidateSet('', '100','150')][string]$Scale = '',
    [string]$OutDir = '',
    [string]$RepoRoot = '',
    [int]$InputX = -1,
    [int]$InputY = -1,
    [int]$WaitTimeoutSec = 40,
    [int]$ComposeWaitMs = 1500,
    [int]$PostEnterWaitMs = 600,
    [string]$ProbeLogPath = '',
    [switch]$NoLaunch,
    [switch]$CloseAfter,
    [switch]$NoRestoreIme
)

. (Join-Path $PSScriptRoot 'common.ps1')
Assert-WindowsPlatform

$ErrorActionPreference = 'Stop'
$timestamp = Get-UatTimestamp
if (-not $RepoRoot) { $RepoRoot = Get-RepoRoot }
if (-not $OutDir) { $OutDir = Join-Path $RepoRoot ("build-cache\uat\evidence\ime-{0}-{1}" -f $Ime, $timestamp) }
$reportPath = Join-Path $OutDir 'report.json'

$report = [ordered]@{
    script    = 'scripts/uat/ime-uat.ps1'
    startedAt = Get-UatIsoNow
    ime       = $Ime
    exePath   = $ExePath
    checks    = New-Object 'System.Collections.Generic.List[object]'
    steps     = New-Object 'System.Collections.Generic.List[object]'
    verdict   = 'manual_review_required'
    verdict_note = 'Evidence only: review screenshots/UIA text (or optional probe log) before marking X-08/X-09/X-10 pass/fail. Automated result=ok means the input sequence and evidence capture completed.'
    error     = $null
    result    = 'failed'
}

function Add-Check {
    param([string]$Name, [bool]$Passed, [string]$Detail)
    $report.checks.Add([ordered]@{ name = $Name; passed = $Passed; detail = $Detail })
}

$imeSource = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class UatIme {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc cb, IntPtr lParam);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, UIntPtr extra);
    [DllImport("user32.dll", SetLastError = true)] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint code, uint mapType);
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr ctx);
    [DllImport("user32.dll")] public static extern IntPtr GetKeyboardLayout(uint tid);
    [DllImport("user32.dll")] public static extern bool GetGUIThreadInfo(uint tid, ref GUITHREADINFO info);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("msctf.dll", PreserveSig = true)] static extern int TF_CreateInputProcessorProfiles(out IntPtr pp);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct GUITHREADINFO {
        public int cbSize; public uint flags;
        public IntPtr hwndActive, hwndFocus, hwndCapture, hwndMenuOwner, hwndMoveSize, hwndCaret;
        public RECT rcCaret;
    }
    [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)] public struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)] public struct INPUTUNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] public struct INPUT { public uint type; public INPUTUNION u; }
    [StructLayout(LayoutKind.Sequential)] public struct TF_INPUTPROCESSORPROFILE {
        public uint dwProfileType; public ushort langid; public Guid clsid; public Guid guidProfile; public Guid catid;
        public IntPtr hklSubstitute; public uint dwCaps; public IntPtr hkl; public uint dwFlags;
    }
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate int ActivateProfileFn(IntPtr self, uint profileType, ushort langid, IntPtr clsid, IntPtr guidProfile, IntPtr hkl, uint flags);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate int GetActiveProfileFn(IntPtr self, IntPtr catid, IntPtr pProfile);
    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    delegate int QueryInterfaceFn(IntPtr self, ref Guid iid, out IntPtr ppv);
    static readonly Guid IID_ITfInputProcessorProfileMgr = new Guid("71c6e74c-0f28-11d8-a82a-00065b84435c");
    static readonly Guid GUID_TFCAT_TIP_KEYBOARD = new Guid("34745c63-b2f0-4784-8b67-5e12c8701a31");
    static ushort gLang = 0;
    static Guid gClsid = Guid.Empty;
    static Guid gGuid = Guid.Empty;
    static uint gFlags = 0;
    static IntPtr PinGuid(Guid g, out GCHandle h) {
        byte[] b = g.ToByteArray();
        h = GCHandle.Alloc(b, GCHandleType.Pinned);
        return h.AddrOfPinnedObject();
    }
    static int GetMgr(out IntPtr mgr) {
        IntPtr profiles;
        int hr = TF_CreateInputProcessorProfiles(out profiles);
        if (hr != 0) { mgr = IntPtr.Zero; return hr; }
        Guid iid = IID_ITfInputProcessorProfileMgr;
        // Call the COM vtable QueryInterface directly so the same C# compiles on
        // both the .NET Framework (Windows PowerShell 5.1) and .NET 8+ (PowerShell 7)
        // where Marshal.QueryInterface switched from "ref Guid" to "in Guid".
        IntPtr vtbl = Marshal.ReadIntPtr(profiles, 0);
        var qi = (QueryInterfaceFn)Marshal.GetDelegateForFunctionPointer(
            Marshal.ReadIntPtr(vtbl, 0), typeof(QueryInterfaceFn));
        hr = qi(profiles, ref iid, out mgr);
        Marshal.Release(profiles);
        return hr;
    }
    public static int Activate(string clsid, string guid, ushort langid, uint flags) {
        IntPtr mgr; int hr = GetMgr(out mgr);
        if (hr != 0) return hr;
        try {
            IntPtr vtbl = Marshal.ReadIntPtr(mgr, 0);
            var fn = (ActivateProfileFn)Marshal.GetDelegateForFunctionPointer(
                Marshal.ReadIntPtr(vtbl, 3 * IntPtr.Size), typeof(ActivateProfileFn));
            Guid c = new Guid(clsid), p = new Guid(guid);
            GCHandle hc, hp;
            IntPtr pc = PinGuid(c, out hc), pp = PinGuid(p, out hp);
            try { return fn(mgr, 1, langid, pc, pp, IntPtr.Zero, flags); }
            finally { hc.Free(); hp.Free(); }
        } finally { Marshal.Release(mgr); }
    }
    public static bool RefreshActive() {
        gClsid = Guid.Empty; gGuid = Guid.Empty; gLang = 0; gFlags = 0;
        IntPtr mgr; int hr = GetMgr(out mgr);
        if (hr != 0) return false;
        try {
            IntPtr vtbl = Marshal.ReadIntPtr(mgr, 0);
            var fn = (GetActiveProfileFn)Marshal.GetDelegateForFunctionPointer(
                Marshal.ReadIntPtr(vtbl, 10 * IntPtr.Size), typeof(GetActiveProfileFn));
            Guid cat = GUID_TFCAT_TIP_KEYBOARD;
            GCHandle hc; IntPtr pc = PinGuid(cat, out hc);
            int size = Marshal.SizeOf(typeof(TF_INPUTPROCESSORPROFILE));
            IntPtr buf = Marshal.AllocHGlobal(size);
            try {
                for (int i = 0; i < size; i++) Marshal.WriteByte(buf, i, 0);
                int r = fn(mgr, pc, buf);
                if (r != 0) return false;
                var p = (TF_INPUTPROCESSORPROFILE)Marshal.PtrToStructure(buf, typeof(TF_INPUTPROCESSORPROFILE));
                gLang = p.langid; gClsid = p.clsid; gGuid = p.guidProfile; gFlags = p.dwFlags;
                return true;
            } finally { Marshal.FreeHGlobal(buf); hc.Free(); }
        } finally { Marshal.Release(mgr); }
    }
    public static string ActiveInfo() {
        return string.Format("langid=0x{0:X4} clsid={1} guid={2} flags=0x{3:X}", gLang, gClsid.ToString(), gGuid.ToString(), gFlags);
    }
    public static string ActiveSerialized() {
        return string.Format("{0}|{1}|{2}|{3}", string.Format("0x{0:X4}", gLang), gClsid.ToString(), gGuid.ToString(), string.Format("0x{0:X}", gFlags));
    }
    public static string ActiveClsid() { return gClsid.ToString(); }
    public static string ActiveGuid() { return gGuid.ToString(); }
    public static string Cls(IntPtr h) { var sb = new StringBuilder(256); GetClassName(h, sb, sb.Capacity); return sb.ToString(); }
    public static string WinText(IntPtr h) { var sb = new StringBuilder(512); GetWindowText(h, sb, sb.Capacity); return sb.ToString(); }
    public static IntPtr Find(uint pid, string cls) {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr h, IntPtr l) {
            uint p; GetWindowThreadProcessId(h, out p);
            if (p == pid && Cls(h) == cls) { found = h; return false; }
            return true;
        }, IntPtr.Zero);
        return found;
    }
    public static int[] GetRectArray(IntPtr h) {
        RECT r;
        if (!GetWindowRect(h, out r)) return null;
        return new int[] { r.Left, r.Top, r.Right, r.Bottom };
    }
    public static uint Key(ushort vk, bool up) {
        var inp = new INPUT[1]; inp[0].type = 1;
        inp[0].u.ki.wVk = vk;
        inp[0].u.ki.wScan = (ushort)MapVirtualKey(vk, 0);
        inp[0].u.ki.dwFlags = up ? 2u : 0u;
        uint n = SendInput(1, inp, Marshal.SizeOf(typeof(INPUT)));
        if (n != 1) throw new Exception("SendInput failed n=" + n + " err=" + Marshal.GetLastWin32Error());
        return n;
    }
    public static void Tap(ushort vk, int holdMs) {
        Key(vk, false); System.Threading.Thread.Sleep(holdMs); Key(vk, true);
    }
    public static void Click(int x, int y) {
        SetCursorPos(x, y); System.Threading.Thread.Sleep(80);
        mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(60);
        mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
    }
    public static string FocusInfo(IntPtr window) {
        uint pid; uint tid = GetWindowThreadProcessId(window, out pid);
        var g = new GUITHREADINFO(); g.cbSize = Marshal.SizeOf(typeof(GUITHREADINFO));
        bool ok = GetGUIThreadInfo(tid, ref g);
        return string.Format("ok={0} active=0x{1:X}({2}) focus=0x{3:X}({4})",
            ok, g.hwndActive.ToInt64(), Cls(g.hwndActive), g.hwndFocus.ToInt64(), Cls(g.hwndFocus));
    }
    public static string LayoutOfWindow(IntPtr window) {
        uint pid; uint tid = GetWindowThreadProcessId(window, out pid);
        long hkl = GetKeyboardLayout(tid).ToInt64();
        return string.Format("tid={0} hkl=0x{1:X8} langid=0x{2:X4}", tid, hkl, (hkl & 0xFFFF));
    }
}
'@
if (-not ('UatIme' -as [type])) { Add-Type -TypeDefinition $imeSource }
try { [void][UatIme]::SetThreadDpiAwarenessContext([IntPtr](-4)) } catch { }

function Get-FocusedUiaText {
    $result = [ordered]@{ available = $false; name = $null; value = $null; controlType = $null; valuePattern = $false; error = $null }
    try {
        Add-Type -AssemblyName UIAutomationClient
        Add-Type -AssemblyName UIAutomationTypes
        $focused = [System.Windows.Automation.AutomationElement]::FocusedElement
        if ($null -eq $focused) { $result.error = 'FocusedElement is null'; return $result }
        $result.available = $true
        try { $result.controlType = [string]$focused.Current.ControlType.ProgrammaticName } catch { }
        try { $result.name = [string]$focused.Current.Name } catch { }
        try {
            $vp = $focused.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern)
            if ($null -ne $vp) { $result.valuePattern = $true; $result.value = [string]$vp.Current.Value }
        } catch {
            $result.error = 'ValuePattern unavailable: ' + $_.Exception.Message
        }
    } catch {
        $result.error = $_.Exception.Message
    }
    return $result
}

function Get-CurrentScalePercent {
    try {
        $key = Get-Item -LiteralPath 'HKCU:\Control Panel\Desktop\WindowMetrics' -ErrorAction SilentlyContinue
        if ($null -eq $key) { return $null }
        $vals = @($key.GetValueNames())
        if ($vals -notcontains 'AppliedDPI') { return $null }
        $dpi = [int]$key.GetValue('AppliedDPI')
        if ($dpi -le 0) { return $null }
        return [math]::Round([double]$dpi / 96.0 * 100.0, 2)
    } catch { return $null }
}

function Invoke-KeyStream {
    param([int[]]$VkCodes, [int]$GapMs = 120)
    foreach ($vk in $VkCodes) {
        [UatIme]::Tap([uint16]$vk, 45)
        Start-Sleep -Milliseconds $GapMs
    }
}

$proc = $null
$startedByScript = $false
$hwnd = [IntPtr]::Zero
$topmostSet = $false
$origActiveOk = $false
$origSerialized = ''
$origInfo = '<unavailable>'
$origParts = @()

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
        scaleArgument = $Scale
        currentAppliedDpiPercent = (Get-CurrentScalePercent)
    }
    if ($Scale) {
        $detected = $report.environment.currentAppliedDpiPercent
        $scaleOk = ($null -ne $detected -and [math]::Abs([double]$detected - [double]$Scale) -lt 0.01)
        Add-Check 'scale_matches_expected' $scaleOk ("expected=$Scale% detected=$detected (if mismatch, sign out/in after display-scale.ps1 -Set $Scale before running this row)")
    }

    $existing = @(Get-RunningAppProcesses)
    if ($existing.Count -gt 0) {
        if ($NoLaunch) {
            $proc = Get-Process -Id ([int]$existing[0].id) -ErrorAction Stop
        } else {
            # Use the already-running instance rather than launching a second one.
            $proc = Get-Process -Id ([int]$existing[0].id) -ErrorAction Stop
        }
    } else {
        if ($NoLaunch) { throw 'No running TeaCell process found and -NoLaunch was specified.' }
        $proc = Start-Process -FilePath $exeFull -WorkingDirectory (Split-Path -Parent $exeFull) -PassThru
        $startedByScript = $true
    }
    $report.pid = $proc.Id
    Add-Check 'app_running' ($null -ne $proc) ("pid=$($proc.Id) launchedByScript=$startedByScript")

    $hwnd = [IntPtr]::Zero
    $deadline = (Get-Date).AddSeconds($WaitTimeoutSec)
    while ((Get-Date) -lt $deadline) {
        if ($proc.HasExited) { break }
        $hwnd = [UatIme]::Find([uint32]$proc.Id, 'FLUTTER_RUNNER_WIN32_WINDOW')
        if ($hwnd -eq [IntPtr]::Zero) {
            try { $proc.Refresh(); if ($proc.MainWindowHandle -ne [IntPtr]::Zero) { $hwnd = $proc.MainWindowHandle } } catch { }
        }
        if ($hwnd -ne [IntPtr]::Zero) { break }
        Start-Sleep -Milliseconds 200
    }
    if ($hwnd -eq [IntPtr]::Zero) { throw "Main window not found for pid=$($proc.Id) within ${WaitTimeoutSec}s." }
    Add-Check 'main_window_found' $true ("hwnd=0x{0:X}" -f $hwnd.ToInt64())

    [void][UatIme]::ShowWindow($hwnd, 9)
    $topmostSet = [bool][UatIme]::SetWindowPos($hwnd, [IntPtr](-1), 0, 0, 0, 0, (0x0001 -bor 0x0002 -bor 0x0040))
    Start-Sleep -Milliseconds 400

    # Capture original active TIP so the owner's desktop is left as found.
    $origActiveOk = [UatIme]::RefreshActive()
    if ($origActiveOk) {
        $origSerialized = [UatIme]::ActiveSerialized()
        $origInfo = [UatIme]::ActiveInfo()
        $origParts = $origSerialized -split '\|'
    }
    $report.originalTip = [ordered]@{ active = $origActiveOk; info = $origInfo; serialized = $origSerialized }
    if (-not $origActiveOk -and -not $NoRestoreIme) {
        Add-Check 'original_tip_read' $false 'RefreshActive failed; refusing to switch IME because -NoRestoreIme was not passed'
        throw 'Could not read the original active input profile (RefreshActive failed); refusing to switch IME because the original TIP cannot be restored. Pass -NoRestoreIme only if you explicitly accept not restoring the input method.'
    }

    $targets = @{
        MicrosoftPinyin = @{ clsid = '81D4E9C9-1D3B-41BC-9E6C-4B40BF79E35E'; guid = 'FA550B04-5AD7-411F-A5AC-CA038EC515D7' }
        SogouPinyin     = @{ clsid = 'E7EA138E-69F8-11D7-A6EA-00065B844310'; guid = 'E7EA138F-69F8-11D7-A6EA-00065B844311' }
    }
    $target = $targets[$Ime]
    $langId = [uint16]0x0804
    $forSession = [uint32]0x20000000
    $hr = [UatIme]::Activate($target.clsid, $target.guid, $langId, $forSession)
    Start-Sleep -Milliseconds 700
    $activeOk = [UatIme]::RefreshActive()
    $activeInfo = if ($activeOk) { [UatIme]::ActiveInfo() } else { '<GetActiveProfile failed>' }
    $report.tipSwitch = [ordered]@{
        ime = $Ime
        clsid = $target.clsid
        guid = $target.guid
        activateHr = ("0x{0:X8}" -f $hr)
        verifiedActive = $activeInfo
    }
    Add-Check 'tip_switch_reference' ($hr -eq 0) ("ActivateProfile hr=0x{0:X8}" -f $hr)
    $exact = $activeOk -and ([UatIme]::ActiveClsid().ToLowerInvariant() -eq $target.clsid.ToLowerInvariant()) -and ([UatIme]::ActiveGuid().ToLowerInvariant() -eq $target.guid.ToLowerInvariant())
    Add-Check 'tip_switch_exact_profile' $exact ("expected clsid=$($target.clsid) guid=$($target.guid); actual=$activeInfo")

    # Bring app to foreground by clicking its title bar area, then verify.
    $rect = [UatIme]::GetRectArray($hwnd)
    if ($null -eq $rect) { throw 'GetWindowRect failed.' }
    $titleClickX = [int]$rect[0] + 240
    $titleClickY = [int]$rect[1] + 22
    [UatIme]::Click($titleClickX, $titleClickY)
    Start-Sleep -Milliseconds 350
    if ([UatIme]::GetForegroundWindow() -ne $hwnd) {
        [void][UatIme]::SetForegroundWindow($hwnd)
        Start-Sleep -Milliseconds 350
    }
    $fg = ([UatIme]::GetForegroundWindow() -eq $hwnd)
    Add-Check 'foreground_activation' $fg ("titleBarClick=($titleClickX,$titleClickY) focus=" + [UatIme]::FocusInfo($hwnd))
    if (-not $fg) {
        throw 'Target window is not in the foreground after title-bar activation; refusing to click the input box or send keys (SendInput would go to another window).'
    }
    $report.layout = [UatIme]::LayoutOfWindow($hwnd)

    # Focus the input box: explicit physical coords first, then UIA Edit control.
    $focusStrategy = 'none'
    if ($InputX -ge 0 -and $InputY -ge 0) {
        [UatIme]::Click($InputX, $InputY)
        $focusStrategy = 'explicit_coordinates'
        Start-Sleep -Milliseconds 450
    } else {
        try {
            Add-Type -AssemblyName UIAutomationClient
            Add-Type -AssemblyName UIAutomationTypes
            $root = [System.Windows.Automation.AutomationElement]::FromHandle($hwnd)
            $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::IsKeyboardFocusableProperty, $true)
            $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
            $clicked = $false
            foreach ($el in $all) {
                try {
                    $ct = [string]$el.Current.ControlType.ProgrammaticName
                    $r = $el.Current.BoundingRectangle
                    if (($ct -eq 'ControlType.Edit' -or $ct -eq 'ControlType.Document') -and $r.Width -gt 40 -and $r.Height -gt 12) {
                        [UatIme]::Click([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2))
                        $clicked = $true
                        $focusStrategy = 'uia_edit_control'
                        break
                    }
                } catch { }
            }
            if ($clicked) { Start-Sleep -Milliseconds 450 }
        } catch { }
        if ($focusStrategy -eq 'none') {
            $report.focusRequirement = 'Pass -InputX and -InputY (physical screen pixels) for the assistant input box. Use launch-and-shot.ps1 first and read the screenshot/window rect.'
            throw 'Could not focus an input box automatically: no -InputX/-InputY given and no UIA Edit control with bounds was found. Inspect the launch screenshot and rerun with explicit coordinates.'
        }
    }
    $focusInfo = [UatIme]::FocusInfo($hwnd)
    $report.focus = [ordered]@{ strategy = $focusStrategy; inputX = $InputX; inputY = $InputY; win32 = $focusInfo }
    Add-Check 'input_focus_attempted' $true ("strategy=$focusStrategy win32=$focusInfo")

    function Add-Step {
        param([string]$Name, [string]$ShotPath)
        $shotOk = $false
        if ($ShotPath) {
            $r = [UatIme]::GetRectArray($hwnd)
            if ($null -ne $r) {
                $w = [int]$r[2] - [int]$r[0]; $h = [int]$r[3] - [int]$r[1]
                if ($w -gt 0 -and $h -gt 0) { Save-ScreenCapture -Path $ShotPath -X ([int]$r[0]) -Y ([int]$r[1]) -Width $w -Height $h | Out-Null }
            }
            $shotOk = Test-Path -LiteralPath $ShotPath -PathType Leaf
        }
        $uia = Get-FocusedUiaText
        $step = [ordered]@{
            step = $Name
            at = Get-UatIsoNow
            screenshot = $ShotPath
            screenshotSaved = $shotOk
            foreground = ([UatIme]::GetForegroundWindow() -eq $hwnd)
            win32Focus = [UatIme]::FocusInfo($hwnd)
            uiaFocused = $uia
        }
        $report.steps.Add($step)
        return $step
    }

    $shot1 = Join-Path $OutDir '1_before.png'
    Add-Step -Name '1_before' -ShotPath $shot1 | Out-Null
    Start-Sleep -Milliseconds 200

    # s, h, i -> composing state
    Invoke-KeyStream -VkCodes @(0x53, 0x48, 0x49) -GapMs 120
    Start-Sleep -Milliseconds $ComposeWaitMs
    $shot2 = Join-Path $OutDir '2_composing.png'
    Add-Step -Name '2_composing' -ShotPath $shot2 | Out-Null

    # Enter #1 in composing state: must not submit a message.
    [UatIme]::Tap([uint16]0x0D, 55)
    Start-Sleep -Milliseconds $PostEnterWaitMs
    $shot3 = Join-Path $OutDir '3_after_enter1.png'
    Add-Step -Name '3_after_enter1' -ShotPath $shot3 | Out-Null

    # Continuation probe: 'a' then Esc cancels preedit.
    Invoke-KeyStream -VkCodes @(0x41) -GapMs 80
    Start-Sleep -Milliseconds 400
    $shot4a = Join-Path $OutDir '4_after_a.png'
    Add-Step -Name '4_after_a' -ShotPath $shot4a | Out-Null
    [UatIme]::Tap([uint16]0x1B, 45)
    Start-Sleep -Milliseconds 350
    $shot4b = Join-Path $OutDir '4_after_escape.png'
    Add-Step -Name '4_after_escape' -ShotPath $shot4b | Out-Null

    # Second round: shi + Space selects a Chinese candidate.
    Invoke-KeyStream -VkCodes @(0x53, 0x48, 0x49) -GapMs 120
    Start-Sleep -Milliseconds $ComposeWaitMs
    [UatIme]::Tap([uint16]0x20, 55)
    Start-Sleep -Milliseconds 800
    $shot5 = Join-Path $OutDir '5_after_space.png'
    Add-Step -Name '5_after_space' -ShotPath $shot5 | Out-Null

    # Enter #2 submits the committed Chinese text and clears the input.
    [UatIme]::Tap([uint16]0x0D, 55)
    Start-Sleep -Milliseconds 900
    $shot6 = Join-Path $OutDir '6_after_enter2.png'
    Add-Step -Name '6_after_enter2' -ShotPath $shot6 | Out-Null

    $shots = @($report.steps | Where-Object { $_.screenshotSaved })
    Add-Check 'screenshots_collected' ($shots.Count -eq $report.steps.Count) ("saved=$($shots.Count)/$($report.steps.Count)")

    # Optional probe log (only if a diagnostic env-var build writes one).
    if ($ProbeLogPath) {
        if (Test-Path -LiteralPath $ProbeLogPath -PathType Leaf) {
            $lines = @([System.IO.File]::ReadAllLines($ProbeLogPath, [System.Text.Encoding]::UTF8) | Where-Object { $_.Trim() -ne '' })
            $last = $null
            if ($lines.Count -gt 0) {
                try { $last = $lines[$lines.Count - 1] | ConvertFrom-Json } catch { $last = $null }
            }
            $report.probeLog = [ordered]@{ provided = $true; path = $ProbeLogPath; lines = $lines.Count; lastEntry = $last }
        } else {
            $report.probeLog = [ordered]@{ provided = $true; path = $ProbeLogPath; lines = 0; lastEntry = $null; note = 'file not found' }
        }
    } else {
        $report.probeLog = [ordered]@{ provided = $false; note = 'real app has no probe log'; path = $null; lines = 0; lastEntry = $null }
    }

    $report.result = 'ok'
} catch {
    $report.error = $_.Exception.Message
    [Console]::Error.WriteLine("ERROR: $($_.Exception.Message)")
} finally {
    if (-not $NoRestoreIme -and $origActiveOk -and $origParts.Count -ge 4) {
        try {
            $origLang = [Convert]::ToUInt16($origParts[0].Substring(2), 16)
            $origHr = [UatIme]::Activate($origParts[1], $origParts[2], $origLang, 0x20000000)
            Start-Sleep -Milliseconds 700
            $restoredOk = [UatIme]::RefreshActive()
            $restoredInfo = if ($restoredOk) { [UatIme]::ActiveInfo() } else { '<unavailable>' }
            $matchesOriginal = $false
            if ($restoredOk) {
                $restoredSerialized = [UatIme]::ActiveSerialized()
                $restoredParts = $restoredSerialized -split '\|'
                if ($restoredParts.Count -ge 3) {
                    $matchesOriginal = ($restoredParts[0].ToLowerInvariant() -eq $origParts[0].ToLowerInvariant()) -and
                                       ($restoredParts[1].ToLowerInvariant() -eq $origParts[1].ToLowerInvariant()) -and
                                       ($restoredParts[2].ToLowerInvariant() -eq $origParts[2].ToLowerInvariant())
                }
            }
            $report.restoreTip = [ordered]@{
                attempted = $true
                activateHr = ("0x{0:X8}" -f $origHr)
                expected = $origInfo
                actual = $restoredInfo
                matchesOriginal = $matchesOriginal
            }
            Add-Check 'original_tip_restored' ($matchesOriginal -and $origHr -eq 0) ("expected=$origInfo actual=$restoredInfo activateHr=0x{0:X8}" -f $origHr)
        } catch {
            $report.restoreTip = [ordered]@{ attempted = $true; error = $_.Exception.Message; expected = $origInfo }
            Add-Check 'original_tip_restored' $false ("error=" + $_.Exception.Message)
        }
    } elseif (-not $NoRestoreIme) {
        $report.restoreTip = [ordered]@{ attempted = $false; note = 'original active TIP was unavailable' }
    } else {
        $report.restoreTip = [ordered]@{ attempted = $false; note = 'skipped by -NoRestoreIme' }
    }
    if ($topmostSet -and $hwnd -ne [IntPtr]::Zero) {
        try {
            $notTopmostOk = [bool][UatIme]::SetWindowPos($hwnd, [IntPtr](-2), 0, 0, 0, 0, (0x0001 -bor 0x0002 -bor 0x0040))
            $report.windowRestore = [ordered]@{ attempted = $true; notTopmostOk = $notTopmostOk }
        } catch {
            $report.windowRestore = [ordered]@{ attempted = $true; error = $_.Exception.Message }
        }
    }
    if ($CloseAfter -and $startedByScript -and $null -ne $proc) {
        try {
            if (-not $proc.HasExited) {
                [void]$proc.CloseMainWindow()
                $deadline = (Get-Date).AddSeconds(15)
                while (-not $proc.HasExited -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 200 }
            }
            $report.closed = [ordered]@{ exited = $proc.HasExited; exitCode = $null }
            if ($proc.HasExited) { try { $report.closed.exitCode = $proc.ExitCode } catch { } }
        } catch { $report.closed = [ordered]@{ error = $_.Exception.Message } }
    }
}

$failed = @($report.checks | Where-Object { -not $_.passed })
if ($failed.Count -gt 0) { $report.result = 'failed' }
$report.finishedAt = Get-UatIsoNow
try { Write-JsonFile -Path $reportPath -Object $report } catch { [Console]::Error.WriteLine("WARN: failed to write report ${reportPath}: $($_.Exception.Message)") }

Write-Output ("ime=$Ime result=$($report.result) verdict=$($report.verdict) steps=$($report.steps.Count)")
if ($report.environment) { Write-Output ("scaleArgument=$($report.environment.scaleArgument) detectedPercent=$($report.environment.currentAppliedDpiPercent)") }
foreach ($step in $report.steps) {
    $u = $step.uiaFocused
    $uText = if ($null -ne $u -and $u.available) { "available valuePattern=$($u.valuePattern) value=$($u.value)" } else { "unavailable" }
    Write-Output ("step=$($step.step) shot=$($step.screenshotSaved) fg=$($step.foreground) uia=$uText")
}
foreach ($check in $failed) { Write-Output ("FAILED: " + $check.name + " - " + $check.detail) }
Write-Output ("report=$reportPath")
if ($report.result -ne 'ok') { exit 1 }
exit 0
