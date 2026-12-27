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

Step '1 no tasks'; Look 01-none
Step '2 separate buttons, 2 + 3'; Bridge fake main 2 0 0; Bridge fake project-1 0 0 3; Look 02-five
Step '4 numbers'
Bridge fake project-1 0 0 0
foreach ($n in 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 120) { Bridge fake main 0 0 $n; Look "04-$n" }
Step '12 what a screen reader gets at 5'; Bridge fake main 2 0 3; Look 12-five

Step '10 minimize, restore, another desktop'
Bridge js project-1 'await window.__TAURI__.window.getCurrentWindow().minimize(); return 1'; Look 10-minimized
Bridge js project-1 'await window.__TAURI__.window.getCurrentWindow().unminimize(); return 1'; Look 10-restored
[Win]::Chord(0x11, 0x5B, 0x44); Look 10-desktop-2
[Win]::Chord(0x11, 0x5B, 0x25); Look 10-desktop-1

Step '7 new window and Settings while tasks wait'
Bridge open main "$work\node-test-app"; Trust main; Start-Sleep 20
Bridge action main file.settings '"notifications"'; Start-Sleep 12; Bridge windows; Look 07-new-windows

Step '9 the setting'
$toggle = 'const l = [...document.querySelectorAll("label")].find((l) => l.textContent.includes("Show the number of agent tasks")); l?.click(); return l ? "clicked" : "no option"'
Bridge shot settings-main shots/09-settings-page.png
Bridge js settings-main $toggle; Start-Sleep 1; Bridge press settings-main Apply; Look 09-off
Bridge js settings-main $toggle; Start-Sleep 1; Bridge press settings-main Apply; Look 09-on
Bridge js settings-main 'setTimeout(() => window.__TAURI__.window.getCurrentWindow().close(), 100); return 1'

Step '6 Explorer restarts while tasks wait'; RestartExplorer; Look 06-explorer

Step '11 themes, own icon, scale'
Theme 0; Look 11-dark; Theme 1; Look 11-light
Bridge js main 'const { commands } = await import("/src/platform/ipc.ts"); const png = (s) => { const c = document.createElement("canvas"); c.width = c.height = s; const g = c.getContext("2d"); g.fillStyle = "#d33"; g.fillRect(0, 0, s, s); g.fillStyle = "#fd0"; g.fillRect(s / 4, s / 4, s / 2, s / 2); return c.toDataURL("image/png").split(",")[1]; }; return await commands.appIconSet([16, 20, 24, 32, 40, 48, 64, 128, 256, 512, 1024].map(png))'
Look 11-own-icon
Bridge js main 'const { commands } = await import("/src/platform/ipc.ts"); return await commands.appIconSet(null)'
foreach ($s in @(1, 125), @(2, 150), @(4, 200)) {
  "scale $($s[1]): $([Win]::SystemParametersInfo(0x9F, $s[0], [IntPtr]::Zero, 1))"; Start-Sleep 6
  Look "11-scale-$($s[1])-as-is"
  Bridge fake main 0 0 7; Look "11-scale-$($s[1])-new-number"; Bridge fake main 2 0 3
}
"scale 100: $([Win]::SystemParametersInfo(0x9F, 0, [IntPtr]::Zero, 1))"; Start-Sleep 6; Look 11-scale-100-again

Step '3 combined buttons'; Glom 0; RestartExplorer; Look 03-combined
Bridge fake main 1 0 0; Look 03-main-changed-1
Bridge fake project-1 0 0 6; Look 03-project-changed-7
Bridge fake project-2 0 0 1; Look 03-third-changed-8
Glom 2; RestartExplorer

Step '8 close a window, close a project, reload'
Bridge close project-2; Start-Sleep 5; Look 08-window-closed-7
Bridge js main 'setTimeout(() => location.reload(), 100); return 1'; Start-Sleep 40; Bridge count main; Look 08-reloaded-6
Bridge action project-1 file.closeProject; Start-Sleep 8; Bridge windows; Look 08-project-closed-0

Step '5 tabs of one window'
Bridge windows
Bridge open main "$work\ts-app"; Start-Sleep 20; $w = Bridge windows; $w
$other = ([regex]::Matches($w, '"(project-\d+)"') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Last 1); "other window: $other"
Bridge fake main 1 0 0; Bridge fake $other 0 0 2; Look 05-separate-3
Bridge js main "const { commands } = await import('/src/platform/ipc.ts'); return await commands.windowGroupJoin('$other')"; Look 05-joined-3
Bridge js $other "const { commands } = await import('/src/platform/ipc.ts'); return await commands.windowGroupSelect('main')"; Look 05-first-tab-3
Bridge js main "const { commands } = await import('/src/platform/ipc.ts'); return await commands.windowGroupSelect('$other')"; Look 05-second-tab-3
Bridge js main "const { commands } = await import('/src/platform/ipc.ts'); return await commands.windowGroupDetach('$other')"; Look 05-detached-3

Step '13 an agent asks while another program has the focus'
$n = Start-Process notepad -PassThru; Start-Sleep 4; [void][Win]::SetForegroundWindow($n.MainWindowHandle); Start-Sleep 1
Bridge fake main 2 0 0
Bridge js main 'const { flashTaskbarForRequest } = await import("/src/features/agents/taskbarFlash.ts"); flashTaskbarForRequest(); return document.hasFocus()'
foreach ($i in 1..8) { Shot "13-flash-$i"; Start-Sleep -Milliseconds 350 }
Taskbar; Bridge fake main 0 0 0; Look 13-answered; Start-Sleep 5; Look 13-answered-later

Step 'end'; Bridge windows; "app still runs: $(-not $app.HasExited)"
Stop-Process -Id $app.Id -Force -ErrorAction SilentlyContinue
Get-Content app.err.log, app.out.log | Select-String -Pattern 'badge|taskbar|panic|ERROR' | Select-Object -First 40
