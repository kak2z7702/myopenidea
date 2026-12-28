// Управляет dev-сборкой OpenIDEA через её отладочный мост (только 127.0.0.1, только debug-сборки).
// Запуск из рабочей копии с кодом: node <путь>/test-macos-bridge.mjs <команда> ...
//
//   windows                                        окна приложения: метка, заголовок, видимость
//   js <окно> '<код>'                              выполнить код в окне; можно await и return
//   fake <окно> <waiting> <interrupted> <unread> [<read>] [<префикс id>]
//                                                  подставить задачи в список окна (на диск не пишутся)
//   count <окно>                                   сколько задач ждёт по данным окна и какие
//   here <окно> <папка>                            открыть проект в этом окне (окно на экране Welcome)
//   open <окно> <папка>                            открыть проект в новом окне
//   press <окно> <текст кнопки>                    нажать кнопку с точным текстом
//   close <окно>                                   закрыть окно, как красной кнопкой
//   size <окно> <ширина> <высота>                  размер окна
//   action <окно> <id> [<json>]                    выполнить действие IDE
//   shot <окно> <файл.png>                         снимок содержимого окна
//
// Мост ищется сам по папке, из которой запущен скрипт. Другой порт: BRIDGE_PORT=9224.
import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";
import { resolve } from "node:path";

const [command, label, ...rest] = process.argv.slice(2);

function bridgePort() {
  if (process.env.BRIDGE_PORT) return Number(process.env.BRIDGE_PORT);
  const out = execFileSync(process.execPath, ["scripts/dev-status.ts"], { encoding: "utf8" });
  const { bridges } = JSON.parse(out);
  if (bridges.length !== 1) throw new Error(`Нужен ровно один мост, найдено ${bridges.length}. Задайте BRIDGE_PORT.`);
  return bridges[0].port;
}

function send(name, args) {
  return new Promise((done, fail) => {
    const socket = new WebSocket(`ws://127.0.0.1:${bridgePort()}`);
    const timer = setTimeout(() => fail(new Error("Мост не ответил за 30 секунд")), 30_000);
    socket.addEventListener("error", () => fail(new Error("Не удалось подключиться к мосту")));
    socket.addEventListener("open", () => socket.send(JSON.stringify({ id: "test", command: name, args })));
    socket.addEventListener("message", (event) => {
      const answer = JSON.parse(String(event.data));
      if (answer.id !== "test") return;
      clearTimeout(timer);
      socket.close();
      if (answer.success) done(answer.data);
      else fail(new Error(answer.error ?? "Мост вернул ошибку"));
    });
  });
}

const js = (code) => send("execute_js", { windowLabel: label, script: `return await (async () => { ${code} })();` });

async function run() {
  switch (command) {
    case "windows":
      return send("list_windows");
    case "js":
      return js(rest[0]);
    case "fake": {
      const [waiting, interrupted, unread, read = "0", prefix = `fake-${label}`] = rest;
      return js(`
        const { useAgents } = await import("/src/features/agents/storeState.ts");
        const { useProject } = await import("/src/platform/project.ts");
        const cwd = useProject.getState().project?.root ?? "/";
        const tasks = new Map(), unread = new Set();
        const add = (kind, count, fields) => {
          for (let n = 1; n <= count; n++) {
            const id = ${JSON.stringify(prefix)} + "-" + kind + "-" + n;
            tasks.set(id, { id, title: kind + " " + n, provider: "claude", model: null, status: "ready",
              isolation: "local", cwd, branch: null, base: null, baseCommit: null, error: null, createdMs: null,
              updatedMs: null, config: [], commands: [], usage: null, queue: [], ...fields });
            if (kind === "unread") unread.add(id);
          }
        };
        add("waiting", ${Number(waiting)}, { status: "needsInput" });
        add("interrupted", ${Number(interrupted)}, { interrupted: { reason: "quit", atMs: Date.now() } });
        add("unread", ${Number(unread)}, {});
        add("read", ${Number(read)}, {});
        useAgents.setState({ tasks, unread });
        return tasks.size;`);
    }
    case "count":
      return js(`
        const { useAgents } = await import("/src/features/agents/storeState.ts");
        const { waitingTasks } = await import("/src/features/agents/model.ts");
        const { tasks, unread } = useAgents.getState();
        const ids = waitingTasks(tasks.values(), unread).map((task) => task.id);
        return { count: ids.length, ids: ids.slice(0, 20) };`);
    case "here":
      return js(`
        const { executeAction } = await import("/src/platform/actions.ts");
        void executeAction("file.openProjectPath", ${JSON.stringify(resolve(rest[0]))});
        return "открывается";`);
    case "press":
      return js(`
        const text = ${JSON.stringify(rest[0])};
        const button = [...document.querySelectorAll("button")].find((b) => b.textContent.trim() === text);
        button?.click();
        return button ? "нажата" : "такой кнопки нет";`);
    case "close":
      return js(`setTimeout(() => window.__TAURI__.window.getCurrentWindow().close(), 100); return "закрывается";`);
    case "size":
      return send("resize_window", { windowId: label, width: Number(rest[0]), height: Number(rest[1]), logical: true });
    case "open":
      return js(`
        const { openProjectInWindow } = await import("/src/features/app/windows.ts");
        void openProjectInWindow(${JSON.stringify(resolve(rest[0]))}, true);
        return "открывается";`);
    case "action":
      return js(`
        const { executeAction } = await import("/src/platform/actions.ts");
        return await executeAction(${JSON.stringify(rest[0])}, ${rest[1] ?? "undefined"});`);
    case "shot": {
      const shot = await send("capture_native_screenshot", { windowLabel: label, format: "png" });
      const url = typeof shot === "string" ? shot : (shot?.dataUrl ?? shot?.data ?? JSON.stringify(shot));
      if (!url.startsWith("data:image/")) throw new Error(`Снимок не получен: ${url.slice(0, 300)}`);
      writeFileSync(rest[0], Buffer.from(url.slice(url.indexOf(",") + 1), "base64"));
      return rest[0];
    }
    default:
      throw new Error("Команды: windows, js, fake, count, here, open, press, close, size, action, shot");
  }
}

try {
  console.log(JSON.stringify(await run(), null, 2));
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
