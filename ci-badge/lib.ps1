# Helpers for the temporary Windows taskbar test.
$ErrorActionPreference = "Continue"
Add-Type -AssemblyName System.Drawing, System.Windows.Forms, UIAutomationClient, UIAutomationTypes
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Dpi { [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c); }
public static class Win {
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, string l, uint f, uint t, out IntPtr r);
  [DllImport("user32.dll")] public static extern bool SystemParametersInfo(uint a, uint p, IntPtr v, uint f);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern int GetSystemMetrics(int i);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  public static void Broadcast(string s) { IntPtr r; SendMessageTimeout((IntPtr)0xffff, 0x1A, IntPtr.Zero, s, 2, 3000, out r); }
  public static void Chord(params byte[] keys) { foreach (var k in keys) keybd_event(k, 0, 0, UIntPtr.Zero); Array.Reverse(keys); foreach (var k in keys) keybd_event(k, 0, 2, UIntPtr.Zero); }
}
[StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
public struct DEVMODE {
  [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
  public ushort dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra; public uint dmFields;
  public int x, y; public uint dmDisplayOrientation, dmDisplayFixedOutput;
  public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
  [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
  public ushort dmLogPixels; public uint dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
  public uint a, b, c, d, e, f, g, h;
}
public static class Display {
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE m);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettings(ref DEVMODE m, uint flags);
  public static string Modes() { var m = new DEVMODE(); m.dmSize = (ushort)Marshal.SizeOf(m); var s = new System.Collections.Generic.SortedSet<string>();
    for (int i = 0; EnumDisplaySettings(null, i, ref m); i++) s.Add(m.dmPelsWidth + "x" + m.dmPelsHeight); return string.Join(" ", s); }
  public static int Set(uint w, uint h) { var m = new DEVMODE(); m.dmSize = (ushort)Marshal.SizeOf(m); EnumDisplaySettings(null, -1, ref m);
    m.dmPelsWidth = w; m.dmPelsHeight = h; m.dmFields = 0x180000; return ChangeDisplaySettings(ref m, 0); }
}
'@
[void][Dpi]::SetProcessDPIAware()
$shots = "$PWD\shots"; New-Item -ItemType Directory -Force $shots | Out-Null
function Shot($name) {
  [void][Dpi]::SetThreadDpiAwarenessContext([IntPtr]-4)
  $b = New-Object System.Drawing.Rectangle 0, 0, ([Win]::GetSystemMetrics(0)), ([Win]::GetSystemMetrics(1))
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  try { $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size); $bmp.Save("$shots\$name.png"); "shot $name $($b.Width)x$($b.Height)" }
  catch { "shot $name failed: $_" } finally { $g.Dispose(); $bmp.Dispose() }
}
function SetResolution($w, $h) { "modes: $([Display]::Modes())"; "set ${w}x${h}: $([Display]::Set($w, $h))"; Start-Sleep 3 }

# What the taskbar tells a screen reader.
function Taskbar {
  $auto = [System.Windows.Automation.AutomationElement]
  $cond = New-Object System.Windows.Automation.PropertyCondition $auto::ClassNameProperty, 'Shell_TrayWnd'
  $bar = $auto::RootElement.FindFirst('Children', $cond)
  if (-not $bar) { return '  no taskbar' }
  foreach ($e in $bar.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition)) {
    $c = $e.Current
    if ($c.ClassName -like '*TaskListButton*' -or $c.ClassName -like 'MSTaskListWClass*') {
      "  button '$($c.Name)' status='$($c.ItemStatus)' help='$($c.HelpText)' rect=$($c.BoundingRectangle)"
    }
  }
}
function Bridge { $o = & node ci-badge/bridge.mjs @args 2>&1 | Out-String; $o.Trim() }
function Step($name) { "`n=== $name" }
function Look($name) { Start-Sleep 2; Shot $name; Taskbar }
function Until($seconds, [scriptblock]$test) {
  $end = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $end) { if (& $test) { return $true }; Start-Sleep 3 }
  "TIMEOUT: $test"; return $false
}
function RestartExplorer {
  Stop-Process -Name explorer -Force; Start-Sleep 8
  if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { 'explorer did not come back, starting it'; Start-Process explorer }
  Start-Sleep 10
}
function Glom($level) { Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' TaskbarGlomLevel $level -Type DWord }
function Theme($light) {
  foreach ($k in 'SystemUsesLightTheme', 'AppsUseLightTheme') { Set-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' $k $light -Type DWord }
  [Win]::Broadcast('ImmersiveColorSet'); Start-Sleep 4
}
