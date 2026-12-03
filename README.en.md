Versão em português: README.md

# Claudinho

Claudinho (`claudinho.nvim`) connects Neovim to Claude Code through a local WebSocket server that speaks the MCP protocol of Anthropic's official IDE extensions. Written in pure Lua, with no dependencies.

It is a hard fork of [claudecode.nvim](https://github.com/coder/claudecode.nvim), taken from commit [`d123707`](https://github.com/coder/claudecode.nvim/commit/d1237072eb7c55f97b2d3c44b7971546edad0238). The git history restarts here; credit to the original project lives in this link and in `LICENSE`.

Claude runs in Neovim's terminal, in a single window with tabs: each tab is a `claude` session with its own server and its own lock file. Everything is done with the `:Claudinho <subcommand>` command.

## Requirements

- Neovim >= 0.12
- The `claude` CLI ([Claude Code](https://docs.anthropic.com/en/docs/claude-code)) installed and on your `PATH`

## Installation

With the `vim.pack` of Neovim 0.12:

```lua
vim.pack.add({ "https://github.com/pedrohrb7/claudinho.nvim" })

require("claudinho").setup({})
```

`setup()` starts nothing: no server and no lock file exist until you open a tab. If claudecode.nvim is installed, both plugins run, but removing it is recommended (see [Coming from claudecode.nvim](#coming-from-claudecodenvim)).

To check the install, run `:checkhealth claudinho`.

## Quick start

1. `:Claudinho` opens the Claude window and creates tab 1. With the window visible, the same command hides it (it is `toggle`). Hiding never ends the session.
2. `:Claudinho new` opens another tab, `:Claudinho tab 2` goes to tab 2 and `:Claudinho tab-close` ends the active tab.
3. In visual mode, `:Claudinho send` sends the selection to Claude. In a file tree (netrw, nvim-tree, neo-tree, oil.nvim, mini.files), `:Claudinho tree-add` adds the file under the cursor. `:Claudinho add %` adds the current buffer.
4. When Claude proposes an edit, the diff opens in Neovim. `:Claudinho diff-accept` accepts it and `:Claudinho diff-deny` rejects it.

The plugin defines no keymaps by default. There is an optional preset (see [Keymaps](#keymaps)); to map just one, for example sending the selection:

```lua
vim.keymap.set("x", "<leader>as", ":Claudinho send<cr>", { desc = "Send to Claude" })
```

With lazy.nvim, the same mapping goes in `keys`, with `mode = "x"`:

```lua
{ "<leader>as", ":Claudinho send<cr>", mode = "x", desc = "Send to Claude" }
```

## Commands

`:Claudinho` with no subcommand is the same as `:Claudinho toggle`. The command completes the subcommands, the tab numbers (for `tab`, `tab-close` and `tab-restart`) and files (for `add`). An unknown subcommand shows an error with the list of valid ones.

| Subcommand                 | What it does                                                                                                                                                                                                  |
| -------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `toggle`                   | Hides the window if it is visible; otherwise shows it. With no tabs, creates tab 1                                                                                                                            |
| `open`                     | Shows the window and focuses the terminal (already visible: only focuses). With no tabs, creates tab 1                                                                                                        |
| `hide`                     | Hides the window. The session keeps running                                                                                                                                                                   |
| `focus`                    | Shows and focuses the window; with it focused, hides it. With no tabs, creates tab 1                                                                                                                          |
| `new [options]`            | Creates a new tab, with the lowest free number, in Neovim's current directory (`:pwd`). With `claude` options, the tab opens with them (see [Tabs with options](#tabs-with-options-new-options))              |
| `tab <n>`                  | Activates tab `n` and shows the window                                                                                                                                                                        |
| `tab-next`, `tab-prev`     | Activate the next or the previous tab (they wrap around)                                                                                                                                                      |
| `tab-close [n]`            | Ends tab `n`, or the active one without a number: rejects its diffs, ends the process and removes the lock file. Asks no confirmation                                                                         |
| `tab-restart <n>`          | Reopens Claude in an ended tab, with the same number and in the same directory, resuming the conversation (`--resume`) when it is known, and reapplying the options of `new`. On a running tab, it only warns |
| `kill-all`                 | Ends every tab, rejects every diff and closes the window. Asks no confirmation                                                                                                                                |
| `send`                     | Sends the visual selection (or the files selected in the tree) as an @-mention to the active tab                                                                                                              |
| `add {file} [start] [end]` | Adds a file (and, optionally, a line range) to the context of the active tab                                                                                                                                  |
| `tree-add`                 | Adds the file (or the selected files) of the tree to the context                                                                                                                                              |
| `send-text {text}`         | Types the text in the terminal of the active tab and submits it. `:Claudinho! send-text {text}` or `send-text! {text}` only inserts it, without submitting                                                    |
| `diff-accept`, `diff-deny` | Accept or reject the diff of the current window                                                                                                                                                               |
| `close-all-diffs`          | Closes the diffs Claudinho itself opened, in every tab; requests waiting for a tab to be activated are rejected                                                                                               |
| `select-model`             | Picks a model (the `models` list). With a running tab, sends `/model <value>` to it, after the [guard](#the-key-guard); with no tabs, creates tab 1 with `claude --model <value>`                             |
| `select-effort`            | Sends `/effort` to the active tab, after the [guard](#the-key-guard), shows the window, focuses the terminal and leaves Claude's effort picker open. With no tabs, it only replies                            |
| `mode-next`                | Sends Shift+Tab to the active tab, after the [guard](#the-key-guard): Claude moves to the next permission mode. It neither shows nor focuses the window. With no tabs, it only replies                        |

`send`, `add` and `tree-add` with no tab create tab 1 and deliver the @-mention once it connects. With the active tab ended, they reply `Claude <n> has exited; run :Claudinho tab-restart <n>` and send nothing. Sends go to the active tab only: the other tabs receive nothing from the editor.

### Tabs with options (`new [options]`)

`:Claudinho new` with nothing after it opens the usual tab. With `claude` options, the tab opens with them, and only that tab:

```vim
:Claudinho new --model sonnet --effort medium --permission-mode plan
```

- **Accepted forms.** The value follows a space or `=` (`--model sonnet`, `--model=sonnet`). Quotes, backslash and a leading `~` work as in `terminal_cmd`: `--append-system-prompt "be brief"`. No shell is used. A short name (`-n`) is valid only on its own: `-nname` and `-xy` are refused. A value that starts with `-` passes only with `=` (`--model=-x`); after a space, the word is read as another option and the value counts as missing.
- **Repeated option.** For a single-value option the last one wins (`--model sonnet --model opus` opens with `opus`). `--permission-mode` and `--dangerously-skip-permissions` count as the same option. Options that take several values (like `--add-dir`) are all kept.
- **Beats `terminal_cmd`.** An option of `new` beats the same option in `terminal_cmd`, on that tab only: `terminal_cmd` does not change and the other tabs stay as they are. The options of `terminal_cmd` that `new` does not repeat apply as usual.
- **Validation.** The plugin reads `<terminal_cmd> --help` once per Neovim session (2 s at most) and checks the names, the missing value and the choices of each option. An unknown option, a stray word or a value outside the choices gives an error (always shown), for example `[Claudinho] new: unknown option '--foo'`, and no tab is created.
- **Reserved.** These are always refused, with the reason in the message (`[Claudinho] new: --resume can't be used with new (...)`):

| Options                                                                                           | Reason                                                          |
| ------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| `--settings`                                                                                      | The plugin passes the tab's own settings file                   |
| `--ide`                                                                                           | The tab already connects to its own Neovim server               |
| `-r`, `--resume`, `-c`, `--continue`, `--fork-session`, `--from-pr`, `--teleport`, `--session-id` | `new` always starts a new conversation; tab-restart resumes one |
| `-p`, `--print`                                                                                   | It answers and exits without opening the Claude TUI             |
| `--bg`, `--background`, `--desktop`, `--cloud`, `--environment`, `--tmux`                         | The session would run outside the tab's terminal                |
| `-h`, `--help`, `-v`, `--version`                                                                 | They print and exit                                             |
| `--bare`                                                                                          | Claude does not connect to Neovim in bare mode                  |

- **Completion.** After `new`, `<Tab>` offers `--model`, `--effort` and `--permission-mode` (the ones not yet on the line), then the other options from `--help`, without the reserved ones. After one of those three (or `--model=`, `--effort=`, `--permission-mode=`), it offers the values: the `value` of each entry in the `models` config, the effort levels and the permission modes from `--help`. After another option that takes a value, it offers nothing. The first completion of the command already starts reading `--help` in the background.
- **Unreadable `--help`.** Without `--help` (a program that is not Claude, an error, or more than 2 s), validation is reduced: the reserved options are still refused, a single-dash word with more than 2 letters before the `=` (`-cp`, `-r<id>`) is refused as an unknown option, and `--model`, `--effort` and `--permission-mode` need a value. No value is checked (`--permission-mode foo` passes) and the rest goes through as typed: `claude` decides. The completion offers only those three and their values. Once per Neovim session, with `notify = true`, this notice shows: `[Claudinho] Could not read the options of '<cmd> --help' (<reason>): :Claudinho new checks only the reserved options and that --model, --effort and --permission-mode have a value`. With a missing program there is no notice: the start shows the usual error.
- **An option only `claude` refuses.** If `claude` exits before it is ready (for example `:Claudinho new --autocompact 5`, which the plugin lets through and `claude` refuses), the tab is undone, the tab that was active before becomes active again, and an error shows, always, with its message: `[Claudinho] new: claude did not start: <message>`. If it exits without saying anything, the message is `exited with code <n>`. Leaving at the folder trust dialog or the `bypassPermissions` dialog counts too. There is no timeout: a tab that never gives a ready signal stays as it is until `claude` exits.
- **Mode warnings.** A tab that opens in `bypassPermissions` (by `--permission-mode bypassPermissions` or `--dangerously-skip-permissions`) or in `dontAsk` always shows (even with `notify = false`) `Claude <n> started in bypassPermissions mode: every tool runs without asking` or `Claude <n> started in dontAsk mode: every tool that would ask is denied`. The warning repeats at each `tab-restart` of that tab.
- **`tab-restart`.** A tab opened with options keeps them (in memory only) and `tab-restart` reapplies them, together with `--resume`, without reading `--help` again. They win over what was changed inside the TUI: a model picked with `/model` or a mode switched with Shift+Tab go back to the value of the options. If `claude` exits before it is ready on a `tab-restart`, the tab stays `[exited]` with its options kept, and `[Claudinho] tab-restart: claude did not start: ...` shows.
- **`--safe-mode`.** It is accepted: the tab opens and connects to its own server (`/ide` shows the Neovim), but `claude` turns off the statusline and the hooks, so the status is partial: no model or effort, and the mode read from the TUI footer, as with `disableAllHooks`.

The other ways to open a tab (`toggle`, `open`, `focus`, `select-model` with no tabs, the `+` of the tab bar and the preset) pass no options.

## Tabs, winbar and statusline

The Claude window shows the terminal of the active tab. Switching tabs only changes what the window shows: the tab that leaves keeps running, connected to its own server.

The winbar of the window is the tab bar, in every layout: `<n> <title>` for each tab, separated by `│`, and a `+` at the end.

- The title is what Claude gives the terminal, without the status symbol at the start (`✳`, spinners). An empty or generic title (`claude`, `Claude Code`, the configured command) becomes `Claude <n>`. Past `window.tab_title_max` columns, the title is cut with `…`.
- A left click on a tab activates it; a click on `+` opens a new tab. With no room for all tabs, the bar shows the active tab, the `+` and the neighbours that fit, with `‹` and `›` for what is left out. The number and the marks are never cut.
- `● diff`: the tab has a diff waiting for activation. A diff requested by a background tab does not open; it opens, in arrival order, when you activate the tab.
- `[exited]`: the process of the tab ended. The tab stays in the bar with its final output visible, and no tab closes by itself. Use `:Claudinho tab-restart <n>` to reopen it or `:Claudinho tab-close <n>` to remove it.
- Highlight groups (they only set defaults, so you can override them): `ClaudinhoTabActive` (links to `TabLineSel`), `ClaudinhoTab` (`TabLine`), `ClaudinhoTabMark` (`WarningMsg`), `ClaudinhoTabExited` (`Comment`), `ClaudinhoTabNew` (`TabLine`) and `ClaudinhoTabFill` (`TabLineFill`).

The statusline of the window shows the status of the active tab, drawn by Neovim: the model with its version, the effort and the mode, separated by `·` (for example `Opus 5.5 · high · plan`), and, at the right end, the context of the active tab (see [Context](#context)) and the usage limits of the account (see [Usage limits](#usage-limits)). An item with no data is left out; with no data at all, the statusline is empty. The Claude TUI does not repeat the status. The three items on the left react to clicks (see [Clicks](#clicks-on-the-statusline)).

| Item   | Where it comes from                                                                                                                                                                                                                                                                                                                                |
| ------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Model  | The model name Claude reports; the version, when missing from the name, comes from the id (`claude-opus-5-5` becomes `Opus 5.5`)                                                                                                                                                                                                                   |
| Effort | The `effort.level` Claude reports (`low`, `medium`, `high`, `xhigh`, `max`), as it comes                                                                                                                                                                                                                                                           |
| Mode   | The mode line of the footer of the tab's own TUI, read at every statusline update and every hook (the hook carries the `permission_mode`): `default` and `manual` show `manual`; `plan`, `auto`, `accept edits` (`acceptEdits`), `don't ask` (`dontAsk`) and `bypass permissions` (`bypassPermissions`); any other value or label shows as it came |

### Clicks on the statusline

The left button on the three items on the left acts on the active tab; the right and middle buttons do nothing, and the context and usage items are not clickable. Since the statusline shows only when `laststatus` displays it, clicks work only then. With `laststatus=3` and the focus in the Claude window, the status occupies only the columns of that window: model, effort and mode at its left edge, the usage at its right edge, and the rest of the global line blank. A click on the blank part does nothing (and takes terminal mode away, as any click outside a region).

| Item   | What the click does                                                                                                 |
| ------ | ------------------------------------------------------------------------------------------------------------------- |
| Model  | Opens the model choice, the same as `:Claudinho select-model`                                                       |
| Effort | The same as `:Claudinho select-effort`: sends `/effort`, focuses the terminal and leaves Claude's picker open       |
| Mode   | The same as `:Claudinho mode-next`: Claude moves to the next mode; the status changes when Claude confirms the mode |

A click takes Neovim out of terminal mode. The plugin gives the mode back after the action: always on the mode click, and on the other two when the action opened no choice and sent no `/effort` (for example, when the guard refused). All three clicks go through the [guard](#the-key-guard) and show the same replies as the subcommands.

### Context

Before the usage limits, the right end shows the context of the active tab, in the format `ctx 84k/200k (42%)`: the tokens used, the size of the context window and the percentage used. The plugin only shows what Claude reports; it computes and checks nothing. The numbers come from the JSON of Claude's statusline:

| Part       | JSON field                                                                 |
| ---------- | -------------------------------------------------------------------------- |
| Used       | `context_window.total_input_tokens`                                        |
| Maximum    | `context_window.context_window_size`                                       |
| Percentage | `context_window.used_percentage`, rounded to the nearest integer (half up) |

Used and maximum are abbreviated, always with a dot as the decimal separator, whatever the locale:

| Tokens           | Format                                     | Examples                                                            |
| ---------------- | ------------------------------------------ | ------------------------------------------------------------------- |
| Less than 1,000  | The whole number                           | `0`, `532`, `999`                                                   |
| 1,000 to 999,499 | Thousands rounded to an integer and `k`    | `1000` becomes `1k`, `84500` becomes `85k`, `200000` becomes `200k` |
| 999,500 or more  | Millions with one decimal and `M`, no `.0` | `1000000` becomes `1M`, `1050000` becomes `1.1M`                    |

- **Before the first answer.** Claude does not report the percentage yet, so the item shows only the window size: `ctx 1M` or `ctx 200k`. The same holds right after a `/compact`, until the next answer. Once the percentage arrives, the format is always the full one, including `ctx 0/200k (0%)`. With Claude Code 2.1.335, the Opus, Sonnet and Haiku 5.5 tabs start with a 1M window, so a new tab shows `ctx 1M`; `claude-sonnet-4-5` and `claude-haiku-4-5` report 200k (`:Claudinho new --model claude-haiku-4-5`).
- **Per tab.** The context belongs to the session, not to the account: each tab keeps its own, and switching tabs switches the item. The usage limits are still one value for all tabs. An exited or restarted tab keeps its last context until the first data of the new process; a new tab starts without the item. The value stays in memory only.
- **Colors.** The same groups and thresholds as the [usage limits](#usage-limits): from `80%` on, `ClaudinhoUsageWarn`; from `95%` on, `ClaudinhoUsageError`, on the rounded percentage and on the whole item (not the separator). Overriding the groups also changes the color of the context. Without a percentage (`ctx 200k`), the item uses the normal color.
- **Not clickable.** The context item does not react to clicks.

### Usage limits

After the context, the right end of the statusline shows the limits of the account, in the format `5h 23% (14:30) · 7d 41% (Mon 09:00)`: the usage of the 5 hour and the weekly window, with the time each one resets, in Neovim's time zone. The plugin only shows what Claude reports; it computes nothing.

| When the window resets          | Format            | Example       |
| ------------------------------- | ----------------- | ------------- |
| Today                           | `HH:MM`           | `14:30`       |
| In 1 to 6 days (calendar dates) | `<Ddd> HH:MM`     | `Mon 09:00`   |
| In 7 days or more               | `<Mmm> <D> HH:MM` | `Dec 3 09:00` |

Day and month names are always English, whatever the locale. A window without a valid time shows only the percentage (`5h 23%`). An item disappears within 1 s after its window resets, also after the computer was suspended.

- **Colors.** From `80%` on, the item (only it, not the separator) uses the `ClaudinhoUsageWarn` group; from `95%` on, `ClaudinhoUsageError`. The threshold applies to the rounded percentage. The groups link to `DiagnosticWarn` and `DiagnosticError` and only set the default, so you can override them, including in your own `ColorScheme` autocmd:

```lua
vim.api.nvim_create_autocmd("ColorScheme", {
  callback = function()
    vim.api.nvim_set_hl(0, "ClaudinhoUsageWarn", { fg = "#e0af68" })
    vim.api.nvim_set_hl(0, "ClaudinhoUsageError", { fg = "#f7768e", bold = true })
  end,
})
```

- **Narrow window.** When the status and the right side do not fit together, the right side shrinks in this order, using the first step that fits: the usage limits lose the reset times, the context goes compact (`ctx 42%`), `7d` goes, `5h` goes, the context goes. The `ctx 200k` item, with no percentage, is already short and stays as it is until the last step. The left side is never cut because of the right side. The count uses the width of the Claude window, also with `laststatus=3`; at the 0.40 default, the full status fits from about 205 screen columns (about 198 with a 1M window); from about 155 to 204, only the reset times drop.
- **One value for all tabs.** Usage belongs to the account, not to the tab: the most recent data, from any tab, wins, and it stays in memory only. Out-of-range values (a percentage above 1000, a reset time outside a plausible range) are ignored; `spend_limit` is not shown.
- **Who gets it.** Claude reports the limits only to claude.ai subscribers (Pro, Max and Ultra), and only after the first account data of the session. Without it, the right end stays empty. The `statusLine` of your settings keeps running in the plugin's tabs (see [Your own `statusLine`](#your-own-statusline)); the 5 hour and weekly usage comes from the plugin.

### Your own `statusLine`

The plugin's `--settings` overrides the `statusLine` of your settings, which would then never run in the tabs. So the relay of each tab runs it after posting the data to Neovim (with `statusline.chain_user = true`, the default):

- **Where it comes from.** Resolved once at each tab start (and at each `tab-restart`), from the first of these files that has a `statusLine` key: `<tab folder>/.claude/settings.local.json`, `<tab folder>/.claude/settings.json`, then `$CLAUDE_CONFIG_DIR/settings.json` (or `~/.claude/settings.json`). Managed settings are not read: a managed `statusLine` outranks the plugin's and runs as usual, without the relay. Only `type: "command"` counts; another type, or a command that is already the plugin's relay, is not chained.
- **How it runs.** Through `/bin/sh -c`, detached, with the same JSON from Claude on stdin and its output discarded: Claude's TUI still shows the plugin's empty line, so what your command prints does not appear in the tabs. One run at a time per tab: if the previous run is still going, the new one is skipped.
- **`refreshInterval`.** The `refreshInterval` of your `statusLine` is copied into the tab's `statusLine`, so your command runs at the same pace.
- **Changed your settings?** Run `:Claudinho tab-restart`; the `statusLine` is not read again while the tab runs.
- **Turning it off.** `statusline.chain_user = false` (see the [configuration](#configuration)).

### The key guard

`select-effort`, `mode-next`, `select-model` and the clicks send keys to the Claude TUI. Before that, the plugin reads the tab's screen (even with the window hidden) and sends only when it is the expected one. What it expects to see:

- The prompt field in view: a line that starts with `❯` and a non-breaking space, between two lines of `─`. A dialog (permission, plan approval, folder trust) or a picker (`/model`, `/effort`, `/config`) hides that field, and the guard refuses.
- For `select-effort` and `select-model`, an empty prompt or exactly one row of text, typed or one of Claude's gray suggestions (the screen does not tell the color). Whenever the prompt has exactly one row, empty or with text, the plugin sends Ctrl-E and Ctrl-U in the same write as `/effort` or `/model`; on an empty row this has no effect, and Ctrl-Y still gives back an earlier deleted text (a typed line included), and Claude shows the hint. `select-model` clears only when a model is chosen, so cancelling clears nothing. `mode-next` (Shift+Tab) never clears and accepts text in the prompt.
- With the vim mode of Claude's prompt on (`editorMode: "vim"`), `select-effort` and `select-model` need the `-- INSERT --` marker in Claude's footer. Without it (NORMAL mode, the moment right after an Esc, or the vim mode indicator hidden) they refuse with the vim reply. `mode-next` is not affected.

When it refuses, nothing is sent and a reply shows (always visible; `<n>` is the tab number):

| Situation                                                               | Reply                                                                        |
| ----------------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| Dialog or picker open, or screen not recognized                         | `Claude <n>: finish the open prompt in Claude first`                         |
| Two or more rows (blank or not) or an `[Image #N]` marker in the prompt | `Claude <n>: clear the prompt first (only a single line is cleared for you)` |
| Prompt vim mode not INSERT                                              | `Claude <n>: switch the Claude prompt to insert mode first`                  |

`select-model` goes through the guard before opening the choice and again when you pick, on the tab that is active at that moment. It never opens a second choice while the first is open. With no tabs, it opens the choice without a guard and the choice creates tab 1 with `--model`.

A long line that wraps on the screen counts as two rows and is refused. `terminal.prompt_suggestions = false` still turns the suggestions off, but it is no longer needed for the effort and model clicks. See the [configuration](#configuration).

The check and the send happen in the same step, with nothing in between, but the TUI may open a dialog between its last draw and the arrival of the keys: that one-redraw window is a residual risk (see [Limitations](#limitations)).

To get this, each tab starts with `claude --settings <file>`, a temporary file generated for it alone, with the statusline and three hooks (`SessionStart`, `UserPromptSubmit` and `Stop`) that pass the data on to Neovim. The hooks only observe: they never block anything. Your user and project settings still apply, and the plugin hooks add to yours; only `statusLine` is overridden (yours keeps running, see [Your own `statusLine`](#your-own-statusline)). The plugin never writes to `~/.claude/settings.json`, to `~/.claude.json` or to the project's `.claude/`, and it deletes the tab's file when the tab closes.

Leaving Neovim is the same as `kill-all`, with no questions: pending diffs are rejected, tabs end and lock files go away.

## Layouts

`window.layout` sets where the Claude window sits. The default is `right`. The layout comes from the configuration only: to change it, change the config and restart Neovim.

| Layout   | Where it sits                                                            | Size (config, default)                   |
| -------- | ------------------------------------------------------------------------ | ---------------------------------------- |
| `right`  | Vertical split on the right edge, full height, beside every editor split | Width, `window.right.width` = 0.40       |
| `left`   | Vertical split on the left edge, full height, beside every editor split  | Width, `window.left.width` = 0.40        |
| `bottom` | Horizontal split on the bottom edge, full width                          | Height, `window.bottom.height` = 0.30    |
| `float`  | Centered floating window                                                 | `window.float.width` and `height` = 0.80 |
| `tab`    | A Neovim tab of its own, with the window filling the whole tab           | -                                        |

- Every size is a fraction in (0, 1) of the editor width (or height). The sizes of `right` and `left` are independent: with the `left` layout only those of `window.left` count, with `right` only those of `window.right`. Both tables are validated whatever layout is in use.
- `window.right.diff_width` and `window.left.diff_width` (default `nil`) are the window width while a diff is open. With `nil`, the normal width applies. Each one applies only to the layout on its own side.
- `left` is the mirror of `right`. With a file explorer (nvim-tree, `:Lexplore`) also on the left edge, the Claude window stays the outermost column and both keep their widths, and the diff opens in the editor area, not next to the explorer. The plugin leaves the window alone when you split it (`:split`, `:help`) or move it by hand to the opposite edge (`<C-w>H` / `<C-w>L`), in the `bottom`, `float` and `tab` layouts, and for floating windows. Limits: if you switch tabs before the check runs, the window is fixed only at the next new window in that tab; a second sidebar on the same side is squeezed by Neovim itself before the plugin acts. With `window.keep_outermost = false` the plugin never moves the window, which suits a layout manager such as edgy.nvim; a value that is not a boolean gives an error and uses `true`. A new `setup()` applies from the next new window, without restarting the tab.
- With `float`, the window hides when a diff opens, so it does not cover it, and comes back with `toggle`, `open` or `focus`. The border uses `'winborder'` when it is not empty, otherwise `"rounded"`.
- Closing the window with Neovim commands (`:q`, `<C-w>c`) is the same as hiding it. `:q` on the last editor window closes the Claude window first and Neovim exits.
- An invalid layout value falls back to `"right"`, with an error message listing the valid ones: `right, left, bottom, float, tab`.

## Configuration

The values below are the real defaults (`lua/claudinho/config.lua`). You only need to pass what you want to change.

```lua
require("claudinho").setup({
  port_range = { min = 10000, max = 65535 },
  terminal_cmd = nil,        -- the Claude command; nil uses "claude"
  env = {},                  -- extra environment variables for the terminal (strings)
  log_level = "info",        -- "trace" | "debug" | "info" | "warn" | "error"
  track_selection = true,
  focus_after_send = false,  -- focus the terminal after an accepted send
  visual_demotion_delay_ms = 50,
  connection_wait_delay = 600,   -- ms to wait after the connection before sending queued @-mentions and the selection
  connection_timeout = 10000,    -- ms for Claude to connect before the queue fails with an error

  window = {
    layout = "right",        -- "right" | "left" | "bottom" | "float" | "tab"
    right = {
      width = 0.40,          -- fraction of the editor width, in (0, 1)
      diff_width = nil,      -- nil or a fraction in (0, 1): width while a diff is open
    },
    left = {
      width = 0.40,          -- as right.width, with the "left" layout
      diff_width = nil,      -- as right.diff_width, with the "left" layout
    },
    bottom = { height = 0.30 },
    float = { width = 0.80, height = 0.80 },
    tab_title_max = 24,      -- longest title in the winbar, in columns
    keep_outermost = true,   -- right/left: keep the Claude window the outermost column; false never moves it
  },

  keymaps = { preset = false },  -- true maps the preset (see Keymaps)
  notify = false,                -- informative notifications (errors and replies always show)

  diff_opts = {
    layout = "vertical",              -- "vertical" | "horizontal" | "unified"
    open_in_new_tab = false,
    keep_terminal_focus = false,      -- gives focus back to the terminal when the diff opens
    hide_terminal_in_new_tab = false, -- with open_in_new_tab, does not show the terminal in the new tab
    on_new_file_reject = "keep_empty", -- "keep_empty" | "close_window"
    auto_resize_terminal = true,      -- false = you control the width through ClaudinhoDiffOpened/Closed
  },

  models = {
    { name = "Claude Opus (Latest)", value = "opus" },
    { name = "Claude Opus (Latest, 1M context)", value = "opus[1m]" },
    { name = "Claude Sonnet (Latest)", value = "sonnet" },
    { name = "Claude Sonnet (Latest, 1M context)", value = "sonnet[1m]" },
    { name = "Claude Haiku (Latest)", value = "haiku" },
    { name = "Default (account recommended)", value = "default" },
  },

  terminal = {
    auto_insert = true,        -- enters terminal mode when focusing a running tab
    fix_streamed_paste = "auto", -- true | false | "auto"
    prompt_suggestions = true,   -- false starts the tabs without Claude's prompt suggestions
  },

  statusline = {
    chain_user = true,           -- false does not run the statusLine of your settings in the tabs
  },
})
```

Notes:

- Invalid new values (`window.*`, `keymaps.preset`, `notify`) do not break `setup()`: the value goes back to the default and an error message names the key, the value received and the value used. The older keys (`port_range`, `diff_opts`, `models` and others) still raise an error in `setup()` when invalid.
- Claude always runs in Neovim's terminal, in the window of `window.layout`. There are no other terminal providers.
- A new tab always starts in Neovim's current directory (`:pwd`, the one of the current window). No option changes that.
- `terminal_cmd` may have arguments (`"claude --verbose"`); its first word must be an executable, otherwise the tab is not created and an error shows.
- `terminal.auto_insert` and `terminal.fix_streamed_paste` are read as they come, without going into the defaults; `terminal.prompt_suggestions` is the only `terminal` key with a default (`true`).
- `terminal.prompt_suggestions`: with `true`, the plugin leaves Claude's prompt suggestions alone (the gray example at the start and the suggestions after answers, as always; your settings, `/config` and `CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION` apply). With `false`, the plugin's tabs start without suggestions: the plugin sets `promptSuggestionEnabled = false` in the tab's settings file and `CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION=false` in its environment, this only removes the gray text from the prompt; the effort and model clicks do not depend on it (the [guard](#the-key-guard) clears one row). A `config.env` entry with that variable beats the option, and a managed settings file that turns suggestions on beats the file. It applies to new tabs and to `tab-restart`. A value that is not a boolean goes back to `true`, with an error message.
- `statusline.chain_user`: with `true`, the relay of each tab runs the `statusLine` of your settings (see [Your own `statusLine`](#your-own-statusline)); with `false`, it does not run in the tabs. It applies to new tabs and to `tab-restart`. A value that is not a boolean goes back to `true`, with an error message.
- `diff_opts.auto_resize_terminal` applies to the `right` and `left` layouts: the plugin resizes the Claude window during the diff (using `diff_width`, or the normal width) and restores it on close.
- With `vim.g.claudinho_auto_setup = { ... }` set before the `plugin/` files run, Claudinho runs `setup()` by itself with that table.

## Keymaps

No keymap is created by default. With `keymaps = { preset = true }`, `setup()` maps the subcommands with the `<leader>a` prefix:

| Key                          | Mode | Command                                          |
| ---------------------------- | ---- | ------------------------------------------------ |
| `<leader>ac`                 | n    | `:Claudinho toggle`                              |
| `<leader>af`                 | n    | `:Claudinho focus`                               |
| `<leader>an`                 | n    | `:Claudinho new`                                 |
| `<leader>al`, `<leader>ah`   | n    | `:Claudinho tab-next`, `:Claudinho tab-prev`     |
| `<leader>a1` to `<leader>a9` | n    | `:Claudinho tab 1` to `:Claudinho tab 9`         |
| `<leader>ax`                 | n    | `:Claudinho tab-close`                           |
| `<leader>am`                 | n    | `:Claudinho select-model`                        |
| `<leader>ae`                 | n    | `:Claudinho select-effort`                       |
| `<leader>ap`                 | n    | `:Claudinho mode-next`                           |
| `<leader>ab`                 | n    | `:Claudinho add %` (the current buffer)          |
| `<leader>as`                 | x    | `:Claudinho send` (the visual selection)         |
| `<leader>aa`, `<leader>ad`   | n    | `:Claudinho diff-accept`, `:Claudinho diff-deny` |

The preset never overrides a mapping of yours: a key that is already mapped is left out, with an informative notice (see [Notifications](#notifications)).

## Notifications

Claudinho splits its messages into three classes:

- Errors (missing Claude command, a port or lock file that fails, an invalid subcommand or argument, an invalid `new` option, `claude did not start`, an invalid config value) always show.
- Replies to a command that did not do what was asked (`No Claude tabs open`, `Claude <n> is still running`, a send to an ended tab) and the mode warnings of a tab opened with options (`bypassPermissions`, `dontAsk`) also always show.
- Informative notices show only with `notify = true`: a pending diff on a background tab (`Claude <n>: pending diff for <file>`), `Claude <n> exited`, removed keys, an installed claudecode.nvim, preset keys that are already mapped and an unreadable `--help` for `new`. With `notify = false`, the state stays visible: the `● diff` and `[exited]` marks in the tab bar and `:checkhealth claudinho`.

The texts are in English, as plugin messages.

## Limitations

- The mode comes from the mode line of the TUI footer. A label the plugin does not know shows as it came. If a Claude version changes the footer format, the status keeps the last mode and the guard refuses the keys (`finish the open prompt in Claude first`) until the plugin is updated. With the prompt vim mode on, the plugin knows NORMAL only from the last statusline data: a switch to NORMAL less than 300 ms before a key may go unseen by the status, but `select-effort` and `select-model` also need the `-- INSERT --` marker on the screen, so they refuse then (the safe side).
- Ctrl-Y gives the cleared line back only if nothing else was deleted after it.
- The guard does not remove the race: the TUI may open a dialog between its last draw and the arrival of the keys, and then they land on the dialog. The window is one redraw.
- The context only changes when Claude runs the statusline (a new message, the end of a `/compact`, a change of mode or model): it stays still during a long tool and, after a `/clear`, until the next event. After a `/compact`, only the window size (`ctx 200k`) may show until the next answer. Tabs without the plugin's statusline (`disableAllHooks`, `--safe-mode`) show no context.
- Usage changes only when a plugin tab receives account data, so usage spent outside Claudinho shows late. With different accounts in different tabs (`/login` in one), the last one to arrive wins and the numbers alternate. A gateway's `spend_limit` is not shown.
- `select-model` relies on the `vim.ui.select` picker calling `on_choice(nil)` on cancel (the default, telescope, fzf-lua, snacks, mini.pick and dressing do). A picker that does not leaves the model choice locked until Neovim restarts.
- With the plugin statusline, the Claude TUI hides footer hints such as `esc to interrupt`.
- Your own `statusLine` runs behind the scenes: its output is discarded, nothing of it shows in the TUI, and only `type: "command"` is chained. It needs `/bin/sh`.
- The status stays empty while the folder has no accepted trust in Claude, and also with `disableAllHooks` or `allowManagedHooksOnly` in the settings. Tabs work the same, only without the status.
- With `laststatus=3`, the statusline of the Claude window only shows while it is focused, and only in the columns of that window; with `laststatus=0`, never.
- Reloading the plugin modules with open tabs is not supported: the in-memory state is lost and the old tabs only close with Neovim.
- With modified buffers, `:wqa` writes them and stops once with E948, with the tabs and diffs intact; run `:wqa` or `:qa` again to leave. `:qa` with modified buffers gives E37/E162 and keeps the tabs; `:qa!` leaves and ends the tabs.
- `:bwipeout` or `:bdelete` of the buffer of the active tab, with other tabs open, shows the next tab in the Claude window (on the next tick, with the cursor in the window only if it was there). Closing the Claude window and wiping the active tab's buffer in the same command or mapping (`:close | bwipeout! #`, or keys that run in the same loop step) brings the window back, because no Neovim event tells that apart from a `:bwipeout`. A window closed or hidden in an earlier step stays closed.
- The token of each tab sits in the environment of the Claude process and its children (`CLAUDINHO_TOKEN`), the same boundary as the lock file, which your user already reads.

## CLI connection and `/ide`

Each tab has its own lock file in `~/.claude/ide/`, with `ideName = "Neovim (Claudinho <n>)"`, and its process is born already connected to the server of its own tab. Inside a tab, `/ide` lists only the tabs of the same Neovim.

A claude opened outside Neovim stays isolated: the plugin does not change its configuration nor touch lock files it did not create.

- **Automatic connection.** With `autoConnectIde` on in the Claude settings, with `--ide`, or with `CLAUDE_CODE_AUTO_CONNECT_IDE=1`, a claude opened outside Neovim may connect by itself to a tab, when that tab's folder is the only one, among the lock files, that contains the folder of the external claude. The plugin accepts this behavior and does not try to prevent it. To avoid it, open the external claude with `CLAUDE_CODE_AUTO_CONNECT_IDE=0` or keep `autoConnectIde` off (the CLI default). Without those options, an external claude only connects through an explicit `/ide` of yours.
- **Connected external session.** An external claude connected to a tab, by itself or through `/ide`, becomes a client of that tab: it receives the selection while the tab is active, diffs follow the rules of the tab, and closing the tab disconnects it without ending it.
- **Two Neovims.** In a claude opened outside Neovim, two Neovims with tabs of the same number show up in `/ide` with the same name, and the CLI shows the folder of each to tell them apart. If both are in the same folder, the lines look the same. Inside a tab the case does not occur, as said above.

## Events

Claudinho fires `User` autocmds. The data arrives in `args.data`.

| Event                   | When                                                                                              | `data`                                                                                                                                                           |
| ----------------------- | ------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ClaudinhoSendComplete` | Once per file, synchronously, when a send is accepted while Claude is connected (not when queued) | `file_path` (absolute path; a directory ends in `/`), `start_line`, `end_line` (0-indexed, may be `nil`), `context`                                              |
| `ClaudinhoDiffOpened`   | A diff opened (always, even with `auto_resize_terminal = false`)                                  | `tab_name`, `file_path`, `new_file_path`, `is_new_file`, `diff_window`, `target_window`, `terminal_window` (may be `nil`), `tab_number` (only for new-tab diffs) |
| `ClaudinhoDiffClosed`   | A diff closed                                                                                     | `tab_name`, `file_path`, `reason` (free text, not a stable enum)                                                                                                 |

The `context` field of `ClaudinhoSendComplete` is an internal log tag and may change. Example:

```lua
vim.api.nvim_create_autocmd("User", {
  pattern = "ClaudinhoSendComplete",
  callback = function(args)
    -- args.data.file_path, args.data.start_line, args.data.end_line
  end,
})
```

## Health check

`:checkhealth claudinho` checks the Neovim version, `setup()`, the `claude` CLI and the tabs: with no tabs, an informative line; per tab, the port, the number of clients and the lock file (with an error if the lock file is gone), or the exit code of an ended tab. In the CLI part, a line with the result of reading the `<terminal_cmd> --help` that `new` uses: `Options for :Claudinho new: <n> read from '<cmd> --help'` (ok) or `Could not read the options of '<cmd> --help': <reason>` (warning, with the advice that validation becomes reduced; with the program missing, only the CLI error). It also shows, as warnings, an installed claudecode.nvim and every removed key your config still has (`Removed config key: <key>`), even with `notify = false`.

## Coming from claudecode.nvim

### Both plugins run, but removing claudecode.nvim is recommended

Claudinho no longer disables itself when claudecode.nvim is present: both load and work. But Claudinho replaces claudecode.nvim, and keeping both only brings confusion. Remove claudecode.nvim from your config (and from `vim.pack` or your plugin manager).

With `notify = true`, Claudinho warns once per session:

```
[Claudinho] claudecode.nvim is also installed. Both plugins run, but Claudinho replaces it: remove claudecode.nvim.
```

`:checkhealth claudinho` always shows the warning. Detection applies when `vim.g.loaded_claudecode` is set or when `lua/claudecode/init.lua` is on the runtimepath.

After the git history restart, anyone who installed an earlier version should remove the plugin and install it again instead of updating.

### What changed

| Surface                      | claudecode.nvim                                                          | Claudinho                                                                           |
| ---------------------------- | ------------------------------------------------------------------------ | ----------------------------------------------------------------------------------- |
| Module                       | `require("claudecode")`, `require("claudecode.<m>")`                     | `require("claudinho")`, `require("claudinho.<m>")`; the old one does not exist      |
| Loader                       | `plugin/claudecode.lua`, Neovim >= 0.8.0                                 | `plugin/claudinho.lua`, Neovim >= 0.12                                              |
| `vim.g`                      | `loaded_claudecode`, `claudecode_auto_setup`                             | `loaded_claudinho`, `claudinho_auto_setup`                                          |
| Commands                     | `:ClaudeCode*` (17 commands)                                             | `:Claudinho <subcommand>` (see the table below)                                     |
| Server                       | One server per Neovim, started in `setup()` (`auto_start`)               | None in `setup()`; one server per tab                                               |
| Lock file                    | `~/.claude/ide/<port>.lock`, `ideName = "Neovim"`                        | One per tab, `ideName = "Neovim (Claudinho <n>)"`                                   |
| Terminal                     | Providers `auto`, `native`, `snacks`, `external`, `none` and a table     | Only Neovim's terminal, in a single window with tabs                                |
| Side and size                | `terminal.split_side`, `terminal.split_width_percentage`                 | `window.layout` and the sizes in `window.*`                                         |
| `User` events                | `ClaudeCodeSendComplete`, `ClaudeCodeDiffOpened`, `ClaudeCodeDiffClosed` | `ClaudinhoSendComplete`, `ClaudinhoDiffOpened`, `ClaudinhoDiffClosed` (same `data`) |
| Highlights                   | `ClaudeCodeInlineDiff{Add,Delete,AddSign,DeleteSign}`                    | `ClaudinhoInlineDiff{...}`, same defaults                                           |
| Terminal filetype and health | `claudecode` / `:checkhealth claudecode`                                 | `claudinho` / `:checkhealth claudinho`                                              |
| Log and notifications        | `[ClaudeCode]`, `ClaudeCode ...`                                         | `[Claudinho]`, `Claudinho ...`                                                      |
| MCP `initialize`             | `serverInfo.name = "claudecode-neovim"`                                  | `"claudinho-nvim"`                                                                  |
| Auth header, CLI env         | `x-claude-code-ide-authorization`, `CLAUDE_CODE_SSE_PORT`                | Same                                                                                |

The `vim.g.claudecode_*` config variables (for example `claudecode_auto_setup`) are ignored, without a warning. Use `vim.g.claudinho_*`.

### Commands

| claudecode.nvim                       | Claudinho                                                                    |
| ------------------------------------- | ---------------------------------------------------------------------------- |
| `:ClaudeCode [args]`                  | `:Claudinho toggle`                                                          |
| `:ClaudeCodeOpen`                     | `:Claudinho open`                                                            |
| `:ClaudeCodeFocus`                    | `:Claudinho focus`                                                           |
| `:ClaudeCodeClose`                    | `:Claudinho tab-close` (the active tab)                                      |
| `:ClaudeCodeSend`                     | `:Claudinho send`                                                            |
| `:ClaudeCodeTreeAdd`                  | `:Claudinho tree-add`                                                        |
| `:ClaudeCodeAdd {file} [start] [end]` | `:Claudinho add {file} [start] [end]`                                        |
| `:ClaudeCodeSendText[!] {text}`       | `:Claudinho send-text[!] {text}`                                             |
| `:ClaudeCodeDiffAccept`               | `:Claudinho diff-accept`                                                     |
| `:ClaudeCodeDiffDeny`                 | `:Claudinho diff-deny`                                                       |
| `:ClaudeCodeCloseAllDiffs`            | `:Claudinho close-all-diffs`                                                 |
| `:ClaudeCodeSelectModel`              | `:Claudinho select-model`                                                    |
| `:ClaudeCodeStart`, `Stop`, `Status`  | No replacement: the session lifecycle is the tab's (`new`, `tab-close`, ...) |
| (did not exist)                       | `new`, `hide`, `tab`, `tab-next`, `tab-prev`, `tab-restart`, `kill-all`      |

The `:ClaudeCode*` commands no longer exist. The `snacks`, `external` and `none` providers, and the table provider, are gone too.

### Removed options

The plugin ignores these keys and the rest of the configuration works. The warning names the key and what replaces it, shows once per key and per session, and only with `notify = true`; `:checkhealth claudinho` always lists them.

| Key                                                                                    | Use instead                                                                     |
| -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------- |
| `diff_opts.vertical_split`                                                             | `diff_opts.layout`                                                              |
| `diff_opts.open_in_current_tab`                                                        | `diff_opts.open_in_new_tab` (the value is the inverse)                          |
| `diff_opts.auto_close_on_accept`, `diff_opts.show_diff_stats`, `queue_timeout`         | Nothing: they already had no effect                                             |
| `terminal.provider` (any value, including `"snacks"`)                                  | Nothing: Claude always runs in Neovim's terminal, in the `window.layout` window |
| `terminal.provider_opts`, `terminal.external_terminal_cmd`, `terminal.snacks_win_opts` | Nothing: external terminals are no longer supported                             |
| `terminal.split_side`                                                                  | `window.layout`                                                                 |
| `terminal.split_width_percentage`                                                      | `window.right.width` (or `window.left.width`, see below)                        |
| `terminal.diff_split_width_percentage`                                                 | `window.right.diff_width` (or `window.left.diff_width`)                         |
| `terminal.auto_close`                                                                  | Nothing: no tab closes by itself; use `:Claudinho tab-close`                    |
| `terminal.show_native_term_exit_tip`                                                   | Nothing                                                                         |
| `auto_start`, `terminal.auto_start`                                                    | Nothing: `setup()` starts nothing; each tab starts its own server               |
| `terminal.cwd`, `terminal.git_repo_cwd`, `terminal.cwd_provider`                       | Nothing: a new tab starts in Neovim's current directory (`:pwd`)                |
| `cwd`, `git_repo_cwd`, `cwd_provider` (at the top of the config)                       | Nothing: same as the three above                                                |

Anyone who needed a fixed directory for Claude should change Neovim's directory (`:cd`) before opening the tab.

### If you used `terminal.split_side = "left"`

The default in claudecode.nvim was the right side; anyone who chose `"left"` now has the `left` layout. The warning for `terminal.split_width_percentage` mentions `window.right.*`, the common case: with the `left` layout, the sizes live in `window.left`.

```lua
-- before
terminal = {
  split_side = "left",
  split_width_percentage = 0.30,
  diff_split_width_percentage = 0.45,
}

-- after
window = {
  layout = "left",
  left = { width = 0.30, diff_width = 0.45 },
}
```
