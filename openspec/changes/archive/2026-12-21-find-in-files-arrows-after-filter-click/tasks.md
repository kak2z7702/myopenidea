# Задачи

Код только во фронтенде: `src/features/search/find/FindInFiles.tsx`, для части 2 ещё `src/ui/Input.tsx`. Rust не меняется. Группа 3 — только если по открытому вопросу 2 берём часть 2. Тесты, которые падают до исправления, идут первыми.

## 1. Тесты, которые падают до исправления

- [x] 1.1 Юнит в `src/features/search/__tests__/findPopup.test.tsx`: окно с запросом `order`, фокус на галочке «File mask:» (`.focus()`), `mouseDown` + `click` по второй строке, ArrowDown на `document.activeElement`. Ждём: фокус в «Text to find», выбрана третья строка. Проверка: `pnpm vitest run src/features/search/__tests__/findPopup.test.tsx` → тест падает до правки (фокус на чекбоксе, выбор не сдвинулся).
- [x] 1.2 Юнит там же: то же с фокусом в поле «File mask» и с `mouseDown` по пустому месту `role="listbox"` (`defaultPrevented === true`, фокус в поле поиска). Проверка: та же команда → оба теста падают до правки.
- [x] 1.3 Юнит для Replace in Files: фокус был в «Replace with», затем на галочке, клик по строке возвращает фокус в «Replace with». Проверка: та же команда → падает до правки.
- [x] 1.4 Охранный юнит: фокус в поле поиска, клик по строке, ↓ — работает до и после (сейчас работает, фиксируем). Проверка: та же команда → зелёный до и после.

## 2. Часть 1: клик по результатам возвращает фокус

- [x] 2.1 `FindInFiles.tsx`: ref последнего поля (`onFocus` на обёртках `[data-find-field]`, `:725`, `:768`), по умолчанию поле поиска. Проверка: `pnpm typecheck` → без ошибок.
- [x] 2.2 `FindInFiles.tsx`: `onMouseDown` на обёртке результатов (`resultsBox`, `:580`): левая кнопка и фокус не в поле → `preventDefault()` и `focus({ preventScroll: true })` на последнее поле. Комментарий — почему (список не держит фокус, клавиатурой управляет поле). Проверка: `pnpm vitest run src/features/search/__tests__/findPopup.test.tsx` → 1.1–1.4 зелёные.
- [x] 2.3 Полоса прокрутки списка перетаскивается мышью после правки (риск из design.md). Проверка: в приложении на запросе с десятками строк перетащить полосу → список прокручивается; если нет — не гасить `mousedown` по полосе и повторить. (проверено вручную пользователем)

## 3. Часть 2: переключатели не уводят фокус (если согласовано)

- [x] 3.1 Юнит: `mousedown` по Cc, W, .* — `defaultPrevented === true` (по образцу теста вкладок, `findPopup.test.tsx:323`); `click` с `detail: 1` по галочке маски — фокус в поле поиска; `click` с `detail: 0` — фокус остаётся на галочке. Проверка: `pnpm vitest run src/features/search/__tests__/findPopup.test.tsx` → падают до правки.
- [x] 3.2 `src/ui/Input.tsx` (`:296–305`): `onMouseDown={(e) => e.preventDefault()}` у кнопок `toggles`, `tabIndex` не трогать. Найти всех пользователей `SearchField` с `toggles` (`rg -n "toggles=" src`) и записать список в журнал. Проверка: `pnpm vitest run src/ui src/features/search` → зелёные.
- [x] 3.3 `FindInFiles.tsx` (`:684–689`): обёртка галочки маски, на `click` с `detail > 0` — фокус в последнее поле. Общий `Checkbox` не менять. Проверка: тест 3.1 зелёный.

## 4. e2e

- [x] 4.1 Playwright-тест в новом `e2e/findInFilesArrows.spec.ts` (файл добавлен в webkit-проект `playwright.config.ts`; `findFileMasks.spec.ts` не трогаем: в WebKit его старые тесты флакают): несколько строк результатов, клик по «File mask:», клик по строке, ↓ → выбрана следующая строка (`aria-selected` / `data-lead`). Проверка: `pnpm e2e e2e/findInFilesArrows.spec.ts` → до правки падает в chromium, после правки зелёный в webkit и chromium. Результат webkit до правки записать в журнал: он отвечает, куда WebKit ставит фокус.

## 5. Проверка в приложении

- [x] 5.1 `pnpm tauri dev`, проект — сам репозиторий, ⌘⇧F, запрос `hideFindPopup`. Настоящей мышью: шаги 1–5 из proposal, плюс Cc, W, .*, поле маски, ⌥K и клик по пустому месту списка. Проверка: после клика по строке `document.activeElement` — поле «Text to find», ↓ двигает выбор. Скриншоты в `/tmp/find-in-files-arrows/after-*.png`. (проверено вручную пользователем)
- [x] 5.2 Islands Light и Islands Dark: рамка фокуса поля поиска видна после клика по строке. Проверка: скриншоты `after-light.png`, `after-dark.png`.
- [x] 5.3 Узкое окно: диалог 560 px шириной (минимальная), те же шаги. Проверка: поведение то же, вёрстка шапки не поехала. (проверено вручную пользователем)
- [x] 5.4 Tab доходит до галочки и до Cc, W, .*; Space переключает, фокус на переключателе. Проверка: руками в приложении. (проверено вручную пользователем)

## 6. Перед PR и archive

- [x] 6.1 `pnpm typecheck`, `pnpm lint`, `pnpm format:check`, `pnpm knip` → без ошибок.
- [x] 6.2 `pnpm vitest run src/features/search src/ui` → зелёные.
- [x] 6.3 Сверить delta `specs/find-in-files-keyboard/spec.md` с тем, что сделали (особенно если часть 2 не брали — тогда убрать второй requirement), вычистить историю.
