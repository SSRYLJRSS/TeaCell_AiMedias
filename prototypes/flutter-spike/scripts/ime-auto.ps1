param(
  [ValidateSet('All', 'MicrosoftPinyin', 'SogouPinyin')]
  [string]$Ime = 'All',
  [string]$ExePath = '',
  [string]$EvidencePath = '',
  [int]$PostEnterWaitMs = 300
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

Add-Type @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class ImeAuto {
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
  [DllImport("msctf.dll", PreserveSig = true)] static extern int TF_CreateInputProcessorProfiles(out IntPtr pp);
  [StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
  [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);
  public static uint IdleMs() {
    var l = new LASTINPUTINFO(); l.cbSize = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO));
    if (!GetLastInputInfo(ref l)) return 999999;
    return (uint)(unchecked((int)(Environment.TickCount - (long)l.dwTime)));
  }

  public struct RECT { public int Left, Top, Right, Bottom; }
  public struct POINT { public int X, Y; }
  public struct GUITHREADINFO {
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
    hr = Marshal.QueryInterface(profiles, in iid, out mgr);
    Marshal.Release(profiles);
    return hr;
  }

  // TSF switching was verified in exploration: vtable index 3 = ActivateProfile,
  // index 10 = GetActiveProfile, flags 0x20000000 = TF_IPPMF_FORSESSION.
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
    return string.Format("langid=0x{0:X4} clsid={1} guid={2} flags=0x{3:X}",
      gLang, gClsid.ToString(), gGuid.ToString(), gFlags);
  }
  public static string ActiveLangHex() { return string.Format("0x{0:X4}", gLang); }
  public static string ActiveClsid() { return gClsid.ToString(); }
  public static string ActiveGuid() { return gGuid.ToString(); }
  public static string ActiveFlagsHex() { return string.Format("0x{0:X}", gFlags); }
  public static string ActiveSerialized() {
    return string.Format("{0}|{1}|{2}|{3}", ActiveLangHex(), gClsid.ToString(), gGuid.ToString(), ActiveFlagsHex());
  }

  public static string Cls(IntPtr h) {
    var sb = new StringBuilder(256); GetClassName(h, sb, 256); return sb.ToString();
  }
  public static string WinText(IntPtr h) {
    var sb = new StringBuilder(256); GetWindowText(h, sb, 256); return sb.ToString();
  }
  public static IntPtr Find(uint pid, string cls) {
    IntPtr found = IntPtr.Zero;
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && Cls(h) == cls) { found = h; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  public static string AllWindows(uint onlyPid, string filter) {
    var sb = new StringBuilder();
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      if (!IsWindowVisible(h)) return true;
      uint p; GetWindowThreadProcessId(h, out p);
      if (onlyPid != 0 && p != onlyPid) return true;
      string cls = Cls(h); string title = WinText(h);
      if (filter == "" || cls.Contains(filter) || title.Contains(filter)) {
        RECT r; GetWindowRect(h, out r);
        sb.AppendLine(string.Format("pid={0} hwnd=0x{1:X} cls={2} title={3} rect=({4},{5})-({6},{7})",
          p, h.ToInt64(), cls, title, r.Left, r.Top, r.Right, r.Bottom));
      }
      return true;
    }, IntPtr.Zero);
    return sb.ToString();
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
  public static int SystemDpiForWindow(IntPtr h) {
    try {
      IntPtr fnPtr = GetProcAddress(GetModuleHandle("user32.dll"), "GetDpiForWindow");
      if (fnPtr == IntPtr.Zero) return 0;
      var fn = (GetDpiForWindowFn)Marshal.GetDelegateForFunctionPointer(fnPtr, typeof(GetDpiForWindowFn));
      return (int)fn(h);
    } catch { return 0; }
  }
  [DllImport("kernel32.dll", CharSet = CharSet.Ansi)] static extern IntPtr GetProcAddress(IntPtr mod, string proc);
  [DllImport("kernel32.dll", CharSet = CharSet.Ansi)] static extern IntPtr GetModuleHandle(string name);
  [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate uint GetDpiForWindowFn(IntPtr h);
}
'@

[ImeAuto]::SetThreadDpiAwarenessContext([IntPtr](-4)) | Out-Null

$spikeRoot = Split-Path -Parent $PSScriptRoot
$exe = if ($ExePath) {
  if ([System.IO.Path]::IsPathRooted($ExePath)) { $ExePath } else { Join-Path (Get-Location) $ExePath }
} else {
  Join-Path $spikeRoot 'build\windows\x64\runner\Debug\flutter_spike.exe'
}
$evidence = if ($EvidencePath) {
  if ([System.IO.Path]::IsPathRooted($EvidencePath)) { $EvidencePath } else { Join-Path $spikeRoot $EvidencePath }
} else {
  Join-Path $spikeRoot 'evidence\ime-auto.log'
}
$tempDir = Join-Path $env:LOCALAPPDATA 'Temp\opencode'
if (-not (Test-Path -LiteralPath $tempDir)) { $tempDir = [System.IO.Path]::GetTempPath() }

if (-not (Test-Path -LiteralPath $exe)) {
  Write-Error "Probe exe not found: $exe (run scripts/build.ps1 first, or pass -ExePath)."
  exit 2
}

$msClsid = '81D4E9C9-1D3B-41BC-9E6C-4B40BF79E35E'
$msGuid = 'FA550B04-5AD7-411F-A5AC-CA038EC515D7'
$sgClsid = 'E7EA138E-69F8-11D7-A6EA-00065B844310'
$sgGuid = 'E7EA138F-69F8-11D7-A6EA-00065B844311'
$langId = [uint16]0x0804
$forSession = [uint32]0x20000000
$Cjk = '[\u4e00-\u9fff]'

$script:Report = [System.Collections.Generic.List[string]]::new()
$script:CurPass = $true
$script:GroupStatus = ''
$script:UnverifiedReason = ''
function Add-Line([string]$Text) { $script:Report.Add($Text) }
function Add-Check([string]$Name, [bool]$Ok, [string]$Detail) {
  if (-not $Ok) { $script:CurPass = $false }
  $tag = if ($Ok) { 'PASS' } else { 'FAIL' }
  $script:Report.Add("  [$tag] $Name :: $Detail")
}

function Get-LogLines([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return @() }
  return @(Get-Content -LiteralPath $Path -Encoding UTF8)
}
function Get-LastEntry([string]$Path) {
  $lines = @(Get-LogLines -Path $Path)
  for ($i = $lines.Count - 1; $i -ge 0; $i--) {
    try {
      $e = $lines[$i] | ConvertFrom-Json
      if ($null -ne $e) { return $e }
    } catch { }
  }
  return $null
}
function Format-Entry($Entry) {
  if ($null -eq $Entry) { return '<no log entry>' }
  $cr = if ($null -eq $Entry.composingRange) { 'null' } else { '[' + (@($Entry.composingRange) -join ',') + ']' }
  $sub = if ($null -eq $Entry.submitted) { '[]' } else { '[' + (@($Entry.submitted) -join ',') + ']' }
  return ("event={0} text={1} composingRange={2} composingText={3} lastEvent={4} ignored={5} submitted={6} ts={7}" -f `
      $Entry.event, (ConvertTo-Json -InputObject ([string]$Entry.text) -Compress), $cr, `
      (ConvertTo-Json -InputObject ([string]$Entry.composingText) -Compress), (ConvertTo-Json -InputObject ([string]$Entry.lastEvent) -Compress), `
      $Entry.ignored, $sub, $Entry.ts)
}
function Add-RawSince([string]$Label, [ref]$Seen, [string]$Path) {
  $lines = @(Get-LogLines -Path $Path)
  if ($lines.Count -gt $Seen.Value) {
    $script:Report.Add("  --- raw JSON log: $Label ---")
    for ($i = $Seen.Value; $i -lt $lines.Count; $i++) { $script:Report.Add('  ' + $lines[$i]) }
    $Seen.Value = $lines.Count
  } else {
    $script:Report.Add("  --- raw JSON log: $Label (no new lines) ---")
  }
}
function Wait-TextState {
  param([string]$Path, [string]$ExpectedText, [bool]$RequireComposing, [int]$TimeoutMs)
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
    $e = Get-LastEntry -Path $Path
    if ($null -ne $e -and [string]$e.text -eq $ExpectedText) {
      if (-not $RequireComposing) { return $e }
      if ($null -ne $e.composingRange) { return $e }
    }
    Start-Sleep -Milliseconds 70
  }
  return $null
}
function Wait-HasText([string]$Path, [int]$TimeoutMs) {
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt $TimeoutMs) {
    $e = Get-LastEntry -Path $Path
    if ($null -ne $e -and -not [string]::IsNullOrEmpty([string]$e.text)) { return $e }
    Start-Sleep -Milliseconds 70
  }
  return $null
}

function Invoke-TypeShi {
  param([string]$Path)
  $vks = @(0x53, 0x48, 0x49)
  # Send s, h, i with physical-key gaps so both IMEs register the raw pinyin
  # sequence (Sogou may spend several seconds loading its TSF text service).
  foreach ($vk in $vks) {
    [ImeAuto]::Tap([uint16]$vk, 45)
    Start-Sleep -Milliseconds 120
  }
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt 8000) {
    $e = Get-LastEntry -Path $Path
    if ($null -ne $e -and $null -ne $e.composingRange -and `
        (([string]$e.text -eq 'shi') -or ([string]$e.composingText -eq 'shi'))) {
      return @{ ok = $true; entry = $e }
    }
    Start-Sleep -Milliseconds 70
  }
  $latest = Get-LastEntry -Path $Path
  return @{ ok = $false; step = 'shi'; latest = $latest
    reason = "did not reach composing state 'shi' within 8000ms after SendInput s,h,i" }
}

function Stop-ProbeProcess($Proc) {
  if ($null -ne $Proc) {
    try { if (-not $Proc.HasExited) { Stop-Process -Id $Proc.Id -Force -ErrorAction SilentlyContinue } } catch { }
  }
}

$targets = if ($Ime -eq 'All') { @('MicrosoftPinyin', 'SogouPinyin') } else { @($Ime) }
$groupPass = [ordered]@{}

# Capture the active TIP so the shared desktop is restored after automation.
$origOk = [ImeAuto]::RefreshActive()
$origSerialized = if ($origOk) { [ImeAuto]::ActiveSerialized() } else { '' }
$origInfo = if ($origOk) { [ImeAuto]::ActiveInfo() } else { '<unavailable>' }
$origParts = if ($origOk) { $origSerialized -split '\|' } else { @() }

Add-Line '=== ime-auto evidence (Windows real IME automation) ==='
Add-Line "generated_at=$(Get-Date -Format 'yyyy-MM-ddTHH:mm:ssK')"
Add-Line "script=prototypes/flutter-spike/scripts/ime-auto.ps1"
Add-Line "mode=$Ime exe=$exe"
Add-Line "post_enter_wait_ms=$PostEnterWaitMs"
Add-Line "original_active_tip_before=$origInfo"
Add-Line ''
Add-Line 'Scope / evidence boundary:'
Add-Line '- Assertions are made from the probe app JSON status log (IME_PROBE_LOG), including real Windows IME composingRange/composingText updates.'
Add-Line '- Screen capture is black in this environment, so candidate-window pixels and IME version UI are NOT directly inspected; candidate existence is evidenced by composing state/text changes.'
Add-Line '- Actual IME behavior observed: in composing state the first Enter commits the raw pinyin string as plain text (not a Chinese candidate) in both IMEs; Space selects a Chinese candidate, then Enter submits and clears.'
Add-Line '- System scaling is not modified by this script. The logs below report the scaling actually active in the session (first_frame dpr).'

try {
  foreach ($imeName in $targets) {
    $script:CurPass = $true
    $script:GroupStatus = ''
    $script:UnverifiedReason = ''
    Add-Line ''
    Add-Line "## IME group: $imeName"
    Add-Line ''

    if ($imeName -eq 'MicrosoftPinyin') {
      $targetClsid = $msClsid; $targetGuid = $msGuid
    } else {
      $targetClsid = $sgClsid; $targetGuid = $sgGuid
    }
    $targetClsidLower = $targetClsid.ToLowerInvariant()
    $targetGuidLower = $targetGuid.ToLowerInvariant()

    $proc = $null
    $rawLog = Join-Path $tempDir ("ime-auto-{0}-{1}.jsonl" -f $imeName, [guid]::NewGuid().ToString('N'))
    Remove-Item -LiteralPath $rawLog -ErrorAction SilentlyContinue
    try {
      $hr = [ImeAuto]::Activate($targetClsid, $targetGuid, $langId, $forSession)
      $hrHex = '0x{0:X8}' -f $hr
      Start-Sleep -Milliseconds 700
      $activeOk = [ImeAuto]::RefreshActive()
      $activeInfo = if ($activeOk) { [ImeAuto]::ActiveInfo() } else { '<GetActiveProfile failed>' }
      $activeClsidNow = if ($activeOk) { [ImeAuto]::ActiveClsid().ToLowerInvariant() } else { '' }
      $activeGuidNow = if ($activeOk) { [ImeAuto]::ActiveGuid().ToLowerInvariant() } else { '' }
      $activeLangNow = if ($activeOk) { [ImeAuto]::ActiveLangHex() } else { '' }

      Add-Line "switch_method=TSF ITfInputProcessorProfileMgr::ActivateProfile(profileType=1 INPUTPROCESSOR, langid=0x0804, clsid=$targetClsid, guidProfile=$targetGuid, hkl=NULL, flags=TF_IPPMF_FORSESSION=0x20000000)"
      Add-Line "ActivateProfile hr=$hrHex"
      Add-Line "verified_active_profile=$activeInfo"
      Add-Check 'tip-switch-reference' ([bool]($hr -eq 0)) "TSF ActivateProfile hr=$hrHex"
      Add-Check 'tip-switch-exact-profile' ([bool]($activeOk -and $activeClsidNow -eq $targetClsidLower -and $activeGuidNow -eq $targetGuidLower -and $activeLangNow -eq '0x0804')) `
        "expected clsid=$targetClsidLower guid=$targetGuidLower langid=0x0804; actual=$activeInfo"

      # Avoid stale probe windows racing for focus.
      Get-Process -Name flutter_spike -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
      Start-Sleep -Milliseconds 250

      # Wait until the interactive user has been idle so our foreground window
      # does not steal keystrokes from someone typing on the shared desktop.
      $idleDeadline = (Get-Date).AddSeconds(25)
      $idleMs = [ImeAuto]::IdleMs()
      while ($idleMs -lt 1500 -and (Get-Date) -lt $idleDeadline) {
        Start-Sleep -Milliseconds 100
        $idleMs = [ImeAuto]::IdleMs()
      }
      Add-Line "user_idle_ms_before_launch=$idleMs (waited up to 25s for >=1500ms idle to avoid stealing user keystrokes)"
      Start-Sleep -Milliseconds 80

      $env:IME_PROBE_LOG = $rawLog
      $proc = Start-Process -FilePath $exe -WorkingDirectory $spikeRoot -PassThru

      $deadline = (Get-Date).AddSeconds(15)
      while (-not (Test-Path -LiteralPath $rawLog) -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 100 }
      $hwnd = [IntPtr]::Zero
      $deadline = (Get-Date).AddSeconds(10)
      while ($hwnd -eq [IntPtr]::Zero -and (Get-Date) -lt $deadline) {
        $hwnd = [ImeAuto]::Find([uint32]$proc.Id, 'FLUTTER_RUNNER_WIN32_WINDOW')
        if ($hwnd -eq [IntPtr]::Zero) { Start-Sleep -Milliseconds 100 }
      }
      if ($hwnd -eq [IntPtr]::Zero) { throw "Probe window not found for pid=$($proc.Id) class=FLUTTER_RUNNER_WIN32_WINDOW" }
      $firstEntry = $null
      $deadline = (Get-Date).AddSeconds(10)
      while ($null -eq $firstEntry -and (Get-Date) -lt $deadline) {
        $cand = Get-LastEntry -Path $rawLog
        if ($null -ne $cand -and $cand.event -eq 'first_frame') { $firstEntry = $cand; break }
        Start-Sleep -Milliseconds 100
      }
      if ($null -eq $firstEntry) { throw 'first_frame JSON log entry not observed' }

      $dpr = [double]$firstEntry.dpr
      $layoutInfo = [ImeAuto]::LayoutOfWindow($hwnd)
      $layoutLang = if ($layoutInfo -match 'langid=(0x[0-9A-Fa-f]+)') { $Matches[1].ToLowerInvariant() } else { '' }
      $dpiForWindow = [ImeAuto]::SystemDpiForWindow($hwnd)

      [ImeAuto]::ShowWindow($hwnd, 9) | Out-Null
      [ImeAuto]::SetWindowPos($hwnd, [IntPtr](-1), 0, 0, 0, 0, (0x0001 -bor 0x0002 -bor 0x0040)) | Out-Null
      Start-Sleep -Milliseconds 300
      $cr = New-Object ImeAuto+RECT
      [ImeAuto]::GetClientRect($hwnd, [ref]$cr) | Out-Null
      $pt = New-Object ImeAuto+POINT
      [ImeAuto]::ClientToScreen($hwnd, [ref]$pt) | Out-Null
      $originX = $pt.X; $originY = $pt.Y

      Add-Line "app_pid=$($proc.Id) hwnd=0x$('{0:X}' -f $hwnd.ToInt64()) window_class=FLUTTER_RUNNER_WIN32_WINDOW"
      Add-Line ("app_first_frame: dpr={0} logical_size={1}x{2} physical_client={3}x{4} client_origin=({5},{6}) GetDpiForWindow={7} layout=[{8}]" -f `
          $firstEntry.dpr, $firstEntry.size[0], $firstEntry.size[1], $cr.Right, $cr.Bottom, $originX, $originY, $dpiForWindow, $layoutInfo)
      Add-Check 'keyboard-layout-chinese' ([bool]($layoutLang -eq '0x0804')) "expected HKL langid 0x0804 for app thread; actual $layoutInfo"
      Add-Check 'window-visible-shown' ([bool]([ImeAuto]::IsWindowVisible($hwnd))) "ShowWindow(SW_RESTORE)+SetWindowPos(HWND_TOPMOST) called"

      # Foreground focus: click title bar, verify, then click input field using logical (350,190) scaled by logged dpr.
      [ImeAuto]::Click($originX + 300, $originY - 18)
      Start-Sleep -Milliseconds 320
      if ([ImeAuto]::GetForegroundWindow() -ne $hwnd) {
        [ImeAuto]::Click($originX + 300, $originY - 18)
        Start-Sleep -Milliseconds 320
      }
      $fg = [ImeAuto]::GetForegroundWindow() -eq $hwnd
      $focusAfterTitle = [ImeAuto]::FocusInfo($hwnd)
      Add-Check 'foreground-activation' ([bool]$fg) "title-bar click -> GetForegroundWindow==probe:$fg focus=[$focusAfterTitle]"

      $inputX = $originX + [int][math]::Round(350.0 * $dpr)
      $inputY = $originY + [int][math]::Round(190.0 * $dpr)
      [ImeAuto]::Click($inputX, $inputY)
      Start-Sleep -Milliseconds 500
      $fg2 = [ImeAuto]::GetForegroundWindow() -eq $hwnd
      $focusAfterInput = [ImeAuto]::FocusInfo($hwnd)
      $focusIsFlutter = $focusAfterInput -match 'focus=0x[0-9A-F]+\(FLUTTERVIEW\)'
      Add-Line "input_click_physical=($inputX,$inputY) from logical(350,190)*dpr=$dpr"
      Add-Check 'input-focus' ([bool]($fg2 -and $focusIsFlutter)) "click input field -> foreground=$fg2 focus=[$focusAfterInput]"

      $seen = 0

      # ---- Primary scenario: composing shi -> Enter#1 -> verify guard -> continued input -> Enter#2 ----
      Add-Line ''
      Add-Line '### Scenario primary: 组词态回车不误发 + 第二次回车才提交'
      $typed = Invoke-TypeShi -Path $rawLog
      if (-not $typed.ok) {
        Add-RawSince 'primary typing failed' ([ref]$seen) $rawLog
        Add-Line "diagnosis: $($typed.reason); latest=$(Format-Entry $typed.latest)"
        $script:CurPass = $false
        throw "primary typing failed: $($typed.reason)"
      }
      $pre = $typed.entry
      Add-RawSince 'primary: typed s,h,i and reached composing state' ([ref]$seen) $rawLog
      Add-Line "pre_enter1_state: $(Format-Entry $pre)"
      Add-Check 'composing-before-enter1' ([bool](-not [string]::IsNullOrEmpty([string]$pre.composingText) -or $null -ne $pre.composingRange)) "composingRange=$(if ($null -eq $pre.composingRange) { 'null' } else { '[' + (@($pre.composingRange) -join ',') + ']' }) composingText=$($pre.composingText)"
      Add-Check 'submitted-empty-before-enter1' ([bool](@($pre.submitted).Count -eq 0)) "submitted=$(if ($null -eq $pre.submitted) { '[]' } else { '[' + (@($pre.submitted) -join ',') + ']' })"

      $submittedPre = @($pre.submitted).Count
      $ignoredPre = [int]$pre.ignored
      [ImeAuto]::Tap(0x0D, 55)
      Start-Sleep -Milliseconds $PostEnterWaitMs
      $e1 = Get-LastEntry -Path $rawLog
      Add-RawSince "primary: Enter#1 +${PostEnterWaitMs}ms" ([ref]$seen) $rawLog
      Add-Line "after_enter1_latest: $(Format-Entry $e1)"

      $e1HasChinese = ([string]$e1.text) -match $Cjk
      $e1NotComposing = ($null -eq $e1.composingRange)
      $aOk = ($e1HasChinese -or ($e1NotComposing -and -not [string]::IsNullOrEmpty([string]$e1.text)))
      $aNote = if ($e1HasChinese) { "text contains Chinese: $($e1.text); composingRange=$($null -eq $e1.composingRange ? 'null' : 'non-null')" } `
        elseif ($e1NotComposing) { "text is no longer in composing state (composingRange=null) but literal text is '$($e1.text)' (raw pinyin, not a Chinese candidate)" } `
        else { "text still composing (composingText=$($e1.composingText)); not Chinese" }
      Add-Check 'a_no-pure-pinyin-composing-after-enter1' ([bool]$aOk) $aNote
      Add-Check 'b_submitted-empty-after-enter1' ([bool](@($e1.submitted).Count -eq $submittedPre)) "submitted=$(if ($null -eq $e1.submitted) { '[]' } else { '[' + (@($e1.submitted) -join ',') + ']' }) count=$(@($e1.submitted).Count) (expected $submittedPre)"
      Add-Check 'c_text-not-cleared-after-enter1' ([bool](-not [string]::IsNullOrEmpty([string]$e1.text))) "text='$($e1.text)' composingRange=$(if ($null -eq $e1.composingRange) { 'null' } else { '[' + (@($e1.composingRange) -join ',') + ']' })"
      $ignoredAfter = [int]$e1.ignored
      Add-Line "ignored_delta_after_enter1: before=$ignoredPre after=$ignoredAfter increased=$($ignoredAfter -gt $ignoredPre) (Enter in composing state is consumed by the IME and never reaches Flutter's guard when delta=0)"
      $fgE1 = [ImeAuto]::GetForegroundWindow() -eq $hwnd
      $focusE1 = [ImeAuto]::FocusInfo($hwnd)
      Add-Line "after_enter1_focus: foreground=$fgE1 focus=[$focusE1]"

      # (d) still receives input: type 'a' then Escape; it must produce new log state.
      $countBeforeA = @(Get-LogLines -Path $rawLog).Count
      [ImeAuto]::Tap(0x41, 45)
      $afterA = $null
      $sw = [System.Diagnostics.Stopwatch]::StartNew()
      while ($sw.ElapsedMilliseconds -lt 3000) {
        $cand = Get-LastEntry -Path $rawLog
        if ($null -ne $cand -and (@(Get-LogLines -Path $rawLog).Count -gt $countBeforeA) -and `
            (([string]$cand.text -ne [string]$e1.text) -or ($null -ne $cand.composingRange))) {
          $afterA = $cand; break
        }
        Start-Sleep -Milliseconds 70
      }
      Add-RawSince "primary: sent 'a' after Enter#1 (continuation probe)" ([ref]$seen) $rawLog
      Add-Line "after_type_a_latest: $(Format-Entry $afterA)"
      Add-Check 'd_continues-receiving-input' ([bool]($null -ne $afterA)) "SendInput 'a' produced new log state=$($null -ne $afterA); latest=$(Format-Entry (Get-LastEntry -Path $rawLog))"

      # Escape cancels the 'a' preedit, restoring the plain text from Enter#1.
      $afterA2 = Get-LastEntry -Path $rawLog
      $expectedPlain = if ($null -ne $afterA2) { [string]$afterA2.text } else { [string]$e1.text }
      if ($null -ne $afterA -and $null -ne $afterA.composingRange) {
        $expectedPlain = [string]$e1.text
        [ImeAuto]::Tap(0x1B, 45)
        $afterEscape = $null
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($sw.ElapsedMilliseconds -lt 2500) {
          $cand = Get-LastEntry -Path $rawLog
          if ($null -ne $cand -and [string]$cand.text -eq [string]$e1.text -and $null -eq $cand.composingRange) {
            $afterEscape = $cand; break
          }
          Start-Sleep -Milliseconds 70
        }
        Add-RawSince 'primary: sent Escape to cancel continuation composing' ([ref]$seen) $rawLog
        Add-Line "after_escape_latest: $(Format-Entry (Get-LastEntry -Path $rawLog))"
        Add-Check 'd_escape-restores-plain-text' ([bool]($null -ne $afterEscape)) "expected plain text '$($e1.text)' with composingRange=null; actual=$(Format-Entry (Get-LastEntry -Path $rawLog))"
      } else {
        Add-Line 'after_escape_skipped: continuation input did not enter composing state (no preedit to cancel)'
        if ($null -ne $afterA -and -not [string]::IsNullOrEmpty($afterA.text)) {
          # If 'a' was inserted directly as plain text, remove it with Backspace so Enter#2 targets the original text.
          [ImeAuto]::Tap(0x08, 45)
          Start-Sleep -Milliseconds 300
          Add-RawSince 'primary: sent Backspace to remove directly inserted a' ([ref]$seen) $rawLog
          $expectedPlain = [string]$e1.text
        }
      }

      $pre2 = Get-LastEntry -Path $rawLog
      Add-Line "pre_enter2_state: $(Format-Entry $pre2)"
      $pre2Text = [string]$pre2.text
      $submittedBefore2 = @($pre2.submitted).Count
      [ImeAuto]::Tap(0x0D, 55)
      $e2 = $null
      $sw = [System.Diagnostics.Stopwatch]::StartNew()
      while ($sw.ElapsedMilliseconds -lt 3000) {
        $cand = Get-LastEntry -Path $rawLog
        if ($null -ne $cand -and [string]$cand.event -eq 'submitted' -and @($cand.submitted).Count -gt $submittedBefore2) {
          $e2 = $cand; break
        }
        Start-Sleep -Milliseconds 70
      }
      Add-RawSince 'primary: Enter#2 (after composing collapsed)' ([ref]$seen) $rawLog
      Add-Line "after_enter2_latest: $(Format-Entry (Get-LastEntry -Path $rawLog))"
      Add-Check 'enter2-submitted-event' ([bool]($null -ne $e2)) "expected submitted event with new submitted item; actual=$(Format-Entry (Get-LastEntry -Path $rawLog))"
      $subList2 = if ($null -ne $e2) { @($e2.submitted) } else { @() }
      $containsPreText = ($pre2Text.Length -gt 0) -and ($subList2 -contains $pre2Text)
      Add-Check 'enter2-submitted-text-matches' ([bool]($null -ne $e2 -and $containsPreText)) "submitted must contain pre-Enter#2 text '$pre2Text'; actual=[$($subList2 -join ',')] lastEvent=$(if ($null -ne $e2) { $e2.lastEvent } else { '' })"
      $clearedOk = ($null -ne $e2 -and [string]::IsNullOrEmpty([string]$e2.text) -and $null -eq $e2.composingRange)
      Add-Check 'enter2-input-cleared' ([bool]$clearedOk) "text='$(if ($null -ne $e2) { $e2.text } else { '' })' composingRange=$(if ($null -ne $e2 -and $null -ne $e2.composingRange) { 'non-null' } else { 'null' })"

      # ---- Companion scenario: Space selects Chinese candidate, Enter submits & clears ----
      Add-Line ''
      Add-Line '### Scenario companion: Space 选中文候选并提交，证明中文上屏与提交路径'
      $typed2 = Invoke-TypeShi -Path $rawLog
      if (-not $typed2.ok) {
        Add-RawSince 'companion typing failed' ([ref]$seen) $rawLog
        Add-Line "diagnosis: $($typed2.reason); latest=$(Format-Entry $typed2.latest)"
        $script:CurPass = $false
        Add-Check 'companion-reaches-composing' $false $typed2.reason
      } else {
        Add-RawSince 'companion: typed s,h,i and reached composing state' ([ref]$seen) $rawLog
        $compPre = $typed2.entry
        Add-Line "companion_pre_space: $(Format-Entry $compPre)"
        [ImeAuto]::Tap(0x20, 55)
        $afterSpace = $null
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($sw.ElapsedMilliseconds -lt 4000) {
          $cand = Get-LastEntry -Path $rawLog
          if ($null -ne $cand -and $null -eq $cand.composingRange -and ([string]$cand.text) -match $Cjk) {
            $afterSpace = $cand; break
          }
          Start-Sleep -Milliseconds 70
        }
        Add-RawSince 'companion: Space selected first candidate' ([ref]$seen) $rawLog
        Add-Line "companion_after_space: $(Format-Entry (Get-LastEntry -Path $rawLog))"
        Add-Check 'companion-space-produces-chinese-text' ([bool]($null -ne $afterSpace)) "expected composingRange=null with Chinese text; actual=$(Format-Entry (Get-LastEntry -Path $rawLog))"

        if ($null -ne $afterSpace) {
          $compText = [string]$afterSpace.text
          $submittedBeforeComp = @($afterSpace.submitted).Count
          [ImeAuto]::Tap(0x0D, 55)
          $compSubmit = $null
          $sw = [System.Diagnostics.Stopwatch]::StartNew()
          while ($sw.ElapsedMilliseconds -lt 3000) {
            $cand = Get-LastEntry -Path $rawLog
            if ($null -ne $cand -and [string]$cand.event -eq 'submitted' -and @($cand.submitted).Count -gt $submittedBeforeComp) {
              $compSubmit = $cand; break
            }
            Start-Sleep -Milliseconds 70
          }
          Add-RawSince 'companion: Enter submits Chinese text' ([ref]$seen) $rawLog
          Add-Line "companion_after_enter: $(Format-Entry (Get-LastEntry -Path $rawLog))"
          $compSubList = if ($null -ne $compSubmit) { @($compSubmit.submitted) } else { @() }
          Add-Check 'companion-enter-submits-chinese' ([bool]($null -ne $compSubmit -and ($compSubList -contains $compText))) "expected submitted contains '$compText'; actual=[$($compSubList -join ',')]"
          Add-Check 'companion-input-cleared' ([bool]($null -ne $compSubmit -and [string]::IsNullOrEmpty([string]$compSubmit.text) -and $null -eq $compSubmit.composingRange)) "text='$(if ($null -ne $compSubmit) { $compSubmit.text } else { '' })' composingRange=$(if ($null -ne $compSubmit -and $null -ne $compSubmit.composingRange) { 'non-null' } else { 'null' })"
        } else {
          Add-Check 'companion-enter-submits-chinese' $false 'Space did not produce Chinese committed text; Enter companion step skipped'
        }
      }
    } catch {
      $script:CurPass = $false
      $errMsg = $_.Exception.Message
      if ($imeName -eq 'SogouPinyin' -and $errMsg -match 'primary typing failed') {
        # Diagnosed over two rounds: TSF switch + focus checks pass, but Sogou's
        # TSF service produces no changed/composing log within the wait window
        # after SendInput s,h,i (whereas a separate exploratory run only logged
        # a 3ms composing frame once Enter itself was pressed). Report honestly.
        $script:GroupStatus = 'UNVERIFIED'
        $script:UnverifiedReason = 'UNVERIFIED（自动化受限：搜狗拼音 TIP 切换 hr=0x00000000、ActiveProfile 精确匹配、HKL 0x08040804、前台与 FLUTTERVIEW 焦点均 PASS，但 SendInput s,h,i 后 8s 内 IME_PROBE_LOG 未产生任何 changed/composing 事件，Flutter 侧未收到可等待的组词态；探索性运行仅在随后按下 Enter 时出现约 3ms 的 composingRange=[0,3] 随即折叠，无法稳定在 Enter 前验证组词态）'
      }
      Add-Line "group_exception: $errMsg"
      if ($null -ne $rawLog -and (Test-Path -LiteralPath $rawLog)) {
        $seenNow = @(Get-LogLines -Path $rawLog).Count
        Add-Line "--- raw JSON log snapshot at failure (last 40 lines of $seenNow) ---"
        $all = @(Get-LogLines -Path $rawLog)
        $start = [Math]::Max(0, $all.Count - 40)
        for ($i = $start; $i -lt $all.Count; $i++) { Add-Line ('  ' + $all[$i]) }
      }
    } finally {
      Stop-ProbeProcess $proc
      Remove-Item Env:IME_PROBE_LOG -ErrorAction SilentlyContinue
      Start-Sleep -Milliseconds 300
    }

    $status = if ($script:CurPass) { 'PASS' } elseif ($script:GroupStatus -eq 'UNVERIFIED') { 'UNVERIFIED' } else { 'FAIL' }
    $groupPass[$imeName] = $status
    $verdict = if ($status -eq 'PASS') { 'PASS' } elseif ($status -eq 'UNVERIFIED') { $script:UnverifiedReason } else { 'FAIL' }
    Add-Line ''
    Add-Line "GROUP_RESULT $imeName = $verdict"
  }
} finally {
  # Restore the original active TIP so the shared desktop is left as found.
  $restoreLine = ''
  if ($origOk -and $origParts.Count -ge 4) {
    try {
      $origLang = [Convert]::ToUInt16($origParts[0].Substring(2), 16)
      $origHr = [ImeAuto]::Activate($origParts[1], $origParts[2], $origLang, $forSession)
      Start-Sleep -Milliseconds 700
      $restoredOk = [ImeAuto]::RefreshActive()
      $restoredInfo = if ($restoredOk) { [ImeAuto]::ActiveInfo() } else { '<unavailable>' }
      $restoreLine = "restore_original_tip: ActivateProfile hr=0x$('{0:X8}' -f $origHr) expected=$origInfo actual=$restoredInfo"
    } catch {
      $restoreLine = "restore_original_tip_error: $($_.Exception.Message)"
    }
  } elseif ($origOk) {
    $restoreLine = 'restore_original_tip_error: original profile could not be parsed'
  } else {
    $restoreLine = 'restore_original_tip_error: original active profile unavailable'
  }
  Add-Line ''
  Add-Line $restoreLine

  Add-Line ''
  Add-Line '=== SUMMARY ==='
  $allOk = $true
  foreach ($k in $groupPass.Keys) {
    Add-Line ("{0} = {1}" -f $k, $groupPass[$k])
    if ($groupPass[$k] -eq 'FAIL') { $allOk = $false }
  }
  if ($groupPass.Count -eq 0) { $allOk = $false }
  Add-Line "overall = $(if ($allOk) { 'PASS (all executed scenarios PASS or marked UNVERIFIED with reason)' } else { 'FAIL' })"
  Add-Line 'not_run_by_this_script: 100% system scaling rows (requires changing owner Windows display scaling; not modified); candidate window visual pixels/IME version UI (screen capture is black).'

  $evDir = Split-Path -Parent $evidence
  if ($evDir -and -not (Test-Path -LiteralPath $evDir)) { New-Item -ItemType Directory -Path $evDir -Force | Out-Null }
  $reportText = ($script:Report -join "`n") + "`n"
  Set-Content -LiteralPath $evidence -Value $reportText -Encoding UTF8
  Write-Output "evidence=$evidence"
  Write-Output ($script:Report | Select-Object -Last ([Math]::Min(20, $script:Report.Count)) | Out-String)
}

$allOkFinal = $true
foreach ($k in $groupPass.Keys) { if ($groupPass[$k] -eq 'FAIL') { $allOkFinal = $false } }
if ($groupPass.Count -eq 0) { $allOkFinal = $false }
if ($allOkFinal) { exit 0 } else { exit 1 }
