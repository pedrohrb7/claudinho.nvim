-- Origin: coder/claudecode.nvim@d1237072, lua/claudecode/types.lua (MIT, see LICENSE)
---@meta
---@brief [[
--- Centralized type definitions for Claudinho.nvim public API.
--- This module contains all user-facing types and configuration structures.
---@brief ]]
---@module 'claudinho.types'

-- Version information type
---@class ClaudinhoVersion
---@field major integer
---@field minor integer
---@field patch integer
---@field prerelease? string
---@field string fun(self: ClaudinhoVersion): string

-- Diff behavior configuration
---@class ClaudinhoDiffOptions
---@field layout ClaudinhoDiffLayout
---@field open_in_new_tab boolean Open diff in a new tab (false = use current tab)
---@field keep_terminal_focus boolean Keep focus in terminal after opening diff
---@field hide_terminal_in_new_tab boolean Hide Claude terminal in newly created diff tab
---@field on_new_file_reject ClaudinhoNewFileRejectBehavior Behavior when rejecting a new-file diff
---@field auto_resize_terminal boolean Let the plugin resize the Claude terminal across the diff lifecycle (default true); set false to own width via the ClaudinhoDiffOpened/Closed User autocmds

-- Model selection option
---@class ClaudinhoModelOption
---@field name string
---@field value string

-- Log level type alias
---@alias ClaudinhoLogLevel "trace"|"debug"|"info"|"warn"|"error"

-- Diff layout type alias
---@alias ClaudinhoDiffLayout "vertical"|"horizontal"|"unified"

-- Behavior when rejecting new-file diffs
---@alias ClaudinhoNewFileRejectBehavior "keep_empty"|"close_window"

-- @ mention queued for Claude Code
---@class ClaudinhoMention
---@field file_path string The absolute file path to mention
---@field start_line number? Optional start line (0-indexed for Claude compatibility)
---@field end_line number? Optional end line (0-indexed for Claude compatibility)
---@field deadline number When the queue clears the mention with an error (vim.loop.now() time)

-- Payload delivered as `data` to a `User ClaudinhoSendComplete` autocmd. Fired
-- once per file, synchronously, when a send is accepted while Claude is connected.
-- Lines are 0-indexed (Claude convention, NOT 1-indexed editor lines) and may be
-- nil for whole-file/directory sends. file_path is the absolute path Claude
-- received (a directory ends in /). See README "Events".
---@class ClaudinhoSendCompleteData
---@field file_path string Absolute path Claude received (a directory ends in /)
---@field start_line number? Start line, 0-indexed for Claude, or nil
---@field end_line number? End line, 0-indexed for Claude, or nil
---@field context string? Internal logging tag (e.g. "Claudinho send"); best-effort, may change

-- Terminal configuration
---@class ClaudinhoTerminalConfig
---@field auto_insert boolean? -- auto-enter terminal mode when the plugin opens/focuses the Claude terminal; false keeps Normal mode + scroll position
---@field prompt_suggestions boolean? -- false starts the tabs without Claude's prompt suggestions (default true: untouched)
---@field fix_streamed_paste boolean|"auto"|nil -- work around Neovim <0.12.2 terminal paste fragmentation (#161); "auto" (default) enables only on affected versions

-- Port range configuration
---@class ClaudinhoPortRange
---@field min integer
---@field max integer

-- Server status information
---@class ClaudinhoServerStatus
---@field running boolean
---@field port integer?
---@field client_count integer
---@field clients? table<string, any>

-- Main configuration structure
---@class ClaudinhoConfig
---@field port_range ClaudinhoPortRange
---@field terminal_cmd string|nil
---@field env table<string, string>
---@field log_level ClaudinhoLogLevel
---@field track_selection boolean
---@field focus_after_send boolean
---@field visual_demotion_delay_ms number
---@field connection_wait_delay number
---@field connection_timeout number
---@field diff_opts ClaudinhoDiffOptions
---@field models ClaudinhoModelOption[]
---@field disable_broadcast_debouncing? boolean
---@field enable_broadcast_debouncing_in_tests? boolean
---@field terminal ClaudinhoTerminalConfig?
---@field window ClaudinhoWindowConfig
---@field keymaps ClaudinhoKeymapsConfig
---@field notify boolean Informative notifications (errors and replies always show)
---@field statusline ClaudinhoStatuslineConfig?

---@class ClaudinhoStatuslineConfig
---@field chain_user boolean? -- true (default) runs the user's own statusLine from the relay of each tab; false leaves it unrun

---@class ClaudinhoWindowConfig
---@field layout "right"|"left"|"bottom"|"float"|"tab"
---@field keep_outermost boolean Keep the Claude window the outermost column of the right/left layouts when another window opens on its side
---@field right { width: number, diff_width: number|nil }
---@field left { width: number, diff_width: number|nil }
---@field bottom { height: number }
---@field float { width: number, height: number }
---@field tab_title_max integer

---@class ClaudinhoKeymapsConfig
---@field preset boolean

---@class (partial) PartialClaudinhoConfig: ClaudinhoConfig

-- Options of lockfile.create
---@class ClaudinhoLockfileOpts
---@field ide_name string|nil            -- the `ideName` of the lock file (default "Neovim")
---@field workspace_folders string[]|nil -- the `workspaceFolders` (default: cwd plus the LSP folders)

-- A diff of a tab in the background, waiting for the tab to become active
---@class ClaudinhoPendingDiff
---@field tab_name string
---@field path string
---@field co thread The coroutine of the tool call; resumed with "reject" when the session closes

-- One Claude session: the content of one tab (lua/claudinho/session.lua)
---@class ClaudinhoStartWatch
---@field origin "new"|"tab-restart"
---@field output string[]   -- raw chunks of on_stdout, at most WATCH_BYTES in total (oldest dropped)
---@field bytes integer
---@field started_at integer -- vim.uv.now(), for the debug log

---@class ClaudinhoSession
---@field number integer
---@field cwd string                 -- getcwd() of the window at creation (rules 4 and 8)
---@field base_cmd string            -- config.terminal_cmd or "claude"
---@field state "running"|"exited"
---@field buf integer|nil
---@field job integer|nil
---@field pid integer|nil
---@field exit_code integer|nil
---@field server table|nil           -- ClaudinhoServer of server/init.lua
---@field token string|nil
---@field lock_port integer|nil
---@field settings_path string|nil
---@field data { session_id?: string, model?: string, effort?: string, mode?: string, context?: ClaudinhoContext }
---@field vim_mode string|nil        -- vim.mode of the last status line JSON ("INSERT", "NORMAL"); nil when Claude's vim mode is off
---@field screen_gen integer|nil     -- counts the status line POSTs; a delayed screen reading acts only if its gen is current
---@field title string|nil           -- clean_title of b:term_title
---@field pending_diffs ClaudinhoPendingDiff[]
---@field queue ClaudinhoMentionQueue|nil
---@field closing boolean
---@field config ClaudinhoConfig     -- the configuration the session was made with
---@field format_path (fun(file_path: string): string, boolean)|nil -- for the mention queue
---@field open_args string[]|nil        -- the opening options of `:Claudinho new` (rule 30); nil in a tab opened without them. Memory only
---@field base_argv string[]|nil        -- `new_args.strip(parse_command(base_cmd), open_args, help)`, made once in `session.new`; nil without options
---@field previous_active ClaudinhoSession|nil -- the session that was active before `new`, not its number (rule 18)
---@field watch ClaudinhoStartWatch|nil -- exists from the `jobstart` of a start with `open_args` until the first sign of being ready (or the exit)

-- Where the selection tracking sends its updates: the default server facade or the router of claudinho.sessions
---@class ClaudinhoSelectionRouter
---@field broadcast fun(method: string, params: table?, on_written: function?): boolean

-- The registry of the Claude tabs (lua/claudinho/sessions.lua)
---@class ClaudinhoSessionsState
---@field tabs table<integer, ClaudinhoSession>
---@field active integer|nil
---@field by_server table<integer, integer> -- server id -> tab number
---@field reopen { focused: boolean }|nil -- the window Neovim closed with a wiped buffer comes back after the event

-- The Claude window (lua/claudinho/ui/window.lua)
---@class ClaudinhoWindowState
---@field win integer|nil
---@field tabpage integer|nil
---@field hidden_by_diff boolean -- a diff hid the float; only toggle, open or focus bring it back
---@field closed { buf: integer, focused: boolean }|nil -- the window closed with the buffer Neovim is wiping; read once by `take_closed`

-- Usage limits read from the status line JSON (lua/claudinho/sources/session_data.lua)
---@class ClaudinhoUsageWindow
---@field used number Percentage used, as Claude Code sent it (not rounded, may be above 100)
---@field resets_at number|nil Epoch seconds of the reset

---@class ClaudinhoRateLimits
---@field five_hour ClaudinhoUsageWindow|nil
---@field seven_day ClaudinhoUsageWindow|nil

-- Context window read from the status line JSON (lua/claudinho/sources/session_data.lua)
---@class ClaudinhoContext
---@field tokens number|nil `context_window.total_input_tokens`
---@field size number|nil `context_window.context_window_size`
---@field percent number|nil `context_window.used_percentage`, as it came (not rounded, may be above 100)

-- Screen of the Claude Code TUI (lua/claudinho/sources/tui_screen.lua)
---@class ClaudinhoScreen
---@field prompt "empty"|"text"|nil Nil when the prompt field is not recognized
---@field rows integer|nil Screen rows of the prompt field (the prompt line plus its continuations); nil without a field
---@field clearable boolean The prompt is one row of text with no unsafe marker (`M.UNSAFE_MARKERS`)
---@field vim_insert boolean The footer shows the vim `-- INSERT --` marker
---@field mode string|nil Mode code (`default`, `plan`, ...) or the unknown label as it came; nil when the screen does not decide
---@field mode_line boolean Whether a mode line was found

-- One entry of the `Options:` section of `claude --help`
---@class ClaudinhoCliOption
---@field long string The last `--` name of the entry, e.g. "--allowed-tools", "--model"
---@field names string[] Every name of the entry, in help order, e.g. { "--allowedTools", "--allowed-tools" }
---@field value "none"|"required"|"optional"|"list"
---@field placeholder string|nil e.g. "<model>", "[value]", "<tools...>"
---@field choices string[]|nil From "(choices: ...)", in help order
---@field repeatable boolean `value` is "list", or the description has "(default: [])"
---@field levels string[]|nil Only --effort: the levels listed in its description

-- The interpreted `claude --help`
---@class ClaudinhoCliHelp
---@field options ClaudinhoCliOption[] In help order
---@field by_name table<string, ClaudinhoCliOption> Every name -> its entry

-- The state of the reading of `claude --help` for one command
---@class ClaudinhoCliHelpStatus
---@field state "unread"|"reading"|"ok"|"failed"
---@field count integer|nil Number of entries, when `state` is "ok"
---@field reason string|nil Why the reading failed, when `state` is "failed"

-- Main module state
---@class ClaudinhoState
---@field config ClaudinhoConfig
---@field initialized boolean
---@field removed_found ClaudinhoRemovedOption[]? -- the removed keys the last setup() found in the user's config, for the health check

-- This module only defines types, no runtime functionality
return {}
