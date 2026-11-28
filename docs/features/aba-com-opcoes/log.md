# Implementation log - aba-com-opcoes

<!-- Written by /implement only, append-only. One "Run" section per /implement run and one block per task, filled from the agents' YAML reports. The stack agents read this file before coding and follow the decisions recorded here; never re-decide something already logged without a scope request. -->

## Run 2026-11-27

Mode: no `--step` (pause only on blockers, scope requests, user tasks and questions). No commit until Task 12 (spec, Implementation order). Spec approved by the user on 2026-11-27.

### Task 1 - Linha de base de testes e cobertura (done)

- **Files:** none in the repo (`luacov.stats.out` and `luacov.report.out` rewritten, gitignored; the report was regenerated with `./.luarocks/bin/luacov` because `mise run test` does not run the reporter).
- **Decisions:**
  - Baseline on `HEAD` `1978a5b`, Neovim 0.12.3 from mise, `BUSTED_SEED=12345 CI=true`, run with `env -u CLAUDE_CODE_SSE_PORT -u CLAUDINHO_PORT -u CLAUDINHO_TOKEN`.
  - `check`: 0 warnings, 0 errors in 232 files. `format-check`: pass (390 files traversed, 0 changed).
  - `unit`: 2419 successes, 0 failures, 0 errors, 43 pending (integration specs), 720.5 s.
  - `integration` (0.12.3): 85 files, 755 passed, 0 failed, 0 errors. Plenary at the CI SHA `74b06c6c75e4eeb3108ec01852001636d85a932b`.
  - `claude --version`: 2.1.332 (Claude Code), the version the spec measured.
  - Coverage total 90.08% (8136 hit, 896 missed). Per file (%): commands 86.26, config 100, conflict 94.12, diff 99.67, diff_inline 87.16, health 98.92, init 94.42, integrations 65.18, lockfile 83.11, logger 89.47, mention_queue 98.10, notify 100, selection 94.28, server/client 97.28, server/frame 96.95, server/handshake 85.11, server/http 95.83, server/init 93.55, server/mock 66.94, server/tcp 96.68, server/utils 86.60, session 99.70, session_settings 96.08, sessions 98.83, sources/relay 39.29, sources/session_data 96.43, sources/tui_screen 98.21, terminal 100, terminal/paste_fix 97.37, tools/check_document_dirty 100, tools/close_all_diff_tabs 100, tools/close_tab 96.15, tools/get_current_selection 98.18, tools/get_diagnostics 97.56, tools/get_latest_selection 100, tools/get_open_editors 95.52, tools/get_workspace_folders 100, tools/init 90.48, tools/open_diff 100, tools/open_file 97.30, tools/save_document 100, tui_keys 100, ui/status 99.56, ui/tabbar 98.73, ui/window 40.05 (mostly covered by integration specs), usage 96.67, user_statusline 97.37, utils 95.74, visual_commands 55.82.

### Task 2 - Leitura e interpretação do `claude --help` (done)

- **Files:** `lua/claudinho/claude_help.lua` (new: `parse`, `get`, `prefetch`, `status`, `_reset`, `TIMEOUT_MS = 2000`), `lua/claudinho/types.lua` (`ClaudinhoCliOption`, `ClaudinhoCliHelp`, `ClaudinhoCliHelpStatus`), `tests/fixtures/claude_help/2.1.332.txt` (real `claude --help` of 2.1.332, 313 lines, 22339 bytes, 66 entries; the 3 em dashes replaced by `-`, which accounts for the 6 bytes less than M1), `tests/fixtures/claude_help/not_claude.txt`, `tests/bin/claude` (`--help` prints the fixture and exits 0), `tests/unit/claude_help_spec.lua` (new), `tests/unit/claude_stub_spec.lua` (new case).
- **Decisions:**
  - The cache key is the `terminal_cmd` string, or `claude` when it is nil or empty; the argv is `utils.parse_command(key)` plus `--help`.
  - `get()` and `prefetch()` share one `start(key)`; the `vim.system` `on_exit` goes through `vim.schedule` into an idempotent `finish`, and `get()` also calls `finish` after `:wait()`, so a late callback changes nothing.
  - Failure reasons (the exact text `status()` carries): `'<x>' is not executable` (an empty parsed command gives `'' is not executable`), `exited with code <n>`, `timed out after 2000 ms` (`vim.system` code 124), `no Claude options in the output`. Task 6 tells the missing-program case apart by matching `is not executable`.
  - `parse` ends an entry at a blank line, and ends the Options section only at a non-blank line with no leading space (rules 1 and 2 on the real fixture).
  - In the fixture, `--prompt-suggestions` has 8 choices (`true, false, 1, 0, yes, no, on, off`); only the trailing `preset:` is dropped.
  - `ClaudinhoCliHelpStatus` is declared in `types.lua` (section 0 lists only the other two for this task).
  - Each read logs through `logger.debug('new', ...)` (section 9); elapsed time uses `vim.uv.hrtime` with an `os.time` fallback (the busted vim mock has no `vim.uv`).
- **Assumptions:** `not_claude.txt` is a synthetic help text of a generic non-Claude program (the spec does not detail it).
- **Checks:** `claude_help_spec` + `claude_stub_spec` 28 successes, 0 failures; `check` 0 warnings; `format-check` pass (test-runner, scope task).
- **Approved scope:** none. **Migrations / env vars:** none. **Docs pending:** none.

### Task 7 - `:checkhealth` com a leitura do `--help` (done)

- **Files:** `lua/claudinho/health.lua` (new `check_help(cmd)` called at the end of `check_cli`), `tests/unit/health_spec.lua` (stub of `claudinho.claude_help` in setup/teardown, 4 new cases).
- **Decisions:**
  - The command string as configured (`terminal_cmd`, or `claude`) is both the cache key for `claude_help.get`/`status` and the `<cmd>` in `'<cmd> --help'`.
  - A successful read gives `ok` "Options for :Claudinho new: <count> read from '<cmd> --help'"; a failed one gives `warn` "Could not read the options of '<cmd> --help': <reason>" with the advice of section 7.
  - When the program is missing, the existing "Claude CLI not found" error returns early and the `--help` line is not shown.
- **Checks:** `health_spec` 22 successes, 0 failures; `check` 0 warnings; `format-check` pass (test-runner, scope task, together with Task 3).
- **Approved scope:** none. **Migrations / env vars:** none.
- **Docs pending:** README / README.en.md `:checkhealth` description: the ok line and the warn line (Task 9).

### Task 3 - Validação, deduplicação, remoção e completion das opções (done)

- **Files:** `lua/claudinho/new_args.lua` (new, pure: `validate`, `strip`, `start_mode`, `mode_warning`, `complete`, `RESERVED` with `--bare`, `EXTRA_VALUES`, `FALLBACK`), `tests/unit/new_args_spec.lua` (new, 71 cases over the 2.1.332 fixture and the reduced mode).
- **Decisions:**
  - Signatures: `validate(words, help) -> args | nil, message` (message without the `[Claudinho] new: ` prefix); `strip(argv, args, help) -> new list`; `start_mode(args) -> string|nil`; `mode_warning(n, args) -> string|nil`; `complete(arg_lead, previous_words, help, models) -> string[]`.
  - `complete` returns values already filtered by the prefix of `arg_lead`; the `--model=`/`--effort=`/`--permission-mode=` forms come back with the prefix. `commands.lua` (Task 6) only passes the arguments through.
  - Reserved message: `<name> can't be used with new (<reason>)`, with `<name>` as typed before `=`. An alias of a reserved option is refused through the reserved name in its help entry.
  - Without `help`, the three `FALLBACK` names plus `--dangerously-skip-permissions` form the reduced table used by `validate`, `strip` and `complete`. `validate` calls no Neovim API; `complete` only receives the `models` list.
  - `strip` with `help = nil` removes only `--model`, `--effort`, `--permission-mode` and `--dangerously-skip-permissions`; a list option with `=` removes only its own word.
  - Reduced mode (`help = nil`) checks no value of `--model`, `--effort` or `--permission-mode`; only the missing-argument check applies (user decision 2026-11-27, same as `--effort`, rule 15: the `claude` decides). The completion still offers the `FALLBACK` values.
  - Values of a list option are each checked against its choices when it has any (none do in 2.1.332).
- **Assumptions:** `complete` hides options already on the line only for `--model`, `--effort` and `--permission-mode` (for example `--verbose` stays offered), since section 6 only mentions those three.
- **Approved scope:** user decision on the reduced `--permission-mode` (above); no path outside the task's Files.
- **Checks:** `new_args_spec` 71 successes, 0 failures; `check` 0 warnings; `format-check` pass (test-runner, scope task).
- **Migrations / env vars:** none. **Docs pending:** none.

### Task 4 - Sessão: argv com opções de abertura e vigia da partida (done)

- **Files:** `lua/claudinho/session.lua` (`new` takes `opts.open_args` and `opts.help`, `base_argv` through `new_args.strip`; `start(session, extra, opts)` builds the argv of 3.1; start watch with `on_stdout`, `nvim_buf_attach` and the three ready signals; `handle_exit` reports `on_start_failed` instead of `on_exit` while the watch exists; `restart` passes origin `tab-restart`; `M.output_tail` and `M.WATCH_BYTES` exported), `lua/claudinho/types.lua` (new `ClaudinhoStartWatch`; `ClaudinhoSession` fields `open_args`, `base_argv`, `previous_active`, `watch`), `tests/unit/session_spec.lua` (`on_start_failed` in the sessions fake; blocks for opening options and `output_tail` with the M9, M11, M12 raw literals).
- **Decisions:**
  - A session without `open_args` creates no watch, no `on_stdout` and no `nvim_buf_attach`; its argv comes from `parse_command(base_cmd)`, and a test asserts its `job_opts` keys are exactly `cwd, env, on_exit, term`.
  - `report` tolerates a missing handler: until Task 5 adds `sessions.on_start_failed`, a start that fails before ready leaves the tab `[exited]` with no message.
  - Ready signals: the scheduled `on_post` callback (any kind, before `apply_post`), the scheduled `on_open` callback (after the closing check), and a scheduled screen read with `prompt ~= nil`. All go through one `watch_ready(session, signal)`, which logs `Claude <n> ready (<signal>) after <ms> ms` at debug.
  - The `on_lines` listener detaches (returns true) when `session.watch ~= watch`, not by comparing `session.buf` (set only at the end of `start`). Every path that ends the watch (ready, exit, close, undo) clears `session.watch`.
  - `close` and the undo of a failed start also clear `session.watch`.
  - `WATCH_BYTES = 8192` is exported; the oldest bytes are dropped past it.
  - `output_tail(nil | "")` returns nil.
  - `previous_active` is only declared in types; `session.new` does not set it (Task 5, `sessions.lua`).
  - `restart` does not read `--help` (the test stubs `claude_help.get` to raise).
  - Elapsed time uses `vim.uv` with `vim.loop` / `os.time` fallback (debug log only).
- **Assumptions:** none.
- **Checks:** `session_spec` 129 successes, 0 failures; `sessions_spec`, `commands_spec`, `new_args_spec`, `claude_help_spec` pass; `check` 0 warnings; `format-check` pass (test-runner, scope task).
- **Approved scope:** none. **Migrations / env vars:** none. **Docs pending:** none.
- **Manual check:** real `on_stdout` with `term = true` and `nvim_buf_attach` `on_lines` on a terminal buffer (M16); Task 8 covers it in integration.

### Task 5 - Registro: aba com opções, avisos e desfazer (done)

- **Files:** `lua/claudinho/sessions.lua` (`new(extra, opts)` passes `open_args` and `help` to `session.new` and sets `previous_active`; mode warning after the window shows; `restart` repeats the warning before the no-session reply; new `M.on_start_failed`; `close(n, { prefer })`), `tests/unit/sessions_spec.lua` (blocks for new with options, the warnings, restart warnings, `on_start_failed` from both origins, close with prefer).
- **Decisions:**
  - `previous_active` is set after a successful start, just before `set_active`, from `M.state.active` (nil for the first tab).
  - The mode warning comes from `s.open_args` through `new_args.mode_warning`; a tab without options never warns, in `new` or in `restart`.
  - `on_start_failed` does nothing for a session that is not registered (owns check).
  - Message: `[Claudinho] <origin>: claude did not start: <tail>`, or `exited with code <code>` when the tail is nil or empty.
  - Origin `new`: `M.close(n, { prefer = previous_active })` first, then `notify.error`. Origin `tab-restart`: removes the `by_server` entries, redraws, `notify.error`, and leaves the tab `[exited]`.
  - `close`: `prefer` replaces the neighbour only when it is a number, is not `n`, and the tab exists; it matters only when `n` is the active tab.
- **Assumptions:** none.
- **Checks:** `sessions_spec` 107 successes; with `session_spec`, `commands_spec` and every unit spec that requires `claudinho.sessions`, 697 tests, 0 failures; `check` 0 warnings in 236 files; `format-check` pass (test-runner, scope task).
- **Approved scope:** none. **Migrations / env vars:** none. **Docs pending:** none.

### Task 6 - Subcomando `new` com opções e completion (done)

- **Files:** `lua/claudinho/commands.lua` (`handlers.new` with options: `utils.parse_command`, `claude_help.get`, `new_args.validate`, `sessions.new(nil, { open_args, help })`; once-only warning for an unreadable `--help`; `new` completion delegated to `new_args.complete`; `prefetch` in `complete`), `tests/unit/commands_spec.lua` (stubs for `claude_help`/`config`, help parsed from the 2.1.332 fixture, new cases for `new` and its completion), `tests/unit/add_command_spec.lua` (approved scope, see below).
- **Decisions:**
  - `terminal_cmd()` in `commands.lua` is `config.current().terminal_cmd` or `claude`; it is both the `claude_help` key and the `<cmd>` of the warning.
  - `new` without options, or with only spaces after `new`, calls `sessions.new()` without reading `--help`.
  - A validation error goes through `notify.error` as `[Claudinho] new: <err>`, so it shows with `notify = false`.
  - The unreadable-`--help` warning is `notify.info(msg, { once = true })`: silent with `notify = false` (section 8, informative class). A reason containing `is not executable` (missing program) gives no warning; validation then runs with `help = nil`.
  - `prefetch` runs on every `complete` call (idempotent per key; spec 2.3: the first completion, in any position).
  - The previous words of the completion are the text after `new`, minus the word under the cursor, through `utils.parse_command`, so quoted words stay whole.
- **Assumptions:** none.
- **Approved scope:** `tests/unit/add_command_spec.lua` (user, 2026-11-27): its fake `claudinho.config` lacked `current()`, which `commands.complete` now calls for the prefetch; added `current` and a no-op fake `claudinho.claude_help` (`prefetch`, `get`). Production code unchanged.
- **Fix rounds:** 1 (`quality-fixer`: `add_command_spec.lua:196` runtime error `attempt to call field 'current'`).
- **Checks:** 411 tests over `commands_spec`, `add_command_spec` and the other specs that require `claudinho.commands`, plus `new_args_spec`, `claude_help_spec`, `sessions_spec`: 0 failures; `check` 0 warnings in 236 files; `format-check` pass (test-runner, scope task).
- **Migrations / env vars:** none.
- **Docs pending:** README.md / README.en.md: `:Claudinho new [options]` usage, its errors and its completion (Task 9).

### Task 8 - Stub de TUI e critérios de integração (done)

- **Files:** `tests/bin/claude_tui.lua` (`--help` prints the 2.1.332 fixture or `CLAUDINHO_TUI_HELP` and exits 0; argv recorded in `<dir>/<port>.argv`; `CLAUDINHO_TUI_EXIT`/`CLAUDINHO_TUI_EXIT_TEXT` exit at start, before raw mode or drawing; script target `{ "exit": <code> }`; header comment updated), `tests/helpers/tui_stub.lua` (new `argv(dir, port)` and `ports(dir)`), `tests/integration/new_options_spec.lua` (new, 18 cases of the Testing section).
- **Decisions:**
  - argv file format: NUL-terminated words (values with spaces or newlines survive), read through `tui_stub.argv(dir, port)`; `ports(dir)` finds a stub whose tab is already gone.
  - The exit text is written with a plain LF; the pty turns it into CR LF, as for the real `claude` (M9 shows `\r\n`).
  - Specs that make a stub quit or exit through the script send bytes only after the stub drew its prompt (`tui_screen` prompt ~= nil); before that its tty is not raw and ICRNL turns Enter into LF.
  - To make a later start exit, the spec mutates `require('claudinho.config').current().env` in place (`session.new` takes `config.current()`).
  - `tab-restart` only accepts an exited tab, so the restart cases first quit the stub with a script (`bye\r` -> `{ exit = 0 }`).
- **Assumptions:** none.
- **Checks:** `new_options_spec` 18/18 (4 runs, no flake); `criteria_status_spec` 20/20 (the only other integration file using the TUI stub); `claude_stub_spec` 3/3; `check` 0 warnings in 237 files; `format-check` pass (340 files) (test-runner, scope task).
- **Approved scope:** none. **Migrations:** none. **Env vars:** `CLAUDINHO_TUI_HELP`, `CLAUDINHO_TUI_EXIT`, `CLAUDINHO_TUI_EXIT_TEXT` (test stub only, documented in its header).
- **Docs pending:** none.
- **Finding for review:** `session.lua` `plain_lines` treats a lone CR as "return to line start", so `output_tail("hello world\r\r\n")` gives nil (a CR LF writer under a cooked pty). The measured `claude` cases (M9, M11, M12) are fine. Code of this feature (Task 4): fixed in the review round, not sent to the backlog.

### Review - code-reviewer and security-reviewer (done)

- **Verdicts:** code-reviewer "fix first" (4 minor bugs, 2 questions); security-reviewer "safe" (no finding; 3 unverified points).
- **User decisions (2026-11-27), recorded in the spec's Addendum 2026-11-27 by `specker`:**
  - `new_args.strip`: a `list` option in the `=` form also takes the following words up to the first that starts with `-` (same as `validate` and `claude`).
  - Reduced validation: a single-dash word whose name before `=` is longer than 2 characters (`-cp`, `-r<id>`, `-nname`) is refused as unknown, as with help; reserved options are always protected.
  - Unreadable `--help` info and `:checkhealth` warn advice: `:Claudinho new checks only the reserved options and that --model, --effort and --permission-mode have a value` (the health advice keeps `; Claude checks the rest`).
  - `previous_active` holds the previous session, not its number; `on_start_failed` of origin `new` prefers its current number only while it is still registered, otherwise close falls to the neighbour.
- **Fixes (one lua agent, one round):**
  - `session.lua` `plain_lines`: lazy CR (CR LF, including CR CR LF, ends a line; a lone CR resets the line only when printable text follows; escapes do not count).
  - `session.lua` `output_tail`: the 300 limit counts characters and never splits a UTF-8 sequence.
  - `session.lua` logging (section 9): `logger.debug('new', ...)` of the final argv (`vim.inspect`, includes `open_args`) when `open_args ~= nil`, `exited before ready with code <n>` in the watch branch of `handle_exit`, and the ready line moved to component `new`. No separate "validated options" line in `commands.lua` (the argv line carries them). Nothing goes to disk.
  - `tests/integration/new_options_spec.lua`: the trust-dialog test waits for "Yes, I trust this folder" in the buffer before sending Enter.
  - `new_args.lua`, `commands.lua`, `health.lua`, `sessions.lua`, `types.lua` (`previous_active: ClaudinhoSession|nil`) for the decisions above; the old `strip` test (`--add-dir=a b` -> `claude b`) and the `previous_active` assertion in `sessions_spec` were updated to the new behaviour.
- **Unverified security points (not changed):** whether `claude --help` loads project settings or hooks before printing (the completion now runs `<terminal_cmd> --help` from the current folder; commander prints help before any action runs, as far as known); C1 8-bit controls are left in the tail, shown through `vim.notify`, which does not interpret them.
- **Checks:** 527 unit tests over `session`, `sessions`, `new_args`, `commands`, `health`, `claude_help`, `add_command`, `init`, `keymaps` specs, 0 failures; integration `new_options_spec` 18/18, `criteria_status_spec` 20/20, `session_spec` 11/11; `check` 0 warnings; `format-check` pass (test-runner, scope task). No second review round (no blocker was fixed).

### Task 9 - README.md e README.en.md (done)

- **Files:** `README.md` (new `### Abas com opções (new [opções])` section; `new` and `tab-restart` rows, notification classes and the health check paragraph updated), `README.en.md` (same sections in English, `### Tabs with options (new [options])`).
- **Decisions:** the reduced validation is documented as the spec's Addendum 2026-11-27 states it. treefmt widened the command tables.
- **Approved scope:** none.

### Task 10 - CHANGELOG, ARCHITECTURE, CLAUDE.md e adendo da base-ui (done)

- **Files:** `CHANGELOG.md` (`## [Unreleased]`: Added and Changed), `ARCHITECTURE.md` (three bullets in `## Claudinho: sessions per tab`: `claude_help.lua`, `new_args.lua`, the start watch with ready signals, `on_start_failed` and the undo with `previous_active`), `CLAUDE.md` (`## Structure` only: `claude_help.lua`, `new_args.lua`, `tests/fixtures/claude_help/`, and the TUI stub's `CLAUDINHO_TUI_HELP`, `CLAUDINHO_TUI_EXIT`, `CLAUDINHO_TUI_EXIT_TEXT` and `<dir>/<port>.argv`; `## Test suites` and `## Workflow` unchanged), `docs/features/base-ui/plan.md` (header line and `## Addendum 2026-11-27: regras mudadas pela aba-com-opcoes`, rules 4, 41, 64 and 68, before and after; it updates the 2026-11-19 addendum written while the plan was Draft), `docs/features/README.md` (base-ui row Updated 2026-11-27).
- **Approved scope (user, 2026-11-27):** `ARCHITECTURE.md` and `CLAUDE.md ## Structure` for `docs-writer` (outside its write scope); the base-ui plan addendum written by `planner`.

### Task 11 - Verificação final e medição (partial: the user's manual run-through is pending)

- **Files:** `tests/unit/provenance_spec.lua` (approved scope, user 2026-11-28: `claude_help.lua` and `new_args.lua` added to `new_modules`; the new-module loop only asserts the first line has no `Origin: coder/claudecode.nvim`, and both satisfy it).
- **Final gate** (`BUSTED_SEED=12345 CI=true`, `env -u CLAUDE_CODE_SSE_PORT -u CLAUDINHO_PORT -u CLAUDINHO_TOKEN`):
  - `mise run all`: format pass (0 changed), check 0 warnings in 237 files, unit 2597 successes, 1 failure, 0 errors, 44 pending, 711.1 s. The one failure: `tests/unit/provenance_spec.lua:117` (2 unknown modules: the two new ones), real, not flaky. Fixed in one `quality-fixer` round; re-check: `provenance_spec` 54 successes, `check` 0 warnings, `format-check` pass. The full unit run was not repeated after this test-list-only fix.
  - `integration` 0.12.3: 46 files, 773 passed, 0 failed, 0 errors. 0.12.0: 46 files, 773 passed, 0 failed, 0 errors. Plenary at the CI SHA `74b06c6c75e4eeb3108ec01852001636d85a932b`.
  - Correction to Task 1: the baseline "85 files" for integration is the runner's aggregate count, not the file count; the runner executes 46 spec files (45 before `new_options_spec`).
- **Before / after** (against Task 1, `HEAD` `1978a5b`):

| Item                   | Task 1                | Now                                | Difference                                                                               |
| ---------------------- | --------------------- | ---------------------------------- | ---------------------------------------------------------------------------------------- |
| check                  | 0 warnings, 232 files | 0 warnings, 237 files              | +5 files (2 modules, 2 unit specs, 1 integration spec)                                   |
| unit successes         | 2419                  | 2597 (+1 after the provenance fix) | +178 new or changed cases in the touched specs                                           |
| unit failures / errors | 0 / 0                 | 0 / 0 after the fix                | none                                                                                     |
| unit pending           | 43                    | 44                                 | +1: `new_options_spec` is pending under busted (needs a real Neovim)                     |
| unit time              | 720.5 s               | 711.1 s                            | -9.4 s (noise)                                                                           |
| integration 0.12.3     | 755 passed            | 773 passed                         | +18: `new_options_spec`                                                                  |
| integration 0.12.0     | not measured          | 773 passed                         | new measurement                                                                          |
| coverage total         | 90.08% (8136 / 896)   | 90.17% (8867 / 967)                | +0.09: the two new modules are well covered                                              |
| `commands`             | 86.26                 | 86.98                              | +0.72: new `new` and completion cases                                                    |
| `health`               | 98.92                 | 100.00                             | +1.08: `check_help` cases                                                                |
| `session`              | 99.70                 | 99.35                              | -0.35: new watch code; a few defensive branches (watch already gone) not reached in unit |
| `sessions`             | 98.83                 | 98.92                              | +0.09                                                                                    |
| `claude_help` (new)    | -                     | 96.18                              |                                                                                          |
| `new_args` (new)       | -                     | 99.64                              |                                                                                          |

All other files are identical to Task 1. The luacov report also lists `claude_help.lua` a second time, at 61.15% (96 lines); the absolute-path row is the one used (sent to the backlog).

- **Timings** (headless nvim 0.12.3): `claude_help.parse` over the 2.1.332 fixture 1.339 ms average over 100 runs (target under 5 ms, met); one real `claude --help` read through `claude_help.get('claude')` 156 ms (143 ms on a first run), state ok, 66 options.
- **`claude --version`:** 2.1.332, the version of the spec and the fixture; no extra measurement needed.
- **Criteria commands:** no shell on the new path (`vim.system` in `claude_help.lua` and `jobstart` in `session.lua` both take an argv list); no disk write in `claude_help.lua` or `new_args.lua`; no em dash in the files of this feature (one pre-existing in `tests/unit/send_complete_event_spec.lua:7`, untouched, sent to the backlog).
- **Pending:** the manual run-through (spec, Verification, steps 1 to 14), done by the user; its results go in this block's follow-up. `git status docs/backlog` will show the entries of this run (out-of-scope, pre-existing).
- **Follow-up 2026-11-28:** the user authorized the commit and the release without reporting the results of the manual run-through (spec, Verification, steps 1 to 14); no step result is recorded here. Task 11 is closed on the automated gate and measurements above.

### Task 12 - Release 0.4.0

- Feature work committed on `develop` (`0d3b62b`, user authorization 2026-11-28), `main` fast-forwarded to it; plan and spec set to `Implemented` and the Index updated in the same closing commit; then `mise run release minor` (0.4.0, tag `v0.4.0`). No push: left to the user.
