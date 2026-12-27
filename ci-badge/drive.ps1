. ./ci-badge/lib.ps1
$env:BRIDGE_PORT = '9223'
(New-Object -ComObject Shell.Application).MinimizeAll(); Start-Sleep 1
SetResolution 1920 1080
Glom 2; RestartExplorer
$work = 'C:\badge'; New-Item -ItemType Directory -Force $work | Out-Null
foreach ($p in 'go-app', 'ts-app', 'node-test-app') { Copy-Item -Recurse "fixtures\$p" $work }
$env:RUST_LOG = 'info,openidea_lib::app_badge=debug'
$app = Start-Process (Resolve-Path 'app\openidea.exe') -PassThru -NoNewWindow -RedirectStandardError app.err.log -RedirectStandardOutput app.out.log
Until 420 { (Bridge js main 'const { useProject } = await import("/src/platform/project.ts"); return useProject.getState().settings ? "ready" : "wait"') -match 'ready' }
Shot 00-welcome
function Trust($w) { Until 180 { (Bridge press $w 'Trust Project') -match 'pressed' } }
Bridge here main "$work\go-app"; Trust main
Bridge open main "$work\ts-app"; Trust main; Start-Sleep 20
Start-Sleep 10; Bridge windows


$ask = 'const { flashTaskbarForRequest } = await import("/src/features/agents/taskbarFlash.ts"); flashTaskbarForRequest(); return document.hasFocus()'
$n = Start-Process notepad -PassThru; Start-Sleep 4
function Flash($name, $other) {
  Step "$name, the other window has $other"
  [void][Win]::SetForegroundWindow($n.MainWindowHandle); Start-Sleep 1
  Bridge fake project-1 0 0 $other; Bridge fake main 2 0 0; Bridge js main $ask
  Start-Sleep 3; Shot "$name-$other-asked"; Taskbar | Select-String app
  Bridge fake main 0 0 0; Start-Sleep 4; Shot "$name-$other-answered"; Taskbar | Select-String app
  Bridge js main 'await window.__TAURI__.window.getCurrentWindow().setFocus(); return 1'; Start-Sleep 2; Shot "$name-$other-focused"; Taskbar | Select-String app
}
$set = 'const { commands } = await import("/src/platform/ipc.ts"); return (await commands.settingsSet("global", "notifications.showAgentTasksOnAppIcon", "VALUE")).status'
Bridge js main $set.Replace('VALUE', 'false'); Start-Sleep 2
Flash off 0; Flash off 2; Flash off 2
Bridge js main $set.Replace('VALUE', 'true'); Start-Sleep 2
Flash on 0; Flash on 2; Flash on 2; Flash on 0
Step 'scale'; Bridge fake main 2 0 3; Bridge fake project-1 0 0 0
foreach ($s in 2, 0, 1, 0, 2, 4, 0) { "steps $s $([Win]::SystemParametersInfo(0x9F, $s, [IntPtr]::Zero, 1))"; $i++; Start-Sleep 8; Shot "scale-$i-$s"; Taskbar | Select-String app }
Step 'end'; Bridge windows; "app still runs: $(-not $app.HasExited)"
Stop-Process -Id $app.Id -Force -ErrorAction SilentlyContinue
Get-Content app.err.log, app.out.log | Select-String -Pattern 'badge|taskbar|panic|ERROR' | Select-Object -First 40
