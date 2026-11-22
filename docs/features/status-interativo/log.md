# Implementation log - status-interativo

<!-- Written by /implement only, append-only. One "Run" section per /implement run and one block per task, filled from the agents' YAML reports. The stack agents read this file before coding and follow the decisions recorded here; never re-decide something already logged without a scope request. -->

## Run 2026-11-20

Mode: no `--step` (pause only on blockers, scope requests, user tasks and questions). No commit until Task 16 (spec, Implementation order). Spec approved by the user on 2026-11-20.

### Task 1 - Linha de base de testes e cobertura (done)

- **Files:** none in the repo (`luacov.stats.out` rewritten by the run, gitignored).
- **Decisions:**
  - Baseline on `HEAD` `a7f6b5a`, Neovim 0.12.3 from mise, `BUSTED_SEED=12345 CI=true`.
  - `check`: 0 warnings, 0 errors in 217 files. `format-check`: pass (308 files, 0 changed).
  - `unit`: 1992 successes, 0 failures, 0 errors, 39 pending (integration specs), 735.7 s.
  - `integration` (0.12.3): 41 files, 614 passed, 2 failed, 0 errors. Both failures come from the environment the check ran in (inside a Claude Code shell), not from the code:
    - `tests/integration/claude_stub_spec.lua:14` "the stub claude on PATH is the first PATH entry": expected `/mnt/data/workspaces/claudinho.nvim/tests/bin`, got `/home/phrb/workspaces/claudinho.nvim/tests/bin` (the repo is reached through two paths, the test compares unresolved paths).
    - `tests/integration/session_spec.lua` "session gives the process the port and the token of its own tab, and not vim.env": `vim.env.CLAUDE_CODE_SSE_PORT` is `38525`, inherited from the Claude Code shell (confirmed: the shell has `CLAUDE_CODE_SSE_PORT=38525`).
      These are the comparison baseline for later gates; reported as out of scope (test isolation from the ambient environment).
  - `claude --version`: 2.1.329 (Claude Code). The spec measured 2.1.328; fixtures stay under `tests/fixtures/tui/2.1.328/` for the measured screens (Task 2), new captures go under the installed version (Task 3).
  - Coverage total 90.20%. Per file (%): commands 81.37, config 99.66, conflict 94.12, diff 98.90, diff_inline 87.16, health 98.92, init 91.10, integrations 65.18, lockfile 83.11, logger 89.47, mention_queue 98.10, notify 100, selection 93.00, server/client 97.28, server/frame 96.95, server/handshake 85.11, server/http 95.83, server/init 93.55, server/mock 66.94, server/tcp 96.68, server/utils 86.60, session 98.87, session_settings 89.13, sessions 98.26, sources/relay 59.68, sources/session_data 95.24, terminal 100, terminal/paste_fix 97.37, tools/check_document_dirty 100, tools/close_all_diff_tabs 100, tools/close_tab 96.15, tools/get_current_selection 98.18, tools/get_diagnostics 97.56, tools/get_latest_selection 100, tools/get_open_editors 95.52, tools/get_workspace_folders 100, tools/init 90.48, tools/open_diff 100, tools/open_file 97.30, tools/save_document 100, ui/status 100, ui/tabbar 98.73, ui/window 43.30 (most of it is covered by integration specs, not by the unit run), utils 95.74, visual_commands 55.82.

### Task 5 - Limites de uso e modo vim no JSON da statusline (done)

- **Files:** `lua/claudinho/sources/session_data.lua`, `lua/claudinho/types.lua`, `tests/unit/sources/session_data_spec.lua`, `tests/fixtures/claude/statusline_rate_limits_both.json`, `statusline_rate_limits_one.json`, `statusline_rate_limits_empty.json`, `statusline_rate_limits_wrong_types.json`, `statusline_vim_normal.json`.
- **Decisions:**
  - `ClaudinhoUsageWindow` (`{ used, resets_at? }`) and `ClaudinhoRateLimits` are declared in `types.lua` (spec section 0). `ClaudinhoStatuslineData` stays in `session_data.lua`, where it already lived, with the new `rate_limits` and `vim_mode` fields; later tasks reference these class names.
  - `rate_limits(t)` returns nil for a non-table, an array, or an empty table without the `vim.empty_dict()` metatable (compared with `getmetatable(vim.empty_dict())`); it returns `{}` for a marked empty dict or when no window is usable. A window with a valid `used_percentage` and a bad `resets_at` is kept, without `resets_at`.
  - The old `statusline_wrong_types` case still gives `{}` (absent keys do not appear).
- **Assumptions:** the busted decoder (`tests/busted_setup.lua`) does not mark empty objects, so `statusline_rate_limits_empty.json` gives nil in the unit run; the `{}` result is tested with a stubbed `vim.empty_dict`. Real Neovim marks `{}`, so the fixture gives `{}` there.
- **Checks:** `session_data_spec` 39 successes, 0 failures; `check` 0 warnings; treefmt on the touched files clean.

### Task 2 - Fixtures de tela medidas e script de captura (done)

- **Files:** `scripts/dump_tui_screen.lua`, `tests/fixtures/tui/2.1.328/{start_auto,start_no_suggestion,manual,accept_edits,plan,typed_text,multiline,slash_menu,empty_after_esc,ctrl_c,effort_picker,model_picker,bypass_accept}.txt`.
- **Decisions:**
  - The fixtures are built from the section 11 excerpts, as the spec asks; the mode lines come from F4. Rule lines are 80 columns of U+2500; the header item `● high · /effort` is right-aligned to column 78. Trailing spaces are trimmed except on the U+00A0 prompt lines (`empty_after_esc` keeps them). `multiline`, `slash_menu`, the pickers and `bypass_accept` are partial screens, as in the spec. 11 fixtures carry U+00A0 after `❯`; `bypass_accept`, `effort_picker` and `model_picker` correctly carry none.
  - Deviation from the spec's Done when: `:luafile` takes no arguments (checked on 0.12.3: `:luafile a.lua foo` gives E5112, "cannot open a.lua foo"). The script reads the name from the chunk argument (`:lua loadfile("scripts/dump_tui_screen.lua")("<name>")`) and, without one, asks for it with `vim.fn.input` (empty answer cancels). The header comment documents both ways.
  - The version comes from the x.y.z in `<terminal_cmd or claude> --version`; trailing blank lines of the buffer are dropped; an existing file is never overwritten; nothing is sent to the terminal.
- **Checks:** `check` 0 warnings; treefmt clean on the script and the fixtures; luacheck on the script clean. The script was not run (needs a real session); Task 3 exercises it.

### Task 6 - Valor único de uso e relógio de reset (done)

- **Files:** `lua/claudinho/usage.lua` (new), `tests/unit/usage_spec.lua` (new, 13 cases).
- **Decisions:**
  - `ClaudinhoUsageValue` (`{ five_hour?, seven_day? }`) is declared in `usage.lua`; `types.lua` unchanged (Task 5 already holds `ClaudinhoUsageWindow` and `ClaudinhoRateLimits`).
  - `update(nil)` returns false and keeps the value (an absent `rate_limits` does not change it); `update({})` clears the windows and returns true. `update` copies the windows; `changed` compares `used` and `resets_at` of each window.
  - `windows(now)` only filters, never mutates. The tick removes expired windows from `M.state.value`, schedules `require("claudinho.ui.window").refresh()` only when a window expired, and stops and closes the timer when no future reset is left. The timer is not armed when every `resets_at` is already past.
  - Test seams: `M.now()`, `M.new_timer()`, `M.TICK_MS = 500`. Nothing goes to log or disk (`usage.lua` does not require the logger).
  - Not wired yet: `usage.update` from `session.lua` and `usage.stop()` on `VimLeavePre` (Task 8).
- **Checks:** `usage_spec` 13 successes, 0 failures; `check` 0 warnings (219 files); treefmt clean on both files.

### Task 7 - Statusline: regiões, uso, cores e largura (done)

- **Files:** `lua/claudinho/ui/status.lua`, `tests/unit/ui/status_spec.lua` (40 cases).
- **Decisions:**
  - Added `items`, `percent`, `level`, `format_reset`, `layout`, `build`, `setup_highlights`, `MIN_GAP`, `DAYS`, `MONTHS`, `HIGHLIGHTS`, `CLICK_FUNC`. `M.text` is unchanged (base-ui cases still pass); `render` builds from the active tab, `usage.windows` and the window width (`vim.o.columns` with `laststatus=3`, otherwise `nvim_win_get_width(vim.g.statusline_winid or 0)`).
  - Left for Task 11 (its Files include `status.lua`): `M.click`, `install_click_handler`, `left_mode` and the `ModeChanged` autocmd. `M.CLICK_FUNC = "ClaudinhoStatusClick"` is already used in the left `%N@v:lua.ClaudinhoStatusClick@` regions; until Task 11 installs the handler, a click there would call an undefined global (temporary, no commit before Task 16). `window.lua` must call `status.setup_highlights()` (Task 11).
  - `layout(left_width, usage, width, now)` returns a list of `{ text, level }`. Variant 3 keeps the first present item without a time, so with only `7d` present it goes from variant 2 straight to nothing. A nil width means no limit; a nil `now` defaults to `os.time()`. Widths via `vim.fn.strdisplaywidth`.
  - Colored items are `%$Group$text%*`; the separator between usage items stays uncolored. Groups `ClaudinhoUsageWarn` and `ClaudinhoUsageError` link to theme groups.
  - `format_reset` uses no `%a`/`%b` (own `DAYS`/`MONTHS`), so it does not depend on the locale; tested with `TZ` switched through LuaJIT ffi (America/Sao_Paulo, America/New_York) and `LC_TIME` switched (only `en_US.utf8` and `C` exist on this machine).
- **Docs pending:** README pt/en (usage format, time formats, 80%/95% thresholds, highlight groups) - Task 13.
- **Checks:** `status_spec` 40 successes, 0 failures; `check` 0 warnings; treefmt clean.

### Task 3 - Captura das telas que faltam (done)

- **Decisions:**
  - User decision (2026-11-20): `scripts/dump_tui_screen.lua` asks before overwriting an existing fixture (`vim.fn.confirm`, default No) instead of refusing, so a screen can be captured again under the same name. Changes the Task 2 Done when ("recusa sobrescrever").
  - The first `permission_edit` capture (in `~/.config/nvim`) showed a clarifying question dialog (AskUserQuestion, options 1-5), not the edit permission; kept as `tests/fixtures/tui/2.1.329/ask_question.txt`. It has no `❯` + U+00A0 (consistent with H1).
  - `scripts/dump_tui_screen.lua` replaces U+2014 with "-" in the dump (spec section 11: the em dash of the original text becomes "-" in fixtures); `permission_bash.txt` was fixed by hand ("auto mode handles these prompts for you -").
  - `permission_edit.txt` and `permission_bash.txt` (2.1.329) show the edit and Bash permission dialogs: one rule above, no R2, no `❯` + U+00A0 (the selected option is `❯ 1. Yes` with a normal space). Consistent with H1. A U+00A0 also appears after `⎿` in an answered-question line of the transcript (not inside R1/R2).
  - The captures were made in `~/.config/nvim`, so they carry that path (`/home/phrb/.config/nvim` in `permission_bash.txt`); no secrets on screen. Pointed out to the user.
  - `trust_folder.txt` (2.1.329, captured in `/home/phrb/testep`): the folder trust dialog opens with "No, exit" selected by default (confirmed by the user); one rule above, no R2, no `❯` + U+00A0. Consistent with H1.
  - `working_empty.txt` (user capture): spinner `✶ Harmonizing…` above R1, `❯` + U+00A0 empty, R2: the prompt stays visible while Claude works (rule 9).
  - At the user's request ("pode seguir direto"), the main session captured the remaining screens itself: a headless Neovim 0.12.3 (`--clean`, 100x40, `window.layout = "tab"`, the repo plugin on the runtimepath) in `/tmp/rascunho` (git repo with `a.lua`), with the Claude Code env vars of the parent session removed, keys sent through `nvim_chan_send` over RPC and each screen saved with `scripts/dump_tui_screen.lua`. Driver scripts stayed in the session scratchpad (not in the repo). Real Claude Code 2.1.329 on the user's account. `working_text.txt` (the user's first try caught an idle prompt, not a working one) was deleted and captured again.
  - `working_text.txt`: spinner `✻ Moonwalking…` above R1, `❯` + U+00A0 + `texto de teste`, R2.
  - `suggestion_after_reply.txt`: no suggestion after a 15-paragraph answer without tools; after a short question about `a.lua` the gray suggestion `torna o x local` appears as `❯` + U+00A0 + text, identical in the buffer to typed text (as the spec measured, F2).
  - `suggestion_after_delete.txt`: typing `k` over the suggestion shows `❯ k`; after Backspace the same suggestion (`torna o x local`) comes back, not the `Try "..."` example and not an empty prompt.
  - `plan_approval.txt`: "Claude has written up a plan and is ready to execute. Would you like to proceed?" with options 1-3; no `❯` + U+00A0.
  - `config_menu.txt`: `/config` (tabs Settings/Status/Config/Usage/Stats, search box, list); no `❯` + U+00A0. The menu lists "Prompt suggestions on".
  - `vim_insert.txt` and `vim_normal.txt` (editor mode vim, plan mode): both show R1, `❯` + U+00A0 empty, R2. INSERT shows `-- INSERT --` before the mode line; NORMAL shows no vim marker in the footer, so the buffer alone does not tell NORMAL from vim off; the statusline JSON `vim.mode` (Task 5) is the source. `editorMode` was set back to `normal` afterwards (now `"editorMode": "normal"` in `~/.claude/settings.json`).
  - `bypass_on` skipped (optional, it needs accepting the bypass dialog).
  - H1 checked by the main session over every 2.1.329 dialog (`ask_question`, `permission_edit`, `permission_bash`, `trust_folder`, `plan_approval`, `config_menu`): none shows `❯` + U+00A0, and none has R1 and R2 around a prompt line. H1 holds. No fixture has an em dash.
  - The user reviewed every 2.1.329 fixture (2026-11-20). Task 3 done.

### Task 4 - Leitura da tela da TUI (done)

- **Files:** `lua/claudinho/sources/tui_screen.lua` (new: `parse`, `read`, `ready`; constants `TAIL`, `MIN_RULE`, `MAX_FOOTER`, `MAX_INPUT`, `FALLBACK_LINES`, `MAX_LABEL`, `MODE_SYMBOLS`, `LABELS`, `TRANSIENT`, `PROMPT_MARK`), `lua/claudinho/types.lua` (`ClaudinhoScreen`: `prompt`, `mode`, `mode_line`), `tests/unit/sources/tui_screen_spec.lua` (54 cases).
- **Decisions:**
  - Every fixture of `2.1.328/` and `2.1.329/` has an expectation (the spec checks that none is missing): dialogs and pickers give no prompt; `working_empty`, `vim_insert`, `vim_normal`, `empty_after_esc`, `start_no_suggestion` give `"empty"`; `working_text`, `typed_text`, `multiline`, `suggestion_after_reply`, `suggestion_after_delete`, `start_auto` give `"text"` (the `Try "..."` example included).
  - Deviation from section 1 (mode line): a leading vim marker (`^%-%- %u[%u ]*%-%- `, e.g. `-- INSERT -- `) is skipped before reading the mode line; `vim_insert` shows `-- INSERT -- ⏸ plan mode on ...`, which the "starts with a symbol" rule alone would read as `default`.
  - The mode label may be followed by `" ("`, `"·"` or `" ·"` (real lines: `manual mode on · install gh ...`).
  - R2 is the lowest rule; the footer is the lines below it without the trailing blank ones; more than 8 lines means the field is not recognized, and earlier rules are not tried.
  - `read(buf)` returns nil and logs nothing on a non-number, an invalid buffer or any error; `parse` never raises (non-string entries read as `""`, body in `pcall`).
  - `ready` lives in `tui_screen` (tested by `tui_screen_spec`); `tui_keys` (Task 9) calls it.
- **Checks:** `tui_screen_spec` 54 successes with three seeds; `check` 0 warnings (221 files); treefmt clean.

### Task 8 - Modo ao vivo e uso nos POSTs da sessão (done)

- **Files:** `lua/claudinho/session.lua`, `lua/claudinho/session_settings.lua`, `lua/claudinho/sessions.lua`, `lua/claudinho/config.lua`, `lua/claudinho/types.lua`, `tests/unit/session_spec.lua`, `tests/unit/session_settings_spec.lua`, `tests/unit/sessions_spec.lua`, `tests/unit/config_spec.lua`, `tests/integration/session_spec.lua`, `tests/integration/relay_spec.lua`.
- **Decisions:**
  - `apply_post` reads the screen on statusline POSTs (`read_mode`), keeps `session.vim_mode` (not in `session.data`), calls `usage.update`. A change of `vim_mode` counts as `changed` (on_change and redraw), which Task 11 needs.
  - Rereads `M.REREAD_MS = { 150, 400, 1000 }` are scheduled at once, measured from the POST, sharing a `done` flag (the first reading that decides stops the others); a newer POST (`screen_gen`), a closing session or `state ~= "running"` drops them. A reading that raises is wrapped in `pcall` and counts as not decided. Nothing from the screen goes to the logger.
  - The hook path is unchanged and never reads the screen; whichever of hook or screen is processed last wins `session.data.mode`.
  - `terminal.prompt_suggestions` (default `true`; validated as a boolean when `terminal` is a table, error `[Claudinho] terminal.prompt_suggestions = <v> is not valid; using true.`). Only with `false`: `promptSuggestionEnabled = false` in the settings file and `CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION=false` in the job env, set before `config.env` (which overrides). With the default, the settings file has exactly `statusLine` and `hooks`, as before.
  - `VimLeavePre` calls `usage.stop()` (lazy require) before `kill_all`; `kill_all` and tab closing never touch the usage value.
- **Assumptions:** the usage value is global, so a statusline POST from any tab updates it, in POST order (rule 50).
- **Env vars:** `CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION=false` in the tab process env only when `terminal.prompt_suggestions = false`.
- **Docs pending:** README pt/en (`terminal.prompt_suggestions`, default terminal table in the config example); CHANGELOG (option; mode also read from the tab screen with rereads); ARCHITECTURE (statusline POST flow: screen reading, rereads, `vim_mode`, `usage.update`).
- **Checks:** 27 unit spec files touching these modules pass; `check` 0 warnings; treefmt clean; integration with the parent Claude Code env vars removed: 41 files, 618 passed, 1 failed (`claude_stub_spec` symlinked PATH, the Task 1 environment failure). The `session_spec` vim.env case passes once `CLAUDINHO_PORT`, `CLAUDINHO_TOKEN` and `CLAUDE_CODE_SSE_PORT` are unset (this shell exports all three; Task 1 named only the last).

### Task 9 - Guarda e envio de teclas; `select-model` com a guarda (done)

- **Files:** `lua/claudinho/tui_keys.lua` (new: `REPLIES`, `SHIFT_TAB`, `ready(s, need_empty)`, `mode_next`, `select_effort`, `send_model`), `lua/claudinho/init.lua`, `tests/unit/tui_keys_spec.lua` (new, about 70 cases over the real `tui_screen.parse` and the fixtures), `tests/unit/init_spec.lua`.
- **Decisions:**
  - `M.ready(s, need_empty)` covers the common steps 3 and 4 (vim_mode not INSERT, then the screen read); steps 1 and 2 (no tab, exited tab) live in the private `guarded_tab`, used by `mode_next`, `select_effort` and `send_model`. `ready` returns `ok, reply`; the `text` reply becomes `text_suggestions` unless `s.config.terminal.prompt_suggestions == false` (no `terminal` table counts as suggestions on).
  - `open_with_model` runs the guard before the picking check (spec order); a refused guard replies and opens nothing; a module-level picking lock is freed through `pcall` on error; `on_choice` sends through `tui_keys.send_model` and checks the guard again. With no active tab the choice opens unguarded and `on_choice` creates the tab with `--model`.
  - A closed channel replies through `send_to_terminal` (`Cannot send text: ...`); `tui_keys` adds no second reply.
  - `select_effort` returns false without showing the window when the send fails; otherwise `window.show({ focus = true })` and `startinsert` when the mode is not `t`.
  - No `vim.schedule`, `defer_fn` or wait between the screen read and the send (spied in the spec). `types.lua` unchanged.
- **Fix found by the Task 9 gate (in Task 6 code):** `usage.now()` called `vim.uv.clock_gettime`, missing from the luv of the system Neovim `/usr/bin/nvim` 0.12.6 (present on the mise 0.12.3); the statusline render raised E5108 there. `now()` now uses `clock_gettime("realtime")`, else `gettimeofday()` (`sec + usec / 1e6`), else `os.time()`, chosen per call, wrapped in `pcall`; three new `usage_spec` cases (16 total). Deviation from section 4, which names only `clock_gettime`.
- **Docs pending:** README pt/en (guard replies `busy`, `text`, `text_suggestions`, `vim`; `select-model` with the guard and the lock); CHANGELOG (`select-model` refuses with a reply when a dialog or text is on the prompt, and never opens a second choice).
- **Checks:** 21 unit specs around init/tui_keys/commands plus send, send-text, add and tree-add (unchanged) pass (459 ok); `check` 0 warnings; treefmt clean. Integration with the parent env vars removed, on both Neovims: 0.12.3 (mise) 618 passed, 1 failed; 0.12.6 (`/usr/bin/nvim`) 618 passed, 1 failed; the failure is `claude_stub_spec` symlinked PATH (environment). The earlier `criteria_isolation`, `session_exit_key` and `window_spec` failures came from the E5108 and no longer reproduce.
- **Note for later gates:** the integration script uses whatever `nvim` is first on PATH; `/usr/bin/nvim` 0.12.6 is the system one. Run it through `mise exec --` for 0.12.3.

### Task 10 - Subcomandos `select-effort` e `mode-next` e preset (done)

- **Files:** `lua/claudinho/commands.lua`, `tests/unit/commands_spec.lua`, `tests/unit/keymaps_spec.lua`.
- **Decisions:**
  - `SUBCOMMANDS` gains `select-effort` and `mode-next` after `select-model`; the handlers call `tui_keys.select_effort` and `tui_keys.mode_next` (required lazily, as `select-model` does with `claudinho`) and ignore extra arguments; no tab is created (the "No Claude tabs open" reply lives in `tui_keys`, Task 9).
  - `PRESET` gains `<leader>ae` (`select-effort`) and `<leader>ap` (`mode-next`) after `<leader>am` (22 keys). The base-ui rule 69 protection needed no code change: `apply_preset` already applies it to every entry.
- **Docs pending:** README pt/en (commands table and preset table); CHANGELOG (the two subcommands and keys).
- **Checks:** `commands_spec` and `keymaps_spec` 73 successes; luacheck and treefmt clean on the three files. Gate with integration runs together with Task 11.

### Task 11 - Janela: clique, grupos de uso, modo devolvido e redraw do reset (done)

- **Files:** `lua/claudinho/ui/status.lua`, `lua/claudinho/ui/window.lua`, `tests/unit/ui/status_spec.lua` (51 cases), `tests/integration/window_spec.lua` (10 new cases); fix in `lua/claudinho/init.lua` and `tests/unit/init_spec.lua`.
- **Decisions:**
  - `status.lua` gains `M.left_mode`, `M.click` (button `l` only; action in `vim.schedule`; minwid 1 `open_with_model`, 2 `tui_keys.select_effort`, 3 `tui_keys.mode_next`) and `M.install_click_handler` (`_G.ClaudinhoStatusClick`).
  - Restore rule: minwid 3 always restores; 2 restores only when `select_effort` returns false; 1 only when `open_with_model` returns false. Restore `t` runs `startinsert` only when the current window shows a terminal; restore `i` feeds `gi`.
  - `window.setup` calls `status.setup_highlights()` and `status.install_click_handler()`; `ColorScheme` relinks the status groups (a user override wins, before or after setup, in a user `ColorScheme` autocmd, after `:colorscheme`); new `ModeChanged` (`t:*`, `i:*`) in `ClaudinhoWindow` records `vim.v.event.old_mode` only when it is `t` or `i` and clears it in a `vim.schedule` only if unchanged. `teardown` deletes the augroup and clears `left_mode`.
  - `usage.lua`'s scheduled `window.refresh()` needed no change (refresh draws nothing when the window is hidden).
  - Fix joining Tasks 9 and 11: `init.open_with_model` returned nil on every path, so a refused model click never restored the mode. It now returns `false` on every path that opens no choice (no models, exited tab, guard refuses, choice already open, `vim.ui.select` raising) and `true` when the choice opens (no-tab case included); `@return boolean opened`; six `init_spec` cases.
  - Left to Task 12: whether a click in insert mode takes the mode away (the `i` branch is unit-tested only).
- **Docs pending:** README pt/en (click on model, effort and mode; mode given back; `ClaudinhoUsageWarn`/`ClaudinhoUsageError` linked to `DiagnosticWarn`/`DiagnosticError`, with an override example in a `ColorScheme` autocmd); ARCHITECTURE (click flow: `ClaudinhoStatusClick`, `left_mode` via `ModeChanged`, scheduled action); CHANGELOG (clickable regions).
- **Checks (Tasks 10 and 11 together):** 21 related unit specs 505 successes; `check` 0 warnings (223 files); treefmt clean on 9 files; integration on mise 0.12.3 with the parent env vars removed: 628 passed, 1 failed (`claude_stub_spec` symlinked PATH, environment).

### Task 12 - Stub de TUI e critérios de integração (done)

- **Files:** `tests/bin/claude_tui.lua` (TUI stub run with `nvim --clean -l`: raw TTY, draws fixture screens, logs received bytes, switches screen by script or control file), `tests/helpers/tui_stub.lua`, `tests/helpers/tui_child.lua` (child Neovim over RPC: exec, mouse, click_region, focus, post, state, screen, received), `tests/integration/status_click_spec.lua` (26 cases), `tests/integration/criteria_status_spec.lua` (15 cases); approved scope: `lua/claudinho/ui/status.lua`, `tests/unit/ui/status_spec.lua` (55 cases).
- **Decisions:**
  - Answer to the open point of section 5: a click in insert mode does not take the mode away (no `i:*` ModeChanged, mode stays `i`, `left_mode` nil), so the `i` branch of the restore never runs from a real click and stays unit-tested only. From terminal mode: `t:nt`, then the plugin gives it back.
  - Defect found and fixed (scope approved by the user, 2026-11-20): with `laststatus=3` and focus in the Claude window, the `<LeftRelease>` of a hand-speed click (about 80 ms after the press) took terminal mode away again after the restore. `M.click` now reads `left_mode` synchronously, then `M.after_release(fire)` waits for `<LeftRelease>` (one-shot `vim.on_key`) or `M.RELEASE_TIMEOUT_MS = 500` (timer), whichever comes first; cleanup runs before `fire()`, and the whole action plus the restore run on the next `vim.schedule` tick (the effort click's `startinsert` in `tui_keys.select_effort` is covered too). Seams `M.after_release`, `M.new_timer`. A double click on the mode still sends two Shift+Tab. The click helper holds `HOLD_MS = 80` between press and release so the real order is tested.
  - The spec's "`mouse=`: nothing" case is left out: `nvim_input_mouse` ignores `'mouse'` (only the TUI stops mouse reporting); noted in the header of `status_click_spec.lua`.
  - Stub files are keyed by tab port in `CLAUDINHO_TUI_DIR` (`<port>.log`, `<port>.screen`); `CLAUDINHO_TUI_SCRIPT` and `CLAUDINHO_TUI_SCREEN` as in the spec. 2.1.328 fixtures drive the mode cycle and the effort picker; 2.1.329 `permission_edit` for the guard. Windows are widened (`right.width = 0.8`, 120x40) so the stub's 80-column rules do not wrap. The click child starts once per file and stops in a final `it` plus `VimLeavePre`, under the 40 s file limit.
  - `criteria_status_spec` covers: 20 mode switches each under 1 s; the mode at the first POST and through a reread; a background tab keeping its own mode; the guard refusing over a dialog, a picker and typed text with the right reply and no bytes sent (plain `text` reply with `prompt_suggestions = false`; Shift+Tab still sent over typed text); usage shown in the other tab after a switch; a window with `resets_at` 2 s away leaving within 1 s (tab running, hidden and ended); narrow-width cutting; `laststatus=0` with `mode-next` and `select-effort`.
- **Env vars (tests only):** `CLAUDINHO_TUI_DIR`, `CLAUDINHO_TUI_SCRIPT`, `CLAUDINHO_TUI_SCREEN`.
- **Docs pending:** ARCHITECTURE (the click acts after `<LeftRelease>` or 500 ms, because the release takes terminal mode away at `laststatus=3`).
- **Checks (mise 0.12.3, parent env vars removed):** `status_spec` 55; `status_click_spec` 26, stable over 6 runs (~16 s); `criteria_status_spec` 15 (~8 s); `window_spec` 51; luacheck and treefmt clean. Full gate runs in Task 15.

### Review (done)

- **Reviewers:** `code-reviewer` (verdict ship; 3 minor bugs, 3 standards notes, 4 questions) and `security-reviewer` (verdict safe; 2 low). No blocker, so no second review round.
- **Fixed** (files: `config.lua`, `session.lua`, `tui_keys.lua`, `sources/session_data.lua`, `ui/status.lua`, `session_settings.lua` and their unit specs, `tests/integration/status_click_spec.lua`):
  - `tab-restart` takes `terminal.prompt_suggestions` from `config.current()` (shallow copy of `session.config` with the current value in `terminal`; other per-session keys untouched): settings file, env and guard reply follow it (spec section 8).
  - Out-of-range usage: `session_data` drops a `resets_at >= 1e11` (keeps the window without a time) and a window with `used_percentage > 1000`; `format_reset` returns `""` when `os.date` gives nil (in `pcall`) and the item omits the `(...)` part. A `resets_at = 1e17` used to raise E5108 in every Claude statusline redraw.
  - Slow click: after the 500 ms timeout, `after_release(fire, on_late)` keeps a bounded listener (`LATE_RELEASE_MS = 3000`; removed on the late `<LeftRelease>` or any other key except `<LeftDrag>`/`<MouseMove>`) that only gives terminal mode back, and only when the action did not take the input over (effort sent, model choice open). Integration case with a 700 ms hold at `laststatus=3`.
  - One `config.suggestions_off(config)` helper, used by `session.lua` and `tui_keys.lua`.
  - Section 10 observability: `session.read_mode` logs `logger.debug("status", ...)` with the prompt kind and mode code only; `tui_keys` logs the guard refusal reason (`busy`, `text`, `vim`, `no tab`, `exited`). Never screen text, typed text or usage values.
  - Doc comments this feature added past 120 columns rewrapped (`types.lua` keeps one-line `@field`, as the rest of that file).
  - Security low 2: `/home/<user>/` in the 2.1.329 fixtures replaced by `/home/user/` (same width) in `permission_bash`, `working_empty`, `trust_folder`.
- **Open questions from the review, for the manual script (Task 15):** a prompt with only typed spaces reads as empty, so `/effort` is appended after them (does Claude still run it as a command?); `manual` by absence of a mode line (an unknown footer hint replacing it would briefly show `manual`); `/model <v>` sent while Claude is generating (runs now or queued?); `vim_mode` is refreshed only by statusline POSTs (a NORMAL switch less than 300 ms before a key action is not seen; refusals are the safe direction).
- **Checks:** related unit specs pass; luacheck and treefmt clean on 11 files; `status_click_spec` 27 passed in 3 runs.

### Tasks 13 e 14 - Docs (done)

- **Files:** `README.md`, `README.en.md` (`docs-writer`: Modo row, new sections Cliques, Limites de uso, A guarda das teclas; commands and preset tables; `terminal.prompt_suggestions` in the config example; new Limitações), `CHANGELOG.md` (Unreleased Added/Changed), `ARCHITECTURE.md` (`tui_screen`, `tui_keys`, `usage`; POST flow; wall-clock tick with fallback; click flow), `PROTOCOL.md` (`promptSuggestionEnabled` and `CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION` only with `prompt_suggestions = false`; the statusline body also carries `rate_limits` and `vim.mode`), `CLAUDE.md` (`## Structure`: `sources/tui_screen.lua`, `tui_keys.lua`, `usage.lua`, `tests/bin/claude_tui.lua`, `tests/fixtures/tui/<version>/`, `scripts/dump_tui_screen.lua`; `## Testing`: run the integration script through `mise exec --`, unset the inherited Claude Code vars). `CLAUDE.md` was edited by the main session with the user's approval (outside the docs-writer scope); `## Test suites` and `## Workflow` unchanged.
- **Decisions:** the README lists the four replies of `tui_keys.REPLIES` (busy, text, text with suggestions, vim); the Task 13 Done when says three, written before the vim reply existed. The TUI stub env vars (`CLAUDINHO_TUI_*`) are test-only and stay out of the README.
- **Criteria commands (spec Verification):** no file writes in `tui_screen.lua`, `tui_keys.lua`, `usage.lua`; the only sends are `SHIFT_TAB`, `/effort` and `/model <value>` in `tui_keys.lua`; no em dash in the docs or the feature files. One em dash exists in `tests/unit/send_complete_event_spec.lua:7`, from commit `ecad272` (before this feature): out of scope, for the backlog.

### Task 15 - Verificação final e medição (done)

- **Gate (test-runner, full, parent Claude Code env vars stripped):**

  | Suite                | Before (Task 1, `a7f6b5a`)                   | After                                        | Why                                                                                     |
  | -------------------- | -------------------------------------------- | -------------------------------------------- | --------------------------------------------------------------------------------------- |
  | `check`              | 0 warnings, 217 files                        | 0 warnings, 228 files                        | 11 new files (modules, specs, helpers, stub, script)                                    |
  | `format`             | pass                                         | pass (325 files, 0 changed)                  |                                                                                         |
  | `unit` (seed 12345)  | 1992 ok, 0 failures, 39 pending, 735.7 s     | 2236 ok, 1 failure, 41 pending, 677.5 s      | +244 cases; +2 pending = the two new integration files; the failure is fixed below      |
  | `integration` 0.12.3 | 41 files, 614 passed, 2 failed (environment) | 43 files, 670 passed, 1 failed (environment) | +56 cases (`status_click_spec`, `criteria_status_spec`, new `window`/`session`/`relay`) |
  | `integration` 0.12.0 | not run                                      | 43 files, 670 passed, 1 failed (environment) |                                                                                         |
  | Coverage total       | 90.20%                                       | 90.85%                                       | new modules covered at 96-100%                                                          |
  - The integration failure on both versions is `claude_stub_spec` "first PATH entry" (the repo is also reached through the `/home/phrb/workspaces` symlink path): environment. The baseline `session_spec` vim.env failure is gone because the gate now strips `CLAUDINHO_PORT`, `CLAUDINHO_TOKEN` and `CLAUDE_CODE_SSE_PORT`.
  - Unit failure: `tests/unit/provenance_spec.lua:96` - the three new modules were not in `new_modules`. Fixed (`quality-fixer`: `sources/tui_screen.lua`, `tui_keys.lua`, `usage.lua` added; they have no `-- Origin:` line, written from scratch); `provenance_spec` 51 successes.
  - Coverage per file that changed (%), before -> after: `commands` 81.37 -> 86.26, `init` 91.10 -> 92.86, `server/tcp` 96.68 -> 94.70 (run-to-run variation, no change in that file), `ui/window` 43.30 -> 41.82 (the new click handler, `ModeChanged` and highlight setup are covered by `window_spec` in integration, not by the unit run), new: `sources/tui_screen` 97.08, `tui_keys` 100, `usage` 96.67; `ui/status` 100 -> 100, `session` 98.87, `session_settings` 89.13, `sessions` 98.26, `sources/session_data` 95.24, `config` 99.66 unchanged. Other files unchanged.
  - `tui_screen.parse` over the largest fixture (`working_empty.txt`, 56 lines), Neovim 0.12.3, 1000 iterations: mean 0.018 ms (target < 1 ms).
  - `claude --version`: 2.1.329. `git status docs/backlog`: no change by the feature.

- **Manual script:** sent to the user (spec Verification, 14 steps, plus the 4 review questions); results go here.
- **Backlog (`backlog-keeper`, run batch):** the three out-of-scope issues were already registered; no new entry. Updated with a "Seen again" line: `docs/backlog/bugs/2026-11-17-session-spec-depends-on-caller-env.md`, `docs/backlog/bugs/2026-11-16-claude-stub-path-first-entry-integration.md` (fix idea: compare `vim.fn.resolve` of both sides), `docs/backlog/refactor/2026-11-17-em-dash-in-lua-comments.md` (scope gains `tests/unit/send_complete_event_spec.lua:7`).
- **Manual script results (user, 2026-11-20, Claude Code 2.1.329):**
  - Step 1: FAIL as reported. The statusline did not show model, effort and mode. The usage appeared only after a Shift+Tab to manual. Not reproduced in a headless `--clean` session with the repo plugin (layouts `tab` and `right`, `laststatus=2`). There the left side shows `Opus 5.5 · high · auto` from the first POST, and `Opus 5.5 · high · manual  5h 77% · 7d 75%` after a Shift+Tab. Waiting for the user's environment details (Neovim build, `laststatus`, local `statusline`, `sessions.active().data`, layout, config).
  - Step 3: `:Claudinho mode-next` works.
  - Step 1, cause found by the user: the run used `laststatus=3`. `render` takes `vim.o.columns` there, so the status filled the whole screen. Model, effort and mode sat at the far left, under the editor, and the usage at the far right, under the Claude window. User decisions (2026-11-20): (1) with `laststatus=3` the status occupies only the columns of the Claude window, and the rest of the line is blank; (2) the default `window.right.width` and `window.left.width` go from `0.30` to `0.40`. Done in this feature, before the release. Spec addendum by `specker`, then a new task before Task 15, then the gate and the review again. The manual script restarts from step 1.

### Task 12a - Status na faixa da janela com `laststatus=3` e largura padrão 0.40 (done)

- **Origin:** step 1 of the manual script (Task 15). User decisions of 2026-11-20. Spec addendum by `specker` (`## Addendum 2026-11-20`, facts F20 to F24). Plan revision by `planner` (rules 59 to 65).
- **Files:** `lua/claudinho/ui/status.lua` (`left_border`, `band`; `build` takes a fifth `band` argument; `render` uses the band only with `laststatus = 3`), `lua/claudinho/ui/window.lua` (`redraw_band`; a new `WinResized` autocmd in `ClaudinhoWindow`; `VimResized` redraws after `M.resize()`; both redraw only with `laststatus=3` and the focus in the Claude window), `lua/claudinho/config.lua` (`right.width` and `left.width` default to `0.40`), `lua/claudinho/diff.lua` (the fallback width is read from `config.defaults`). Tests: `tests/unit/ui/status_spec.lua`, `tests/unit/config_spec.lua`, `tests/unit/diff_split_width_spec.lua`, `tests/integration/status_click_spec.lua` (band cases for `right`, `left`, `float`, `float` with `winborder=single`, `bottom`), `tests/integration/criteria_status_spec.lua`, `tests/integration/window_spec.lua`, `tests/integration/diff_window_sizes_spec.lua`, `tests/helpers/tui_child.lua` (`Child:cell` reads `status.band` at `laststatus=3`). Approved scope: `tests/config_test.lua` (default asserts now 0.40; this file runs in `mise run test`) and `tests/integration/diff_window_choice_spec.lua` (`use_left` also sets `state.config.window.left.width`).
- **Decisions:**
  - Band text: pad spaces, `%<`, left side, fill, usage, tail spaces. It uses no `%=` and no grouped width: `%=` does nothing inside a group, and a width-capped group that holds click regions disappears (F23, F24).
  - A click on a blank cell of the global line takes terminal mode away (`t` to `nt`) and the plugin does not give it back, because only the regions do (expected).
  - `status_click_spec` uses one child per band layout and takes 24 to 25 s (limit 40 s).
- **Assumptions:** the unit specs simulate the `%<` cut, because the busted vim mock has no `nvim_eval_statusline`. The integration spec covers the real cut, read with `screenstring`.
- **Docs pending:** the Task 13 and Task 14 addenda: README pt/en (0.40 default, the `laststatus=3` band, narrow window at about 155 columns), CHANGELOG, ARCHITECTURE.
- **Checks:** the related unit specs and `tests/config_test.lua` pass. Integration with the runner env and the parent env vars removed: `status_click_spec` three runs, `criteria_status_spec`, `window_spec`, `diff_window_sizes_spec` and `diff_window_choice_spec` pass. luacheck and treefmt are clean. A grep of `tests/` found no other assert on the old 0.30 default.
- **Task 12a review (`code-reviewer`, verdict ship, no bugs). Standards notes fixed:**
  - `diff.lua`: a `side_key()` helper is now used by both `sized_side()` and `resolve_split_width_percentage`.
  - `diff_split_width_spec`: the left-default case stubs `config.defaults.window.left.width` to 0.45 and restores it.
  - `criteria_status_spec`: the `laststatus=3` narrow-window case runs in a child Neovim. It reads the redrawn global line with `screenstring` after `:vertical resize N` and a `columns` change, with no other trigger. This confirms that `redraw_band` redraws the global line. `window.lua` was unchanged.
  - Approved scope: in `fixtures/{netrw,nvim-tree,oil,mini-files}/lua/plugins/dev-claudinho.lua`, the commented `right`/`left` widths go from 0.30 to 0.40.
  - Docs (`docs-writer`): README pt/en (0.40 in the layout table and the config example; the band at `laststatus=3`; narrow window by window width, about 155 columns; Limitations), CHANGELOG (Changed: 0.40 default and the band), ARCHITECTURE ("Status band"). The README migration example keeps the user's old `0.30` value, and the upstream design snippet in ARCHITECTURE keeps `0.3`. Neither one is the plugin default.
- **Backlog, unrelated to this feature:** on 2026-11-21 the user reported that the Claude window stops being the outermost column when neo-tree opens on the same side. Registered as `docs/backlog/bugs/2026-11-21-claude-window-not-outermost-with-sidebar.md` (base-ui layout). By the user's decision it is fixed after this feature is released. This entry is the only change to `docs/backlog`, and it does not come from the feature.
- **Gate re-run after Task 12a (test-runner, full, parent env vars stripped):** `check` 0 warnings; `format` clean; `unit` (seed 12345) 2266 ok, 0 failures, 41 pending, 672 s; `integration` 43 files, 682 passed, 1 failed on both 0.12.3 and 0.12.0. The failure is `claude_stub_spec` "first PATH entry" and comes from the environment (symlinked path). Coverage total 91.08%: `ui/status` 99.56, `ui/window` 44.84, `config` 99.02, `diff` 99.67, `usage` 96.67, `tui_keys` 100, `sources/tui_screen` 97.08.
- **User decision (2026-11-21), changes the guard of Open question 3:** in practice the gray suggestion made the effort click unusable, because it comes back after any typed key is deleted. The main session measured it in a headless real session (Claude Code 2.1.330):
  - `hello world` typed, then Ctrl-U: the prompt clears, the suggestion comes back, and Claude shows "ctrl+y to paste deleted text".
  - `/effort` + Enter: the picker opens.
  - Esc, then Ctrl-Y: `hello world` comes back.
  - With two lines (`linha um\` + Enter + `linha dois`), Ctrl-U deletes only the last line, and a second Ctrl-U does not delete the first.

  Decision: when the prompt shows exactly one line, whether typed or gray, the effort and model actions (click, `select-effort`, `select-model`) send Ctrl-U and then the command; typed text stays recoverable with Ctrl-Y. With two or more lines they refuse, as today. Dialogs, busy screens and vim NORMAL stay refused. Spec addendum by `specker` and plan revision by `planner`, then a new task before Task 15.

- **Spec addendum 2026-11-21 (`specker`) and plan revision 2026-11-21 (`planner`, rules 66 to 76):**
  - Facts F26 to F37 were measured on 2.1.330.
  - The sequence is `\x05\x15` (Ctrl-E, then Ctrl-U) before the command. Ctrl-U alone deletes only from the cursor back to the start of the line. Ctrl-E does not accept the suggestion, does nothing on a blank prompt and keeps an earlier kill (F27, F28).
  - A long line that wraps on screen shows like a real multi-line input, so it refuses (F30).
  - New reply: `Claude %d: clear the prompt first (only a single line is cleared for you)`. `text_suggestions` is removed, and `terminal.prompt_suggestions` is unchanged.
  - Decisions taken by the main session on the specker's open questions, all following the user's intent:
    - (1) keep `\x05\x15`;
    - (2) `[Image #N]` refuses until manual step 4 measures it;
    - (3) a prompt of two or more blank rows refuses.
  - The specker passed vim mode to its measuring session only through `--settings`; `~/.claude/settings.json` still has `"editorMode": "normal"` (checked).

### Task 12b - Uma linha no prompt é apagada com Ctrl-E e Ctrl-U antes do esforço e do modelo (done)

- **Files:**
  - `lua/claudinho/sources/tui_screen.lua`: `rows`, `clearable`, `UNSAFE_MARKERS` (`[Image #N]`), and `TRANSIENT` gains `^paste again to expand`; `ready` returns `ok`, `clear`, `text` or `busy`.
  - `lua/claudinho/tui_keys.lua`: `CLEAR_LINE = "\5\21"`; `REPLIES` holds exactly `busy`, `text` (new wording) and `vim`; `ready` returns a third value `clear`; the effort and model sends prefix `CLEAR_LINE` in one `send_to_terminal`; it no longer calls `config.suggestions_off`; new debug log "guard: clear line".
  - `lua/claudinho/init.lua`: only the `open_with_model` doc comment changed.
  - `lua/claudinho/types.lua`: `ClaudinhoScreen` gains `rows` and `clearable`.
  - Tests and fixtures: `tests/unit/sources/tui_screen_spec.lua`, `tests/unit/tui_keys_spec.lua`, `tests/unit/init_spec.lua`, `tests/integration/criteria_status_spec.lua`, `tests/integration/status_click_spec.lua`, and `tests/bin/claude_tui.lua` (`VERSIONS` includes 2.1.330). Seven new screens in `tests/fixtures/tui/2.1.330/`: `hint_suggestion`, `wrapped_line`, `wrapped_after_ctrl_u`, `pasted_text`, `vim_insert_line`, `at_menu`, `working_line`.
- **Decisions:**
  - A screen with no `rows` field counts as 1 row for an empty prompt, so older hand-built screens keep working. `clearable` requires `prompt == "text"`, and an image marker anywhere in the row makes it not clearable.
  - `select-model` clears only at choice time, so a cancelled choice clears nothing.
  - The TUI stub matches `/effort\r` at the end of the bytes, so `\5\21/effort\r` opens the picker.
  - A unit test checks that no fixture has an em dash or `/home/`.
- **Docs pending:** the Task 13 addendum (README guard section, removal of the section 8 limits table, Limitations: Ctrl-Y returns the line only if nothing else was deleted afterwards) and the Task 14 addendum (CHANGELOG, ARCHITECTURE).
- **Manual:** steps 4, 5, 6 and 14. Check `[Image #N]` with Ctrl-Y in real use, and that the longest `config.models` value goes out in a single write (F37).
- **Checks:**
  - 440 unit successes across the touched and related specs.
  - luacheck and treefmt are clean.
  - `criteria_status_spec`: 20 passed.
  - `status_click_spec`: 38 passed, three runs of about 28 s each.
- **Task 12b review (`code-reviewer`, verdict ship). Fixed:**
  - (1) vim lag: `tui_screen` sets `vim_insert` when the footer shows `-- INSERT --`. With `vim_mode ~= nil`, the effort and model actions refuse with the `vim` reply unless the screen shows that marker, which covers the ~300 ms POST lag after an Esc. Users who hide the indicator get a refusal (the safe side). `mode_next` is not affected.
  - (2) `ready` returns `clear` only for exactly one row, either empty or clearable text. Hand-built screens with `rows` nil or 2 do not clear.
  - (3) The `tui_keys` module doc now says `mode_next` goes over any prompt.
  - (4) A single blank row (empty or only spaces) now also gets `\5\21` before the command; this has no effect, and the earlier kill is kept (F26, F28). Two or more rows, blank or not, refuse.
  - (5) New case: a mode line and `paste again to expand` in the same footer still read the mode.
- **Open from the review, for the manual script:**
  - A long single write of `\5\21/model <longest value>\r` may be taken as a paste (F37). Run step 6 with a typed line.
  - The input box at a low terminal height may scroll, so that only one row of a multi-line input shows. Check with a small `bottom` layout.
- **Checks:** 538 unit successes across the touched and related specs; luacheck and treefmt are clean; `criteria_status_spec` 20 passed; `status_click_spec` 38 passed in each of 2 runs.
- **Final gate budget:** the user chose a third full gate on 0.12.3 only. Integration on 0.12.0 is not re-run after Tasks 12a and 12b; it last ran after the review fixes.
- **Final gate after Tasks 12a and 12b (`test-runner`, full, 0.12.3 only by the user's choice, parent env vars stripped):**
  - `check`: 0 warnings in 228 files.
  - `unit` (seed 12345): 2365 ok, 0 failures, 41 pending, 704.9 s.
  - `integration` 0.12.3: 43 files, 692 passed, 1 failed. The failure is `claude_stub_spec` (environment, symlinked path).
  - `format-check` first failed on `docs/backlog/bugs/README.md` and this log, which were edited during the run. Treefmt changed neither file afterwards, and a re-run of `format-check` passed (327 files, 0 changed).
  - Coverage total 91.20%. Per file (%): `sources/tui_screen` 98.21, `tui_keys` 100, `init` 94.42, `ui/status` 99.56, `ui/window` 44.84 (integration-covered), `config` 99.02, `diff` 99.67, `usage` 96.67.
  - `tui_screen.parse` on the largest fixture: 0.0216 ms mean.
- **Backlog, not part of this feature:** on 2026-11-21 the user reported, in `bug.md`, that the user's own `statusLine` never runs in the plugin's tabs, because the `--settings` relay overrides it (base-ui, 0.2.0). It is registered as `docs/backlog/bugs/2026-11-21-user-statusline-never-runs.md`, with the accepted fix: the relay chains the original `statusLine`. The user decided to fix it after the 0.3.0 release. The conky side is the user's, outside this repo.

### Task 15 - Closing (done)

- **Manual script (user, 2026-11-22, Claude Code 2.1.330):** after Tasks 12a and 12b, the user ran the manual script again from step 1 (14 steps of the Verification section, with `laststatus=3`), plus the open checks of the Task 12b review (a long `/model` write with a typed line, a multi-line input in a low `bottom` layout, `[Image #N]` with Ctrl-Y), and reported all of them OK, plugin working, with no per-step notes.
- **Integration on 0.12.0:** last run after the review fixes, not re-run after Tasks 12a and 12b, by the user's choice (on-demand suite).
- **Backlog:** the feature added no backlog entry. The two entries of 2026-11-21 came from the user's reports (`claude-window-not-outermost-with-sidebar`, fixed in `1529795`, and `user-statusline-never-runs`, to fix after the 0.3.0 release).
- **Status:** plan and spec set to Implemented, Index updated. Next: Task 16 (release 0.3.0).

### Task 16 - Fechamento: release 0.3.0 (done)

- **Git (user authorization, 2026-11-22):** `604962e docs: close the status-interativo feature` on `develop`; `main` fast-forwarded to `develop`; `mise run release minor --dry-run` showed `0.3.0`; `mise run release minor` wrote `VERSION` 0.3.0, turned Unreleased into `## [0.3.0] - 2026-11-22`, committed `f552880 chore(release): 0.3.0` and created the annotated tag `v0.3.0`. Not pushed: the user runs `git push origin main v0.3.0`.
