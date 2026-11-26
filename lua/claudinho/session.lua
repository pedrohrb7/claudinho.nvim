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
---@param method "on_change"|"on_exit"|"on_connect"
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

---A new session, not started. Its folder is the current folder of the window, fixed from now on (rules 4 and 8).
---@param number integer
---@param config table The plugin configuration
---@param opts { format_path: (fun(file_path: string): string, boolean)|nil }|nil
---@return ClaudinhoSession
function M.new(number, config, opts)
  local base_cmd = config.terminal_cmd
  if type(base_cmd) ~= "string" or base_cmd == "" then
    base_cmd = "claude"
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
---status line POST also carries the vim mode and the usage limits, and makes the session read its own screen for the
---permission mode.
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
---@return boolean ok
---@return string|nil error
function M.start(session, extra_args)
  local lockfile = require("claudinho.lockfile")
  local utils = require("claudinho.utils")
  local config = session.config

  local argv = utils.parse_command(session.base_cmd)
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
  local ok, err = M.start(session, extra)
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
