-- Origin: coder/claudecode.nvim@d1237072, lua/claudecode/terminal.lua (MIT, see LICENSE)
---@brief [[
--- One Claude session, the content of one tab: its own WebSocket server, lock file, settings file and terminal job.
--- `start` builds all of it or nothing, `restart` starts a session whose process ended, and `close` takes everything
--- down. Nothing here knows about windows or the tab registry: it reports changes to `claudinho.sessions` (`on_change`
--- when the status data changed, `on_exit` when the process ended) when that module exists.
---@brief ]]
---@module 'claudinho.session'

local logger = require("claudinho.logger")

local M = {}

---How long `close` waits for the job to end before it deletes the buffer anyway (neovim/neovim#42508).
M.CLOSE_WAIT_MS = 1000

---Delays of the screen readings that follow a status line POST whose first reading did not decide the mode, in ms from
---the POST.
M.REREAD_MS = { 150, 400, 1000 }

---How long `close` waits for the write queues of the clients to empty, so a rejection reaches them.
M.DRAIN_MS = 200

---How many bytes of the output of a start the watch keeps, the oldest dropped (spec section 3.2).
M.WATCH_BYTES = 8192

---The longest `tail` of a failed start, in characters.
local TAIL_MAX = 300

---@param session ClaudinhoSession
---@return string
local function label(session)
  return "Claude " .. session.number
end

---The text of a failed start (spec section 4).
---@param session ClaudinhoSession
---@param reason string
---@return string
local function start_error(session, reason)
  return "[Claudinho] Could not start " .. label(session) .. ": " .. reason
end

---Tell `claudinho.sessions` about a change. The module comes with the tab registry: without it nothing happens.
---@param method "on_change"|"on_exit"|"on_connect"|"on_start_failed"
---@param session ClaudinhoSession
---@param ... any Further arguments for the method
local function report(method, session, ...)
  local ok, sessions = pcall(require, "claudinho.sessions")
  if ok and type(sessions) == "table" and type(sessions[method]) == "function" then
    sessions[method](session, ...)
  elseif not ok then
    logger.debug("session", "claudinho.sessions is not available:", tostring(sessions))
  end
end

---Builds a no_proxy value that always excludes the loopback hosts, merging the existing values (comma-separated lists,
---nils allowed) in order and without duplicates. Claude must never proxy its loopback IDE connection (issue #70 of
---the upstream).
---@param ... string|nil
---@return string
local function no_proxy_with_loopback(...)
  local entries, seen = {}, {}

  local function add_entry(entry)
    entry = entry:gsub("^%s+", ""):gsub("%s+$", "")
    if entry ~= "" and not seen[entry] then
      seen[entry] = true
      entries[#entries + 1] = entry
    end
  end

  -- select() and not ipairs over {...}, so a nil source does not cut the rest.
  for i = 1, select("#", ...) do
    local value = select(i, ...)
    if type(value) == "string" then
      for entry in value:gmatch("[^,]+") do
        add_entry(entry)
      end
    end
  end
  for _, host in ipairs({ "localhost", "127.0.0.1", "::1" }) do
    add_entry(host)
  end
  return table.concat(entries, ",")
end

---The environment of the process of one tab. It goes only in the `env` of the job, never in `vim.env` (rule 62).
---@param port integer
---@param token string
---@param config table
---@param chain_cmd string|nil The user's statusLine command, for the relay to chain
---@return table<string, string>
local function build_env(port, token, config, chain_cmd)
  local env = {
    CLAUDE_CODE_SSE_PORT = tostring(port),
    ENABLE_IDE_INTEGRATION = "true",
    FORCE_CODE_TERMINAL = "true",
    CLAUDINHO_PORT = tostring(port),
    CLAUDINHO_TOKEN = token,
  }
  -- Before config.env: a user's entry wins, and so does nothing else (the variable beats any settings file).
  if require("claudinho.config").suggestions_off(config) then
    env.CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION = "false"
  end
  env.CLAUDINHO_CHAIN_CMD = chain_cmd or ""
  -- Both always set, so a value inherited from the shell never survives (an empty CHAIN_CMD chains nothing, and an
  -- inherited CHAINED=1 would stop the chain of the whole tab).
  env.CLAUDINHO_CHAINED = ""
  for key, value in pairs(config.env or {}) do
    env[key] = value
  end
  -- Last, after the user's keys: the loopback exclusion must hold whatever the user or the shell set.
  local no_proxy = no_proxy_with_loopback(os.getenv("no_proxy"), os.getenv("NO_PROXY"), env.no_proxy, env.NO_PROXY)
  env.no_proxy = no_proxy
  env.NO_PROXY = no_proxy
  return env
end

---Milliseconds on a monotonic clock, for the debug log only.
---@return integer
local function now_ms()
  local uv = vim.uv or vim.loop
  if uv and uv.now then
    return uv.now()
  end
  return os.time() * 1000
end

---End the watch of the current start: the process gave a sign that it got past its opening dialogs. Only the watch of
---the start that is running ends here, and only once.
---@param session ClaudinhoSession
---@param signal "post"|"screen"|"connect"
local function watch_ready(session, signal)
  local watch = session.watch
  if not watch then
    return
  end
  session.watch = nil
  logger.debug("new", label(session) .. " ready (" .. signal .. ") after " .. (now_ms() - watch.started_at) .. " ms")
end

---Keep a chunk of the output of the process, `M.WATCH_BYTES` at most (the oldest bytes go first).
---@param watch ClaudinhoStartWatch
---@param data string[]
local function watch_store(watch, data)
  local chunk = table.concat(data, "\n")
  if chunk == "" then
    return
  end
  watch.output[#watch.output + 1] = chunk
  watch.bytes = watch.bytes + #chunk
  if watch.bytes > M.WATCH_BYTES then
    local all = table.concat(watch.output):sub(-M.WATCH_BYTES)
    watch.output = { all }
    watch.bytes = #all
  end
end

---Remove the escape sequences and the control characters of a raw terminal text, and split it in lines. A `\r\n`
---is a line end, and a lone `\r` starts the line again when a printable byte follows (a trailing `\r`, or one before an
---escape sequence or another control byte, keeps the line).
---@param text string
---@return string[]
local function plain_lines(text)
  local lines, current = {}, {}
  local pending_cr = false
  local i, n = 1, #text
  while i <= n do
    local byte = text:sub(i, i)
    if byte == "\27" then
      local nxt = text:sub(i + 1, i + 1)
      if nxt == "[" then
        local _, e = text:find("^[0-?]*[ -/]*[@-~]", i + 2)
        i = (e or i + 1) + 1
      elseif nxt == "]" then
        local bel, st = text:find("\7", i + 2, true), text:find("\27\\", i + 2, true)
        if bel and (not st or bel < st) then
          i = bel + 1
        elseif st then
          i = st + 2
        else
          i = n + 1
        end
      elseif nxt == "P" or nxt == "_" or nxt == "^" or nxt == "X" then
        local st = text:find("\27\\", i + 2, true)
        i = st and st + 2 or n + 1
      else
        local _, e = text:find("^[ -/]*[0-~]", i + 1)
        i = (e or i) + 1
      end
    elseif byte == "\n" then
      lines[#lines + 1] = table.concat(current)
      current = {}
      pending_cr = false
      i = i + 1
    elseif byte == "\r" then
      pending_cr = true
      i = i + 1
    elseif byte:byte() < 32 or byte:byte() == 127 then
      i = i + 1
    else
      if pending_cr then
        current = {}
        pending_cr = false
      end
      current[#current + 1] = byte
      i = i + 1
    end
  end
  if #current > 0 then
    lines[#lines + 1] = table.concat(current)
  end
  return lines
end

---The text Claude wrote last, without the TUI: what comes after the last cursor-moving or erasing sequence, without
---escape sequences, as the last 3 non-empty lines joined by a space (spec section 3.2).
---@param raw string|nil
---@return string|nil
function M.output_tail(raw)
  if type(raw) ~= "string" or raw == "" then
    return nil
  end
  local from = 1
  local pos = 1
  while true do
    local _, e = raw:find("\27%[[%d;?]*[ABCDEFGHJKSTdf]", pos)
    if not e then
      break
    end
    from = e + 1
    pos = e + 1
  end
  local kept = {}
  for _, line in ipairs(plain_lines(raw:sub(from))) do
    line = line:gsub("^%s+", ""):gsub("%s+$", "")
    if line ~= "" then
      kept[#kept + 1] = line
    end
  end
  if #kept == 0 then
    return nil
  end
  local first = math.max(1, #kept - 2)
  local text = table.concat(kept, " ", first, #kept)
  -- Characters, not bytes: count the lead bytes, and cut at one so no multibyte sequence is split.
  local chars = 0
  for _ in text:gmatch("[^\128-\191]") do
    chars = chars + 1
  end
  if chars > TAIL_MAX then
    local seen, at = 0, #text
    while at > 0 do
      local b = text:byte(at)
      if b < 128 or b >= 192 then
        seen = seen + 1
        if seen == TAIL_MAX then
          break
        end
      end
      at = at - 1
    end
    text = "..." .. text:sub(at)
  end
  return text
end

---A new session, not started. Its folder is the current folder of the window, fixed from now on (rules 4 and 8).
---@param number integer
---@param config table The plugin configuration
---@param opts { format_path: (fun(file_path: string): string, boolean)|nil, open_args: string[]|nil, help: ClaudinhoCliHelp|nil }|nil
---@return ClaudinhoSession
function M.new(number, config, opts)
  local base_cmd = config.terminal_cmd
  if type(base_cmd) ~= "string" or base_cmd == "" then
    base_cmd = "claude"
  end
  local open_args = opts and opts.open_args or nil
  local base_argv
  if open_args ~= nil then
    -- Once: the options the tab sets leave the configured command (rule 5).
    base_argv =
      require("claudinho.new_args").strip(require("claudinho.utils").parse_command(base_cmd), open_args, opts.help)
  end
  return {
    number = number,
    cwd = vim.fn.getcwd(),
    base_cmd = base_cmd,
    state = "exited",
    data = {},
    pending_diffs = {},
    closing = false,
    config = config,
    format_path = opts and opts.format_path or nil,
    open_args = open_args,
    base_argv = base_argv,
  }
end

---Stop the server, remove the lock file and the settings file of a session, and forget them. Each step is safe to
---repeat.
---@param session ClaudinhoSession
local function release(session)
  local server = session.server
  session.server = nil
  if server then
    local ok, err = pcall(server.stop, server)
    if not ok then
      logger.error("session", "Failed to stop the server of " .. label(session) .. ": " .. tostring(err))
    end
  end

  local port = session.lock_port
  session.lock_port = nil
  if port then
    local removed, err = require("claudinho.lockfile").remove(port)
    if not removed then
      logger.debug("session", "Lock file of " .. label(session) .. " not removed:", tostring(err))
    end
  end

  if port then
    pcall(require("claudinho.sources.relay").remove_lock, port)
  end

  require("claudinho.session_settings").remove(session)
  session.token = nil
end

---Read the mode line of the terminal buffer of the session and keep it in `session.data.mode`. A read that fails or
---does not decide changes nothing.
---@param session ClaudinhoSession
---@return boolean changed
---@return boolean decided
local function read_mode(session)
  local ok, screen = pcall(function()
    return require("claudinho.sources.tui_screen").read(session.buf)
  end)
  if not ok or type(screen) ~= "table" or screen.mode == nil then
    logger.debug(
      "status",
      label(session) .. " screen read: prompt",
      ok and type(screen) == "table" and tostring(screen.prompt) or "none",
      "mode code none"
    )
    return false, false
  end
  logger.debug("status", label(session) .. " screen read: prompt", tostring(screen.prompt), "mode code", screen.mode)
  if session.data.mode ~= screen.mode then
    session.data.mode = screen.mode
    return true, true
  end
  return false, true
end

---Read the screen again after the delays of `M.REREAD_MS`, until one reading decides. A newer POST (another `gen`), a
---closing session or an ended process drops the reading.
---@param session ClaudinhoSession
local function schedule_rereads(session)
  local gen = session.screen_gen
  local done = false
  for _, delay in ipairs(M.REREAD_MS) do
    vim.defer_fn(function()
      if done or session.screen_gen ~= gen or session.closing or session.state ~= "running" then
        return
      end
      local changed, decided = read_mode(session)
      if decided then
        done = true
      end
      if changed then
        report("on_change", session)
      end
    end, delay)
  end
end

---Merge what a POST brought into `session.data`. A field the POST did not carry keeps its old value (rule 52). A
---status line POST also carries the vim mode, the usage limits and the context window: `session.data.context` is
---replaced whole when the POST carries a usable `context_window`. It also makes the session read its own screen for
---the permission mode.
---@param session ClaudinhoSession
---@param kind "statusline"|"hook"
---@param body string
local function apply_post(session, kind, body)
  if session.closing then
    return
  end
  local session_data = require("claudinho.sources.session_data")
  local decoded = session_data.decode(body)
  if not decoded then
    return
  end
  local fields = kind == "hook" and session_data.from_hook(decoded) or session_data.from_statusline(decoded)
  local changed = false
  for _, key in ipairs({ "session_id", "model", "effort", "mode" }) do
    local value = fields[key]
    if value ~= nil and session.data[key] ~= value then
      session.data[key] = value
      changed = true
    end
  end

  local decided = true
  if kind == "statusline" then
    -- Not part of `session.data`: it is not status, and nil (vim mode off) is a value.
    if session.vim_mode ~= fields.vim_mode then
      session.vim_mode = fields.vim_mode
      changed = true
    end
    if fields.rate_limits ~= nil then
      changed = require("claudinho.usage").update(fields.rate_limits) or changed
    end
    -- An invalid field in the new POST becomes nil; an absent `context_window` keeps the old value.
    if fields.context ~= nil and not session_data.same_context(session.data.context, fields.context) then
      session.data.context = fields.context
      changed = true
    end
    session.screen_gen = (session.screen_gen or 0) + 1
    local screen_changed
    screen_changed, decided = read_mode(session)
    changed = screen_changed or changed
  end

  if changed then
    report("on_change", session)
  end
  if not decided then
    schedule_rereads(session)
  end
end

---The process of the session ended without `close`.
---@param session ClaudinhoSession
---@param job integer
---@param code integer
local function handle_exit(session, job, code)
  if session.closing or session.job ~= job then
    return
  end
  session.state = "exited"
  session.exit_code = code
  session.job = nil
  session.pid = nil
  if session.queue then
    session.queue:clear()
  end
  -- A diff that waits for the tab to become active has no client to answer any more: it is dropped. The open ones
  -- close with the client (the server's own cleanup), and `stop` closes what that left.
  session.pending_diffs = {}
  release(session)
  local watch = session.watch
  if watch then
    -- Gone before any sign of being ready: the start failed (rule 18).
    session.watch = nil
    logger.debug("new", label(session) .. " exited before ready with code " .. tostring(code))
    report("on_start_failed", session, {
      origin = watch.origin,
      code = code,
      tail = M.output_tail(table.concat(watch.output)),
    })
    return
  end
  report("on_exit", session)
end

---A key typed in an ended terminal must not close its buffer (rule 39): a terminal buffer with no process starts no
---terminal mode. A terminal that ends while in terminal mode leaves it at once (TermClose), before any key arrives.
---@param session ClaudinhoSession
---@param buf integer
local function guard_ended_terminal(session, buf)
  local group = vim.api.nvim_create_augroup("ClaudinhoSession", { clear = false })
  vim.api.nvim_create_autocmd("TermClose", {
    group = group,
    buffer = buf,
    callback = function()
      if
        session.buf == buf
        and vim.api.nvim_get_current_buf() == buf
        and vim.api.nvim_get_mode().mode:sub(1, 1) == "t"
      then
        vim.cmd.stopinsert()
      end
    end,
  })
  vim.api.nvim_create_autocmd("TermEnter", {
    group = group,
    buffer = buf,
    callback = function()
      if session.state == "exited" and session.buf == buf then
        vim.schedule(function()
          if vim.api.nvim_get_current_buf() == buf then
            vim.cmd.stopinsert()
          end
        end)
      end
    end,
  })
end

---Start the session: the server, the lock file, the settings file, the buffer and the job, or nothing at all. On
---failure everything that was made is undone, in the inverse order, and the session is as before.
---@param session ClaudinhoSession
---@param extra_args string|string[]|nil Arguments for the command: a shell-escaped string (split into words), or a list of words that reach the command as they are
---@param opts { origin: "new"|"tab-restart"|nil }|nil `origin` tells `on_start_failed` which start failed (default `new`)
---@return boolean ok
---@return string|nil error
function M.start(session, extra_args, opts)
  local lockfile = require("claudinho.lockfile")
  local utils = require("claudinho.utils")
  local config = session.config

  local argv = session.base_argv or utils.parse_command(session.base_cmd)
  if #argv == 0 or vim.fn.executable(argv[1]) ~= 1 then
    return false, start_error(session, "'" .. tostring(argv[1] or session.base_cmd) .. "' is not executable")
  end

  -- What was made so far, undone in the inverse order by `undo`.
  local made = { server = nil, lock_port = nil, settings = false, buf = nil, job = nil }

  local function undo(reason)
    if made.job then
      pcall(vim.fn.jobstop, made.job)
    end
    if made.buf and vim.api.nvim_buf_is_valid(made.buf) then
      pcall(vim.api.nvim_buf_delete, made.buf, { force = true })
    end
    if made.settings then
      require("claudinho.session_settings").remove(session)
    end
    if made.lock_port then
      lockfile.remove(made.lock_port)
    end
    if made.server then
      pcall(made.server.stop, made.server)
    end
    session.token = nil
    session.watch = nil
    return false, reason
  end

  local token_ok, token = pcall(lockfile.generate_auth_token)
  if not token_ok then
    return false, start_error(session, tostring(token))
  end

  local server = require("claudinho.server.init").new({
    on_open = function(client)
      -- The handshake runs in a libuv callback.
      vim.schedule(function()
        if session.closing then
          return
        end
        watch_ready(session, "connect")
        -- The selection and the queued @-mentions are independent notifications to Claude: each waits
        -- connection_wait_delay on its own, and the order between them is not guaranteed.
        report("on_connect", session, client)
        if session.queue then
          session.queue:on_open()
        end
      end)
    end,
    on_post = function(kind, body)
      -- The route answers inside the libuv callback; the state changes on the main loop.
      vim.schedule(function()
        watch_ready(session, "post")
        apply_post(session, kind, body)
      end)
    end,
  })
  local started, port = server:start(config, token)
  if not started then
    return false, start_error(session, tostring(port))
  end
  made.server = server
  -- A started server answers with its port; the error text is only for a failed start.
  ---@cast port integer

  local lock_ok, lock_result = lockfile.create(port, token, {
    ide_name = "Neovim (Claudinho " .. session.number .. ")",
    workspace_folders = lockfile.get_workspace_folders(session.cwd),
  })
  if not lock_ok then
    return undo(start_error(session, tostring(lock_result)))
  end
  made.lock_port = port

  -- The user's statusLine, resolved once per start (a restart resolves again); the relay runs it after posting.
  local chained
  local statusline_config = config.statusline
  if type(statusline_config) ~= "table" or statusline_config.chain_user ~= false then
    local resolved_ok, resolved = pcall(require("claudinho.user_statusline").resolve, session.cwd)
    chained = resolved_ok and type(resolved) == "table" and resolved or nil
  end

  local settings_path, settings_err = require("claudinho.session_settings").write(session, {
    prompt_suggestions = not require("claudinho.config").suggestions_off(config),
    refresh_interval = chained and chained.refresh_interval or nil,
  })
  if not settings_path then
    return undo(start_error(session, tostring(settings_err)))
  end
  made.settings = true

  -- The command is run without a shell, so a bracketed model alias such as `opus[1m]` reaches Claude as it is.
  local cmd = {}
  for _, word in ipairs(argv) do
    table.insert(cmd, word)
  end
  table.insert(cmd, "--settings")
  table.insert(cmd, settings_path)
  if type(extra_args) == "table" then
    for _, word in ipairs(extra_args) do
      table.insert(cmd, word)
    end
  elseif extra_args and extra_args ~= "" then
    for _, word in ipairs(utils.parse_command(extra_args)) do
      table.insert(cmd, word)
    end
  end

  if session.open_args then
    for _, word in ipairs(session.open_args) do
      table.insert(cmd, word)
    end
    -- Debug log only: the argv can carry user text, and nothing here goes to disk (spec section 9).
    logger.debug("new", label(session) .. " argv:", vim.inspect(cmd))
  end

  local buf = vim.api.nvim_create_buf(false, false)
  made.buf = buf
  vim.bo[buf].bufhidden = "hide"
  vim.b[buf].claudinho_session = session.number

  local job
  local job_opts = {
    term = true,
    cwd = session.cwd,
    env = build_env(port, token, config, chained and chained.command or nil),
    on_exit = function(job_id, code)
      vim.schedule(function()
        handle_exit(session, job_id, code)
      end)
    end,
  }
  if session.open_args ~= nil then
    -- Only a start with opening options is watched: one that has no `open_args` is the start of today (rule 19).
    local watch = {
      origin = opts and opts.origin or "new",
      output = {},
      bytes = 0,
      started_at = now_ms(),
    }
    session.watch = watch
    job_opts.on_stdout = function(_, data)
      if session.watch == watch then
        watch_store(watch, data)
      end
    end
    local reading = false
    pcall(vim.api.nvim_buf_attach, buf, false, {
      on_lines = function()
        if session.watch ~= watch then
          return true
        end
        if reading then
          return nil
        end
        reading = true
        vim.schedule(function()
          reading = false
          if session.watch ~= watch then
            return
          end
          local ok, screen = pcall(function()
            return require("claudinho.sources.tui_screen").read(buf)
          end)
          if ok and type(screen) == "table" and screen.prompt ~= nil then
            watch_ready(session, "screen")
          end
        end)
      end,
    })
  end
  -- pcall runs inside the callback, because nvim_buf_call wraps a raised error with a traceback.
  local call_ok, call_err = pcall(vim.api.nvim_buf_call, buf, function()
    local job_ok, result = pcall(vim.fn.jobstart, cmd, job_opts)
    job = job_ok and result or nil
    if not job_ok then
      error(tostring(result), 0)
    end
  end)
  if not call_ok then
    return undo(start_error(session, tostring(call_err)))
  end
  if type(job) ~= "number" or job <= 0 then
    return undo(start_error(session, "the command did not start"))
  end
  made.job = job
  if not vim.api.nvim_buf_is_valid(buf) then
    made.buf = nil
    return undo(start_error(session, "its buffer was deleted while it started"))
  end

  vim.bo[buf].filetype = "claudinho"
  guard_ended_terminal(session, buf)

  local pid_ok, pid = pcall(vim.fn.jobpid, job)
  session.buf = buf
  session.job = job
  session.pid = pid_ok and pid or nil
  session.exit_code = nil
  session.state = "running"
  session.server = server
  session.token = token
  session.lock_port = port
  local Queue = require("claudinho.mention_queue")
  session.queue = Queue.new({
    server = server --[[@as ClaudinhoMentionServer]],
    config = config,
    format_path = session.format_path,
  })
  logger.debug("session", label(session) .. " started on port " .. tostring(port) .. ", job " .. tostring(job))
  return true
end

---Start again a session whose process ended, with the same number and folder, and a new server, token, port, lock file
---and settings file. With a session id from the status data, Claude resumes it.
---@param session ClaudinhoSession
---@return boolean ok
---@return string|nil error
function M.restart(session)
  if session.state ~= "exited" then
    return false, label(session) .. " is still running"
  end
  -- The suggestions key follows the current configuration; the other per-session keys stay as they were.
  local terminal = vim.tbl_extend("force", type(session.config.terminal) == "table" and session.config.terminal or {}, {
    prompt_suggestions = not require("claudinho.config").suggestions_off(require("claudinho.config").current()),
  })
  session.config = vim.tbl_extend("force", session.config, { terminal = terminal })
  local old_buf = session.buf
  local session_id = session.data.session_id
  -- One argv word: `--resume` takes an optional value, so a separate word could be read as a flag.
  local extra = session_id and { "--resume=" .. session_id } or nil
  local ok, err = M.start(session, extra, { origin = "tab-restart" })
  if not ok then
    return false, err
  end
  -- The new buffer takes the old one's place in every window, and the old one goes after the new job runs.
  if old_buf and old_buf ~= session.buf and vim.api.nvim_buf_is_valid(old_buf) then
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      if vim.api.nvim_win_get_buf(win) == old_buf then
        pcall(vim.api.nvim_win_set_buf, win, session.buf)
      end
    end
    pcall(vim.api.nvim_buf_delete, old_buf, { force = true })
  end
  return true
end

---Close the session: reject its diffs, stop the job, the server and the files, and delete the buffer. Calling it again
---does nothing.
---@param session ClaudinhoSession
---@param reason string|nil Why it closes, for the log and for the diffs
---@param opts { buf_gone: boolean }|nil `buf_gone`: Neovim is already deleting the buffer, so it is not deleted again
function M.close(session, reason, opts)
  local buf_gone = opts ~= nil and opts.buf_gone == true
  if session.closing then
    return
  end
  session.closing = true
  session.watch = nil
  reason = reason or "session closed"

  -- The diffs that wait for the tab to become active answer "reject" now (rule 34).
  local ok_sessions, sessions = pcall(require, "claudinho.sessions")
  if ok_sessions and type(sessions.reject_waiting) == "function" then
    sessions.reject_waiting(session)
  end

  -- The open diffs: rejected through their client, then the write queues empty so the answers leave.
  local server = session.server
  if server then
    local diff = package.loaded["claudinho.diff"]
    if diff then
      for _, client in ipairs(server:get_status().clients or {}) do
        if client.handshake_complete then
          diff.close_diffs_for_client(client.id, reason)
        end
      end
    end
    server:drain(M.DRAIN_MS)
  end

  if session.queue then
    session.queue:clear()
  end

  local buf, job = session.buf, session.job
  if buf_gone then
    -- The buffer goes anyway: the job is stopped with no wait and no second delete (E937). The neovim/neovim#42508
    -- wait below protects a delete of ours; Neovim is already deleting the buffer, so there is none to protect.
    if job then
      pcall(vim.fn.jobstop, job)
    end
  elseif job and buf and vim.api.nvim_buf_is_valid(buf) then
    -- Deleting a terminal buffer while a write to its job is pending hangs Neovim (neovim/neovim#42508), so the
    -- delete waits for the job to end. jobstop gives 0 for a job that already ended: TermClose has run then.
    local ended = false
    vim.api.nvim_create_autocmd("TermClose", {
      buffer = buf,
      once = true,
      callback = function()
        ended = true
      end,
    })
    if vim.fn.jobstop(job) == 1 then
      vim.wait(M.CLOSE_WAIT_MS, function()
        return ended or not vim.api.nvim_buf_is_valid(buf)
      end, 10)
    end
  end
  session.job = nil
  session.pid = nil
  session.state = "exited"

  release(session)

  session.buf = nil
  if not buf_gone and buf and vim.api.nvim_buf_is_valid(buf) then
    pcall(vim.api.nvim_buf_delete, buf, { force = true })
  end
  logger.debug("session", label(session) .. " closed:", reason)
end

return M
