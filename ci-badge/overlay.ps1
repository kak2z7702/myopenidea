# How to take a taskbar picture's description away.
. ./ci-badge/lib.ps1
Add-Type -ReferencedAssemblies System.Drawing, System.Drawing.Common, System.Drawing.Primitives, System.Private.Windows.GdiPlus @'
using System; using System.Runtime.InteropServices;
[ComImport, Guid("ea1afb91-9e28-4b86-90e9-9e9f8a5eefaf"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ITaskbarList3 {
  void HrInit(); void AddTab(IntPtr h); void DeleteTab(IntPtr h); void ActivateTab(IntPtr h); void SetActiveAlt(IntPtr h);
  void MarkFullscreenWindow(IntPtr h, bool f); void SetProgressValue(IntPtr h, ulong a, ulong b); void SetProgressState(IntPtr h, int s);
  void RegisterTab(IntPtr a, IntPtr b); void UnregisterTab(IntPtr a); void SetTabOrder(IntPtr a, IntPtr b); void SetTabActive(IntPtr a, IntPtr b, uint c);
  void ThumbBarAddButtons(IntPtr h, uint c, IntPtr b); void ThumbBarUpdateButtons(IntPtr h, uint c, IntPtr b); void ThumbBarSetImageList(IntPtr h, IntPtr l);
  [PreserveSig] int SetOverlayIcon(IntPtr h, IntPtr icon, [MarshalAs(UnmanagedType.LPWStr)] string text);
}
[ComImport, Guid("56fdf344-fd6d-11d0-958a-006097c9a090")] class TaskbarListClass { }
public static class Overlay {
  static ITaskbarList3 list;
  public static int Set(IntPtr h, IntPtr icon, string text) { if (list == null) { list = (ITaskbarList3)new TaskbarListClass(); list.HrInit(); } return list.SetOverlayIcon(h, icon, text); }
  [DllImport("user32.dll")] public static extern IntPtr LoadIcon(IntPtr i, IntPtr n);
}
'@
$n = Start-Process charmap -PassThru; Start-Sleep 5; $h = $n.MainWindowHandle
$icon = [Overlay]::LoadIcon([IntPtr]::Zero, [IntPtr]32516)
function Attempt($what, $i, $text) { "`n--- $what"; "hr $([Overlay]::Set($h, $i, $text))"; Start-Sleep 2; Taskbar | Select-String Character }
Attempt 'icon' $icon 'five tasks'
Attempt 'null text' ([IntPtr]::Zero) ([NullString]::Value)
Attempt 'icon' $icon 'five tasks'
Attempt 'empty text' ([IntPtr]::Zero) ''
Attempt 'icon' $icon 'five tasks'
Attempt 'icon with empty text' $icon ''
Attempt 'then null' ([IntPtr]::Zero) ([NullString]::Value)
Attempt 'icon' $icon 'five tasks'
Attempt 'space' ([IntPtr]::Zero) ' '
