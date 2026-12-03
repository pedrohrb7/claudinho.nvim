This document describes the upstream claudecode.nvim at commit d123707 and may diverge from what Claudinho.nvim builds. Claudinho runs one WebSocket server and one lock file per Claude tab, with `ideName` `Neovim (Claudinho <n>)`, serves the `POST /claudinho/*` routes for the status line and hooks relay, and no longer ships the snacks terminal provider (removed in 0.1.0). The text below is the upstream text; see the section "Claudinho: sessions per tab" at the end for what changed.

# Architecture

This document provides technical details about the claudecode.nvim implementation for developers and contributors.

## Overview

The plugin implements a WebSocket server in pure Lua that speaks the same protocol as Anthropic's official IDE extensions. It's built entirely with Neovim built-ins (`vim.loop`, `vim.json`) with zero external dependencies.

## Core Components

### 1. WebSocket Server (`server/`)

A complete RFC 6455 WebSocket implementation in pure Lua:

```lua
-- server/tcp.lua - TCP server using vim.loop
local tcp = vim.loop.new_tcp()
tcp:bind("127.0.0.1", port)  -- Always localhost!
tcp:listen(128, on_connection)

-- server/handshake.lua - HTTP upgrade handling
-- Validates Sec-WebSocket-Key, generates Accept header
local accept_key = base64(sha1(key .. WEBSOCKET_GUID))

-- server/frame.lua - WebSocket frame parser
-- Handles fragmentation, masking, control frames
local opcode = bit.band(byte1, 0x0F)
local masked = bit.band(byte2, 0x80) ~= 0
local payload_len = bit.band(byte2, 0x7F)

-- server/client.lua - Connection management
-- Tracks state, handles ping/pong, manages cleanup
```

Key implementation details:

- Uses `vim.schedule()` for thread-safe Neovim API calls
- Implements SHA-1 in pure Lua for WebSocket handshake
- Handles all WebSocket opcodes (text, binary, close, ping, pong)
- Automatic ping/pong keepalive every 30 seconds

### 2. Lock File System (`lockfile.lua`)

Writes the discovery file that Claude CLI reads to find the server, and removes it again:

- The file is `<port>.lock` in `$CLAUDE_CONFIG_DIR/ide`, or in `~/.claude/ide` when that variable is unset or empty [lua/claudinho/lockfile.lua:get_lock_dir].
- It holds JSON with `pid`, `workspaceFolders` (the working directory, then the workspace folders of each LSP client), `ideName` (`"Neovim"`), `transport` (`"ws"`) and `authToken` [lua/claudinho/lockfile.lua:M.create] [lua/claudinho/lockfile.lua:M.get_workspace_folders].
- A new lock directory gets mode `0700`, and `create` tries to tighten an existing one to `0700` [lua/claudinho/lockfile.lua:M.create].
- `create` writes the file atomically: it writes a temp file in the same directory, then renames it onto the lock path. The temp file has mode `0600` and is opened with `wx`, so an existing file or symlink at its path makes the open fail. A failed write or rename makes `create` try to remove the temp file:

```lua
-- lockfile.lua, M.create (shortened)
local tmp_path = lock_path .. ".tmp." .. vim.fn.getpid() .. "." .. string.format("%d", vim.loop.hrtime())
local fd = vim.loop.fs_open(tmp_path, "wx", tonumber("600", 8))
-- ... write every byte, close fd ...
os.rename(tmp_path, lock_path)
```

- `remove` deletes the file with `vim.loop.fs_unlink`, which refuses a folder. It returns an error when `vim.loop.fs_lstat` finds nothing or a folder at the lock path, and when `fs_unlink` fails. A lock file that exists but cannot be read (mode 000) is still deleted, and a link at the lock path is removed as a link, never its target [lua/claudinho/lockfile.lua:M.remove].
- `init.lua` owns the lifecycle. `start` calls `create` once the server has bound its port [lua/claudinho/init.lua:M.start]. `stop` calls `remove` and only logs a warning when the removal fails, so a lock file that the removal failed to delete stays [lua/claudinho/init.lua:M.stop]. The `VimLeavePre` autocmd that `setup` creates calls `stop` when the server runs [lua/claudinho/init.lua:M.setup] (see Resource Cleanup).

### 3. MCP Tool System (`tools/`)

Dynamic tool registration with JSON schema validation:

```lua
-- Tool registration
M.register("openFile", {
  type = "object",
  properties = {
    filePath = { type = "string", description = "Path to open" }
  },
  required = { "filePath" }
}, function(params)
  -- Implementation
  vim.cmd("edit " .. params.filePath)
  return { content = {{ type = "text", text = "Opened" }} }
end)

-- Automatic MCP tool list generation
function M.get_tool_list()
  local tools = {}
  for name, tool in pairs(registry) do
    if tool.schema then  -- Only expose tools with schemas
      table.insert(tools, {
        name = name,
        description = tool.schema.description,
        inputSchema = tool.schema
      })
    end
  end
  return tools
end
```

### 4. Diff System (`diff.lua`, `diff_inline.lua`)

The `openDiff` tool calls `open_diff_blocking`. It runs in the tool's coroutine, sets up the diff, and yields until the diff is resolved. The reply to Claude goes out then. When the setup fails (for example, because the file has unsaved changes), it raises an error and does not yield. A `ClaudinhoDiffOpened` handler can resolve the diff while it is set up. `open_diff_blocking` then returns that result at once and does not yield [lua/claudinho/tools/open_diff.lua:handler] [lua/claudinho/diff.lua:M.open_diff_blocking].

- `diff_opts.layout` picks the layout. `"vertical"` (the default) and `"horizontal"` use Neovim's diff mode: the old file in one window (an empty buffer for a new file), and the proposal in a split to its right or below it. `"unified"` is drawn inline by `diff_inline.lua` and is not a Neovim diff [lua/claudinho/diff.lua:create_split] [lua/claudinho/diff.lua:M._setup_blocking_diff]:

```lua
-- diff.lua, setup_new_buffer (shortened)
vim.api.nvim_set_current_win(original_win)
vim.cmd("diffthis")

create_split()
local new_win = vim.api.nvim_get_current_win()
vim.api.nvim_win_set_buf(new_win, new_buf)
...
vim.cmd("diffthis")
```

- The proposal is an unlisted `acwrite` scratch buffer, so `:w` runs the plugin's write handler. It is not a temp file. Its name is `<tab_name> (proposed)` for a native diff of an existing file, `<tab_name> (NEW FILE - proposed)` for a native diff of a new file, and `<tab_name> (unified diff)` for the unified layout [lua/claudinho/diff.lua:M._setup_blocking_diff] [lua/claudinho/diff_inline.lua:M.setup_inline_diff].
- A native diff prefers the current tab (`diff_opts.open_in_new_tab = false`), and goes to an editor window in another tab only when the current tab has none. It opens in a new tab when that option is set, or when the tab that it picks, or the current tab, already has a diff window [lua/claudinho/diff.lua:windows_current_tab_first] [lua/claudinho/diff.lua:find_main_editor_window] [lua/claudinho/diff.lua:M._setup_blocking_diff].
- The plugin sets no keymap for the diff. In the proposal buffer, `:w` accepts it (so do `:wq`, `:x` and `ZZ`), and so does `:ClaudeCodeDiffAccept`. `:ClaudeCodeDiffDeny` rejects it, and so does closing the last window that shows the proposal, deleting its buffer, or switching that window to another buffer (`:edit`, `:enew`). The switch rejects through `BufHidden`, on the next loop turn, and only if the diff is still the same one and the proposal is still hidden. The two commands read the diff from the current buffer, so run them in the proposal buffer: in any other buffer they only warn that no diff is active. The README's example config maps `<leader>aa` and `<leader>ad` to the two commands [lua/claudinho/diff.lua:M._write_proposal] [lua/claudinho/diff.lua:M.accept_current_diff] [lua/claudinho/diff.lua:M.deny_current_diff] [lua/claudinho/diff.lua:M._register_reject_when_hidden].
- A diff resolves once. Accept replies `FILE_SAVED` with the content, and reject replies `DIFF_REJECTED` [lua/claudinho/diff.lua:M._resolve_diff_as_saved] [lua/claudinho/diff.lua:M._resolve_diff_as_rejected]. The plugin does not write the target file. Normally Claude writes it after `FILE_SAVED`. When that Claude session ends or drops the answer before it writes, `:ClaudeCodeCloseAllDiffs` puts the accepted text into the file's buffer as unsaved changes. A diff whose buffer cannot take the text (for example, because it has unsaved changes) stays open [lua/claudinho/diff.lua:M.close_saved_diffs].
- Only `open_diff` writes a temp file. It is the non-blocking entry point, and the plugin does not call it. The file goes under `stdpath("cache")/claudinho_diffs/<session folder>`, or under `claudinho_diffs_fallback` when the first folder cannot be made. `vim.fn.tempname()` supplies only a part of the session folder name, with the time and the PID [lua/claudinho/diff.lua:create_temp_file] [lua/claudinho/diff.lua:M._open_native_diff].

### 5. Selection Tracking (`selection.lua`)

Pushes a `selection_changed` notification when the selection Claude should see differs from the last one sent. Most updates are debounced, and three events are not:

- **Debounced, 100 ms.** `CursorMoved`, `CursorMovedI`, `BufEnter`, `ModeChanged`, `TextChanged`, `TextChangedI` and `TextChangedP` each restart a one-shot timer. When it fires, `update_selection` reads the mode and sends the selection, or the cursor in normal mode.
- **At once.** Leaving visual mode sends the selection from the `'<` and `'>` marks (the flush). Editing the held text, or consuming it with an operator, sends the cursor. Moving the cursor away from a held selection sends the cursor. When the held text changes while you are in the Claude terminal (Neovim reloads the file, or a plugin edits it), the cursor of its file goes out too: `TextChanged` fires only for the current buffer, so a listener from `nvim_buf_attach` on the file's buffer sees the change.
- **Entering another file** waits for the debounce.
- **Claude terminal buffers** are skipped.

A selection released with Esc stays with Claude (issue #246) until the cursor moves away, you start another selection, an operator consumes it, its text changes, or you go to another file. Going to the Claude terminal keeps it. When a released selection has been left but the plugin has not replaced it yet, a demotion timer of `visual_demotion_delay_ms` (default 50 ms) replaces it with the cursor. The timer does nothing in the Claude terminal, in visual mode, or while the cursor is still where you released the selection.

### 6. Terminal Integration (`terminal.lua`)

Flexible terminal management with provider pattern:

```lua
-- Snacks.nvim provider (preferred)
if has_snacks then
  Snacks.terminal.open(cmd, {
    win = { position = "right", width = 0.3 }
  })
else
  -- Native fallback
  vim.cmd("vsplit | terminal " .. cmd)
end
```

## Key Implementation Patterns

### Thread Safety

All Neovim API calls from async contexts use `vim.schedule()`:

```lua
client:on("message", function(data)
  vim.schedule(function()
    -- Safe to use vim.* APIs here
  end)
end)
```

### Error Handling

Consistent error propagation pattern:

```lua
local ok, result = pcall(risky_operation)
if not ok then
  logger.error("server", "Operation failed: " .. tostring(result))
  return false, result
end
return true, result
```

### Resource Cleanup

The `VimLeavePre` autocmd that `setup` creates runs `stop` only when the server runs. Without a server, it only clears the @-mention queue [lua/claudinho/init.lua:M.setup] [lua/claudinho/init.lua:clear_mention_queue]:

```lua
-- init.lua, M.setup (shortened)
vim.api.nvim_create_autocmd("VimLeavePre", {
  group = vim.api.nvim_create_augroup("ClaudinhoShutdown", { clear = true }),
  callback = function()
    if M.state.server then
      M.stop()  -- Stop server, try to remove lock file (only logs a warning when it cannot)
    else
      -- Clear queue even if server isn't running
      clear_mention_queue()
    end
  end,
})
```

## Module Structure

```
lua/claudinho/
├── init.lua              # Plugin entry point
├── config.lua            # Configuration management
├── server/               # WebSocket implementation
│   ├── tcp.lua           # TCP server (vim.loop)
│   ├── handshake.lua     # HTTP upgrade handling
│   ├── frame.lua         # RFC 6455 frame parser
│   ├── client.lua        # Connection management
│   └── utils.lua         # Pure Lua SHA-1, base64
├── tools/init.lua        # MCP tool registry
├── diff.lua              # Native diff support
├── selection.lua         # Selection tracking
├── terminal.lua          # Terminal management
└── lockfile.lua          # Discovery files
```

## Testing

### Automated Testing

Three-layer testing strategy using busted:

```lua
-- Unit tests: isolated function testing
describe("frame parser", function()
  it("handles masked frames", function()
    local frame = parse_frame(masked_data)
    assert.equals("hello", frame.payload)
  end)
end)

-- Component tests: subsystem testing
describe("websocket server", function()
  it("accepts connections", function()
    local server = Server:new()
    server:start(12345)
    -- Test connection logic
  end)
end)

-- Integration tests: end-to-end with mock Claude
describe("full flow", function()
  it("handles tool calls", function()
    local mock_claude = create_mock_client()
    -- Test complete message flow
  end)
end)
```

### Integration Testing with Fixtures

Manual testing with real Neovim configurations in the `fixtures/` directory:

```bash
# Test with different file explorers
source fixtures/nvim-aliases.sh
vv nvim-tree  # Test with nvim-tree integration
vv oil        # Test with oil.nvim integration
vv mini-files # Test with mini.files integration
vv netrw      # Test with built-in netrw

# Each fixture provides:
# - Complete Neovim configuration
# - Plugin dependencies
# - Development keybindings
# - Integration-specific testing scenarios
```

**Fixture Architecture**:

- `fixtures/bin/` - Helper scripts (`vv`, `vve`, `list-configs`)
- `fixtures/[integration]/` - Complete Neovim configs for testing
- `fixtures/nvim-aliases.sh` - Shell aliases for easy testing

## Performance & Security

- **Debounced Updates**: 100 ms debounce on selection changes, except leaving visual mode, editing or consuming the held text, and moving the cursor away from a held selection, which report at once
- **Localhost Only**: Server binds to 127.0.0.1
- **Resource Cleanup**: A `VimLeavePre` autocmd runs `stop` when the server runs. `stop` stops the server and tries to remove the lock file [lua/claudinho/init.lua:M.setup] [lua/claudinho/init.lua:M.stop]. A SIGKILL skips it and leaves the lock file
- **In-memory State**: The plugin keeps, among other things, the latest selection [lua/claudinho/selection.lua:M.state], the proposed text of each open diff [lua/claudinho/diff.lua:M._register_diff_state], an input buffer for each connected client [lua/claudinho/server/client.lua:M.create_client], and the @-mentions that wait to go out [lua/claudinho/init.lua:mention_queue]. `lockfile.lua` reads `CLAUDE_CONFIG_DIR` once, when it loads [lua/claudinho/lockfile.lua:get_lock_dir]
- **Async and Blocking I/O**: Sockets and timers use libuv callbacks. The TCP server accepts connections and reads through callbacks, writes with libuv's asynchronous `write`, and runs its ping timer from a libuv timer [lua/claudinho/server/tcp.lua:M._bind_and_listen] [lua/claudinho/server/tcp.lua:M._handle_new_connection] [lua/claudinho/server/client.lua:write] [lua/claudinho/server/tcp.lua:M.start_ping_timer]. The selection debounce and the @-mention queue use timers [lua/claudinho/selection.lua:M.debounce_update] [lua/claudinho/init.lua:start_timer]. File I/O is synchronous and blocks Neovim until it returns: `lockfile.lua` calls `fs_open`, `fs_write`, `fs_close`, `fs_stat`, `fs_lstat` and `fs_unlink` without callbacks, reads the lock file with `io.open`, and uses `os.rename` [lua/claudinho/lockfile.lua:M.create] [lua/claudinho/lockfile.lua:M.remove] [lua/claudinho/lockfile.lua:M.get_auth_token], and `diff.lua` reads and writes files with `io.open` [lua/claudinho/diff.lua:read_file] [lua/claudinho/diff.lua:create_temp_file]

## Claudinho: sessions per tab

Claudinho.nvim replaces the single server and terminal provider described above with one session per Claude tab. The WebSocket server components above are unchanged; they are instantiated once per tab. The wire details (lock file fields, `POST /claudinho/*`, settings file, relay) are in the last section of `PROTOCOL.md`.

- **Server instances.** `server/init.lua` exposes `M.new(opts)` (`on_open`, `on_disconnect`, `on_post`) returning an instance with `start`, `stop`, `broadcast`, `send`, `send_response`, `get_status` and `drain`. `session.lua` passes an `on_open(client)` that reports `on_connect(session, client)` to `sessions` and then wakes the mention queue. Each client carries `client.server_id`, and `M.for_client(client)` finds its instance. `stop` rejects only the diffs of its own clients. `server/http.lua` handles the POST routes inside the libuv callback; only the state update is scheduled (`on_post`). Clients in HTTP mode (`client.mode = "http"`) live in `server.http_clients`, outside `clients`.
- **`session.lua`.** One tab: the process, its server, token, lock file, settings file, terminal buffer and mention queue (`mention_queue.lua` is per instance). `start` is all-or-nothing and undoes what it made in reverse order on failure. The process starts from an argv (no shell); its environment goes only in the job's `env`. `close` rejects the tab's diffs, stops the process, then the server and the files, and deletes the buffer; `restart` starts the same tab again with a new server, token, port, lock file and settings file.
- **`sessions.lua`.** The registry of tabs, the active tab and the router: `sessions.for_client` maps a client to its tab through `server.id`, `on_connect` sends the latest selection to a client that just connected (rule 30: only the active, running tab, `connection_wait_delay` after the handshake, to that client only; a background tab gets it on activation), and `send_at_mention`, the selection and the commands go to the active tab. `gate_diff` holds an `openDiff` of a background tab (`pending_diffs`) until activation; a dropped one answers `DIFF_REJECTED`. `setup_autocmds` ends the tabs with Neovim: on `ExitPre` the diffs are rejected and the tab processes are stopped, so `:wqa` finds no running terminal job (no E948); the sessions stay registered until `VimLeavePre`, which closes them (`kill_all`). `BufDelete` and `BufWipeout` of a tab's buffer close the tab. When the buffer was the active tab's and `take_closed` says Neovim closed the window, `close` makes the neighbour active at once and sets `state.reopen = { focused }`; on the next tick `reopen_window` shows the window unfocused in the current Neovim tab, opens the neighbour's waiting diffs, and focuses the window only if it had the cursor, nothing took it and the window is visible. A pending reopen survives the neighbour closing in the same step, and is cleared on the last tab and in `kill_all`. Limit: a user close followed by a wipe in the same loop step looks the same and brings the window back.
- **`claude_help.lua`.** Reads `<terminal_cmd> --help` for `:Claudinho new <options>`: one read per command string (success or failure is cached), through `vim.system` with no shell and `TIMEOUT_MS = 2000`. `prefetch` reads in the background (the first completion calls it), `get` waits for it, and `status` gives `unread`, `reading`, `ok` (with the entry count) or `failed` (with the reason). `parse` turns the Options section into entries (`options`, `by_name`).
- **`new_args.lua`.** Pure, no Neovim API. `validate(words, help)` checks the words against the help (names, missing value, choices, the reserved options) and keeps the last of a repeated single-value option; `strip(argv, args, help)` removes from the `terminal_cmd` argv what the tab sets again; `start_mode` and `mode_warning` give the permission-mode warning; `complete` gives the candidates. `help = nil` is the reduced validation (reserved options and a missing value of `--model`, `--effort` and `--permission-mode`).
- **Start watch.** Only a start with `open_args` creates `session.watch`: `on_stdout` keeps the last `WATCH_BYTES` (8192) of the output. The first ready signal ends it: a scheduled `on_post` (`post`), a screen read with a prompt, triggered by `nvim_buf_attach` `on_lines` (`screen`), or a scheduled `on_open` (`connect`). If the process exits first, `handle_exit` reports `on_start_failed` with the origin (`new` or `tab-restart`) and `output_tail`, instead of `on_exit`. For `new`, `sessions.on_start_failed` undoes the tab with `close`, handing the active tab back to `previous_active` while it is still registered (else the neighbour), then shows the error; for `tab-restart` the tab stays `[exited]`. There is no timeout.
- **Pure data modules.** `sources/session_data.lua` parses the status line and hook JSON and keeps the session id, model, effort and permission mode, plus the vim mode, the usage windows (`rate_limits`) and the context window (`context_window`: tokens used, window size and percentage, each validated on its own) of the status line; unknown, malformed or out-of-range fields are ignored. `sources/tui_screen.lua` parses the tail of a tab's terminal buffer into the prompt state (`empty`, `text` or none), the permission mode and whether a mode line was found; it keeps nothing and never raises. `ui/status.lua` and `ui/tabbar.lua` build the statusline and winbar text from arguments; only `tabbar.render()` without arguments reads the registry.
- **`ui/window.lua`.** The one Claude window per Neovim, with state `{ win, tabpage, hidden_by_diff, closed }` and the layouts `right`, `left`, `bottom`, `float` and `tab`. It never owns a tab: `sessions` calls `show`, `hide`, `close`, `release`, `unlock` and `refresh`. The window uses `winfixbuf`, and `release`/`unlock` lift it for the plugin's own buffer swaps and deletions. `TermRequest` (OSC 0 and 2) updates the tab title, `QuitPre` closes the window when it is the last one left, and `ClaudinhoDiffOpened` hides a `float` window while a diff is open. Neovim closes every window of a buffer it wipes before `BufWipeout` fires, so a `WinClosed` autocmd records `state.closed = { buf, focused }` (cleared on the next tick) and `take_closed(buf)` returns it once; this is how `sessions` tells a wipe from a user close. The diff resizes only the `right` and `left` layouts, and equalizes after sizing a fixed-width window.
- **Exit.** On `ExitPre` there are two cases. When nothing can cancel the exit (no modified buffer other than `nofile`, `nowrite`, terminal and pending-diff proposals, and no foreign terminal with a running job), the plugin rejects the pending diffs and stops the tab jobs. Otherwise it does nothing: `E37`, `E162` or `E948` leave the tabs and diffs intact, and the next `:wqa` or `:qa` takes the first case. Forced exits end in `VimLeavePre`, which runs `kill_all`. While an exit is in progress, writing a pending-diff proposal buffer never accepts the diff (`diff.exit_in_progress`, cleared on `SafeState`). On Neovim 0.12.3 only `:wqa` and `:xa` raise `E948` for running jobs; `:qa` and `:confirm qa` exit.
- **Deferred senders.** The deferred responses of pending diffs live in `_G.claudinho_deferred_responses` (not claudecode.nvim's global, so both plugins can run together); each server instance removes only its own keys on `stop()`.
- **Config access.** `config.current()` returns the running plugin's config, or the defaults before `setup`, without loading the plugin.
- **Statusline POST flow.** A `POST /claudinho/statusline` reaches `session.apply_post` on the main loop. It merges `session_id`, `model` and `effort`, keeps `vim_mode` outside `session.data` (it is not status), calls `usage.update` when `rate_limits` is present, replaces `session.data.context` as a whole when the POST carries a usable `context_window` object (a missing or invalid one keeps the previous value; a field invalid inside the object becomes empty, never the old one), and reads the tab's own screen through `tui_screen.read` for the permission mode. When that read does not decide the mode (no screen, or a transient footer), rereads run at 150, 400 and 1000 ms from the POST; the first one that decides stops the others, and a newer POST, a closing tab or a tab that is not running drops them. A hook POST never reads the screen; whichever of hook and screen is processed last sets `session.data.mode`. Any change redraws the window.
- **User statusLine chain.** The plugin's `--settings` overrides the user's `statusLine`, so `user_statusline.lua` finds it (precedence: `settings.local.json` and `settings.json` of the tab folder, then the Claude config dir, no managed settings) and `session.start` resolves it once per start, passing the command in `CLAUDINHO_CHAIN_CMD` and its `refreshInterval` to `session_settings`. The relay (`sources/relay.lua`) stays standalone, so it repeats the relay marker literal that `user_statusline` uses to refuse a command that is the plugin's own. After the post, the relay spawns the command detached through `/bin/sh` with the body as stdin (a private file) and the output discarded; a per-tab pid lock (`take_lock`, in a `0700` folder) allows one run at a time, handed over to the child, whose `EXIT` trap removes it; `session.release` removes the lock of a closing tab (`relay.remove_lock`). A relay failure in this step never changes the post or the exit code 0. Details in `PROTOCOL.md`.
- **`usage.lua`.** The one usage value of the account, shared by all tabs and kept only in memory (the last POST from any tab wins). A repeating 500 ms `vim.uv` timer compares the wall clock with each `resets_at`, removes an expired window and refreshes the window; it stops when no reset is left in the future. A one-shot timer until the reset would drift after a suspend, since libuv timers use the monotonic clock. The wall clock is `clock_gettime("realtime")`, else `gettimeofday()`, else `os.time()`, chosen per call because the luv of some Neovim builds lacks `clock_gettime`. `VimLeavePre` only stops the clock.
- **`tui_keys.lua`.** Keys sent to the Claude TUI of the active tab behind the guard: no tab or an exited tab replies and stops; a vim mode other than INSERT refuses; then `tui_screen.ready` over a fresh screen read decides `ok`, `clear`, busy or text (the replies are `busy`, `text` and `vim`), and the refusal reply comes from `tui_keys.REPLIES`. The read and the `chansend` share one call with no schedule or wait between them, so the buffer cannot change in between (the remaining race is a dialog drawn after the last redraw). With the vim editor mode on (`vim_mode` set, which lags the last status POST), the effort and model actions also need `tui_screen`'s `vim_insert` (the `-- INSERT --` footer marker) and refuse with `vim` otherwise; `mode_next` skips this check. A prompt of exactly one row, empty or with text, gets the clear-one-line step (`CLEAR_LINE`, Ctrl-E then Ctrl-U; a no-op on an empty row) prepended to the command in the same `chansend`, so the clear and the command cannot be split. `mode_next` (Shift+Tab, no empty prompt needed, never clears), `select_effort` (`/effort`, then show the window and enter terminal mode) and `send_model` (`/model <value>`) use it; `init.open_with_model` runs the guard before the choice opens and again when it is picked.
- **Click flow.** The left side of the statusline is made of `%N@v:lua.ClaudinhoStatusClick@` regions (1 model, 2 effort, 3 mode); `ClaudinhoStatusClick` is installed by `window.setup`. A click out of terminal mode would be lost, so a `ModeChanged` autocmd (`t:*`, `i:*`) in `ClaudinhoWindow` records the mode that was left (`status.left_mode`) and clears it on the next tick. `status.click` takes that value synchronously and waits for the `<LeftRelease>` of the click or 500 ms, whichever comes first; then the action and the restore of the mode run on the next tick. The wait exists because, with `laststatus=3`, the release takes terminal mode away after any earlier restore. After a timeout, a bounded listener (3 s) only gives terminal mode back on the late release, and only if the action did not take the input over.
- **Status band.** `status.band(win)` returns the columns the Claude window covers on the global line: its position (plus one column for a floating window's left border) and its width, limited to `vim.o.columns`. `render` uses it only with `laststatus=3`, building the line with computed spaces so the content fills just those columns; a `WinResized` autocmd and `VimResized` in `ui/window.lua` redraw it while the Claude window has the focus.
- **Window options.** `ui/window.lua` restores the window options that a split opened from the Claude window copies (tab bar, statusline and the rest) on `WinNew`.
- **Edge check.** `WinNew` also schedules `ensure_edge` for each new non-float window, so the Claude window stays the outermost column of the `right` and `left` layouts when a sidebar opens at the same edge. The window moves (`move_to_edge`) only when it is a top-level leaf of the tab that is neither at its edge nor at the opposite one (a split of it, or a `<C-w>H` / `<C-w>L` of the user, is left alone), and only in the tab of the window. The widths are restored with the Claude window first (the other order shrinks the sidebar), then the others left to right. A re-entrancy guard (`moving_edge`) prevents loops, since the move itself creates window events.
- **Commands and the terminal facade.** `:Claudinho` (`commands.lua`) replaces the `:ClaudeCode*` commands and the terminal providers; `terminal.lua` is a thin facade over the active tab. `cwd.lua` is gone: a new tab starts in `:pwd`.
- **claudecode.nvim installed alongside.** `conflict.lua` only warns (with `notify = true`); both plugins run, and removing claudecode.nvim is recommended.
