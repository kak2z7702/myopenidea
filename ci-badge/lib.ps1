# Helpers for the temporary Windows taskbar test.
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Dpi { [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }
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
  $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  try { $g.CopyFromScreen($b.X, $b.Y, 0, 0, $bmp.Size); $bmp.Save("$shots\$name.png"); "shot $name $($b.Width)x$($b.Height)" }
  catch { "shot $name failed: $_" } finally { $g.Dispose(); $bmp.Dispose() }
}
function SetResolution($w, $h) { "modes: $([Display]::Modes())"; "set ${w}x${h}: $([Display]::Set($w, $h))"; Start-Sleep 3 }
