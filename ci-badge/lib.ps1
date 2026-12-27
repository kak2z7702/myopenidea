# Helpers for the temporary Windows taskbar test.
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class Dpi { [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }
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
