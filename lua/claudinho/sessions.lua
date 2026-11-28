---@brief [[
--- The Claude tabs: the registry of sessions, which one is active, who a selection or a client belongs to, and how
--- they all end. A tab is a `claudinho.session`; this module owns the numbers, the active tab and the order of the
--- bar, and tells the window to redraw. It does not draw anything itself.
---@brief ]]
---@module 'claudinho.sessions'

local logger = require("claudinho.logger")
local notify = require("claudinho.notify")

local M = {}

---@type ClaudinhoSessionsState
M.state = { tabs = {}, active = nil, by_server = {}, reopen = nil }

local AUGROUP = "ClaudinhoSessions"

---The reply of a command that needs a tab when there is none.
M.NO_TABS = "No Claude tabs open"

---The reply of a send to a tab whose process ended (spec section 4).
---@param s ClaudinhoSession
---@return string
function M.exited_message(s)
  return ("Claude %d has exited; run :Claudinho tab-restart %d"):format(s.number, s.number)
end

---@param n integer
---@return string
local function label(n)
  return "Claude " .. n
end

---The window module (Task 10). Without it nothing is drawn.
---@return table|nil
local function window()
  local ok, win = pcall(require, "claudinho.ui.window")
  if ok and type(win) == "table" then
    return win
  end
  return nil
end

---Ask the window to draw the bar and the status line again. The window knows whether it is visible.
local function redraw()
  local win = window()
  if win and type(win.refresh) == "function" then
    win.refresh()
  end
end

---The tab numbers, in order.
---@return integer[]
function M.numbers()
  local list = {}
  for n in pairs(M.state.tabs) do
    list[#list + 1] = n
  end
  table.sort(list)
  return list
end

---@return integer The lowest number from 1 that no tab has
local function free_number()
  local n = 1
  while M.state.tabs[n] do
    n = n + 1
  end
  return n
end

---The path format of an @-mention, as the plugin does it, read when used because setup and tests replace it.
---@param file_path string
---@return string formatted
---@return boolean is_dir
local function format_path(file_path)
  local plugin = package.loaded["claudinho"]
  if type(plugin) == "table" and type(plugin._format_path_for_at_mention) == "function" then
    return plugin._format_path_for_at_mention(file_path)
  end
  return file_path, false
end

---Map the server of a tab to its number, so a client is found back (rule 63).
---@param s ClaudinhoSession
local function register_server(s)
  for id, n in pairs(M.state.by_server) do
    if n == s.number then
      M.state.by_server[id] = nil
    end
  end
  if s.server and s.server.id ~= nil then
    M.state.by_server[s.server.id] = s.number
  end
end

---@param s ClaudinhoSession
---@return boolean
local function owns(s)
  return type(s) == "table" and M.state.tabs[s.number] == s
end

---Resume the coroutine of a waiting diff. The tool call it belongs to has already been answered "deferred" by the
---server, so when the handler ends on this resume (a rejected diff, or a diff that resolved at once) the response goes
---out through the sender the server left for it. A handler that yields again waits for the user, as `openDiff` does.
---@param co thread
---@param verdict "open"|"reject"
---@return boolean ok
---@return any err
local function resume_waiting(co, verdict)
  local ok, value, err = coroutine.resume(co, verdict)
  if coroutine.status(co) == "dead" then
    local senders = _G.claudinho_deferred_responses
    local key = tostring(co)
    local send = type(senders) == "table" and senders[key] or nil
    if send then
      senders[key] = nil
      local response = require("claudinho.tools.init").build_response(ok, value, err)
      send(response.error and response or response.result)
    end
  end
  return ok, ok and nil or value
end

---Answer "reject" to the diffs of a tab that wait for it to become active, and forget them. The answers leave through
---the senders the server kept for them.
---@param s ClaudinhoSession
---@return integer count
function M.reject_waiting(s)
  local waiting = s.pending_diffs
  s.pending_diffs = {}
  local count = 0
  for _, pending in ipairs(waiting) do
    if type(pending.co) == "thread" and coroutine.status(pending.co) == "suspended" then
      local ok, err = resume_waiting(pending.co, "reject")
      if ok then
        count = count + 1
      else
        logger.error("sessions", "A waiting diff of " .. label(s.number) .. " failed to reject: " .. tostring(err))
      end
    end
  end
  return count
end

---Resume, in the order they arrived, the diffs that waited for this tab to become active (rule 31).
---@param s ClaudinhoSession
local function open_pending(s)
  while s.pending_diffs[1] do
    local pending = table.remove(s.pending_diffs, 1)
    if type(pending.co) == "thread" and coroutine.status(pending.co) == "suspended" then
      local ok, err = resume_waiting(pending.co, "open")
      if not ok then
        logger.error("sessions", "A pending diff of " .. label(s.number) .. " failed to open: " .. tostring(err))
      end
    end
  end
end

---What a tab that became the active one gets: the selection goes to it, its waiting diffs open, the bar is drawn again.
---@param s ClaudinhoSession
---@param changed boolean The active tab was another one
local function activated(s, changed)
  if changed then
    -- A module that is not loaded has no selection to send.
    local selection = package.loaded["claudinho.selection"]
    if type(selection) == "table" and type(selection.resend_latest) == "function" then
      selection.resend_latest()
    end
  end
  open_pending(s)
  redraw()
end

---Make a tab the active one: the selection goes to it, its waiting diffs open, the bar is drawn again.
---@param n integer
local function set_active(n)
  local s = M.state.tabs[n]
  local previous = M.state.active
  M.state.active = n
  activated(s, previous ~= n)
end

---Show the window again after Neovim closed it together with the buffer of the active tab (see `M.close`), with
---whatever tab is active now. The window comes first, without the cursor, so a diff that opens finds it (a float hides
---under a diff, rule 25); then the waiting diffs of that tab open. The cursor goes to the window, and the terminal mode
---starts, only when it was there, no diff took it and the window is still visible.
local function reopen_window()
  local reopen = M.state.reopen
  if not reopen then
    return
  end
  local s = M.active()
  if not s then
    M.state.reopen = nil
    return
  end
  -- A tab that is closing (this ran inside the wait of its close): its close schedules this again.
  if s.closing then
    return
  end
  M.state.reopen = nil
  local win = window()
  local before = vim.api.nvim_get_current_win()
  local can_show = win ~= nil and type(win.show) == "function"
  if can_show then
    win.show({ focus = false })
  end
  activated(s, true)
  if
    can_show
    and reopen.focused
    and vim.api.nvim_get_current_win() == before
    and type(win.is_visible) == "function"
    and win.is_visible()
  then
    win.show({ focus = true })
  end
end

---Start a new tab with the lowest free number, in the current folder of the window. On success it becomes the active
---tab and the window shows it. On failure nothing is left and the error is shown.
---@param extra_args string|nil Arguments for the command, with a leading space, already shell-escaped
---@param opts { open_args: string[]|nil, help: ClaudinhoCliHelp|nil }|nil The opening options of the tab (already validated)
---@return ClaudinhoSession|nil session
---@return string|nil error
function M.new(extra_args, opts)
  local n = free_number()
  local s = require("claudinho.session").new(n, require("claudinho.config").current(), {
    format_path = format_path,
    open_args = opts and opts.open_args or nil,
    help = opts and opts.help or nil,
  })
  local ok, err = require("claudinho.session").start(s, extra_args)
  if not ok then
    err = err or ("Could not start " .. label(n))
    notify.error(err)
    return nil, err
  end
  M.state.tabs[n] = s
  register_server(s)
  s.previous_active = M.state.tabs[M.state.active]
  set_active(n)
  local win = window()
  if win and type(win.show) == "function" then
    win.show({ focus = true })
  end
  if s.open_args then
    local warning = require("claudinho.new_args").mode_warning(n, s.open_args)
    if warning then
      notify.reply(warning)
    end
  end
  return s
end

---Make tab `n` the active one.
---@param n integer
---@return boolean ok
---@return string|nil error
function M.activate(n)
  if not M.state.tabs[n] then
    local err = "No " .. label(tonumber(n) or 0)
    notify.reply(err)
    return false, err
  end
  if M.state.active == n then
    redraw()
    return true
  end
  set_active(n)
  return true
end

---Make the tab after (`step` 1) or before (`step` -1) the active one active, going round. With one tab or none, nothing.
---@param step integer
local function move(step)
  local list = M.numbers()
  if #list <= 1 then
    return
  end
  local index = 1
  for i, n in ipairs(list) do
    if n == M.state.active then
      index = i
      break
    end
  end
  set_active(list[(index - 1 + step) % #list + 1])
end

function M.next()
  move(1)
end

function M.prev()
  move(-1)
end

---Close tab `n`: its diffs, process, server and files end, and the bar loses it. The tab with the next higher number
---becomes active, else the next lower one; with none left the window closes.
---@param n integer
---@param opts { buf_gone: boolean, prefer: integer|nil }|nil `buf_gone`: the buffer is already being deleted
---(BufDelete, BufWipeout); `prefer`: the tab that takes over when it exists and is not `n`, instead of the neighbour
---@return boolean ok
---@return string|nil error
function M.close(n, opts)
  local s = M.state.tabs[n]
  if not s then
    local err = "No " .. label(tonumber(n) or 0)
    notify.reply(err)
    return false, err
  end
  if s.closing then
    return true
  end
  -- The neighbour that takes over: the next higher number, else the next lower one.
  local after, before
  for _, number in ipairs(M.numbers()) do
    if number > n and not after then
      after = number
    elseif number < n then
      before = number
    end
  end
  local next_active = after or before
  local prefer = opts and opts.prefer
  if type(prefer) == "number" and prefer ~= n and M.state.tabs[prefer] then
    next_active = prefer
  end

  -- The window stops showing the buffer that is about to go, and shows the neighbour's.
  local win = window()
  -- Neovim closed the window before it fired the event when it showed this buffer: read that before anything asks for
  -- it. A reopening that is still waiting (another tab of the same command went first) counts as well, whichever way
  -- this tab closes.
  local gone
  if M.state.active == n and win then
    local record = opts and opts.buf_gone and type(win.take_closed) == "function" and win.take_closed(s.buf) or nil
    local waiting = M.state.reopen
    if record or waiting then
      gone = { focused = (record and record.focused or waiting and waiting.focused) == true }
    end
  end
  if win and type(win.release) == "function" and M.state.active == n then
    local neighbour = next_active and M.state.tabs[next_active]
    win.release(s.buf, neighbour and neighbour.buf or nil)
  end

  require("claudinho.session").close(s, "tab closed", opts)
  M.state.tabs[n] = nil
  for id, number in pairs(M.state.by_server) do
    if number == n then
      M.state.by_server[id] = nil
    end
  end

  if M.state.active == n then
    if next_active and gone then
      -- Neovim closed the window before the event, so there is nothing to give to the neighbour here. The window is
      -- shown again after the event, once the registry has settled, and before the waiting diffs of the neighbour
      -- open (they find the window, as after a tab switch). Which tab is active then decides what it shows.
      M.state.active = next_active
      M.state.reopen = gone
      vim.schedule(reopen_window)
    elseif next_active then
      set_active(next_active)
    else
      M.state.active = nil
      M.state.reopen = nil
      if win and type(win.close) == "function" then
        win.close()
      end
    end
  else
    redraw()
  end
  return true
end

---Start again a tab whose process ended.
---@param n integer|nil
---@return boolean ok
---@return string|nil error
function M.restart(n)
  if type(n) ~= "number" then
    local err = "tab-restart needs a tab number"
    notify.reply(err)
    return false, err
  end
  local s = M.state.tabs[n]
  if not s then
    local err = "No " .. label(n)
    notify.reply(err)
    return false, err
  end
  -- The new buffer takes the old one's place in the window, which `winfixbuf` would refuse.
  local win = window()
  if win and type(win.unlock) == "function" then
    win.unlock()
  end
  local had_session = s.data ~= nil and s.data.session_id ~= nil
  local ok, err = require("claudinho.session").restart(s)
  if not ok then
    redraw()
    err = err or ("Could not start " .. label(n))
    if s.state == "running" then
      notify.reply(err)
    else
      notify.error(err)
    end
    return false, err
  end
  register_server(s)
  redraw()
  if s.open_args then
    local warning = require("claudinho.new_args").mode_warning(n, s.open_args)
    if warning then
      notify.reply(warning)
    end
  end
  if not had_session then
    notify.reply(label(n) .. ": no session to resume, started a new one")
  end
  return true
end

---Answer "reject" to the diffs that wait for a tab to become active, in every tab. The open diffs are not touched.
---@param _reason string|nil Why, for the caller's log
---@return integer count
function M.reject_all_pending(_reason)
  local count = 0
  for _, n in ipairs(M.numbers()) do
    count = count + M.reject_waiting(M.state.tabs[n])
  end
  if count > 0 then
    redraw()
  end
  return count
end

---Decide what an `openDiff` of a client does now (rules 31 and 32). A client of the active tab, or of no tab, goes on
---at once. A client of a tab in the background is put in the tab's list, the bar marks it, one notification says so,
---and the tool call waits (it must run in a coroutine) until the tab is activated ("open") or the diff is dropped
---("reject").
---@param client table|nil
---@param params { tab_name: string, new_file_path: string }
---@return "open"|"reject" verdict
function M.gate_diff(client, params)
  local s = M.for_client(client)
  if not s or M.state.active == s.number or s.closing then
    return "open"
  end
  local co, is_main = coroutine.running()
  if not co or is_main then
    return "open"
  end
  local path = params.new_file_path
  s.pending_diffs[#s.pending_diffs + 1] = { tab_name = params.tab_name, path = path, co = co }
  notify.info(("%s: pending diff for %s"):format(label(s.number), vim.fn.fnamemodify(path, ":~:.")))
  redraw()
  return coroutine.yield() == "reject" and "reject" or "open"
end

---Reject every diff, open and waiting, and wait for the answers to leave the servers. The sessions stay alive.
---@param reason string
local function reject_diffs(reason)
  local diff = package.loaded["claudinho.diff"]
  if type(diff) == "table" and type(diff.close_pending_diffs) == "function" then
    diff.close_pending_diffs(reason)
  end
  M.reject_all_pending(reason)
  local drain_ms = require("claudinho.session").DRAIN_MS
  for _, n in ipairs(M.numbers()) do
    local server = M.state.tabs[n].server
    if server then
      server:drain(drain_ms)
    end
  end
end

---End every tab: the diffs are rejected, the servers drained, the sessions closed and the window closed. It touches
---only the tabs of this module (rule 61).
function M.kill_all()
  reject_diffs("all tabs closed")
  -- The window lets go of the buffer it shows first: a buffer fixed to a window would stop its deletion.
  local win = window()
  local active = M.active()
  if win and active and type(win.release) == "function" then
    win.release(active.buf, nil)
  end
  local session = require("claudinho.session")
  for _, n in ipairs(M.numbers()) do
    session.close(M.state.tabs[n], "all tabs closed")
  end
  M.state.tabs = {}
  M.state.by_server = {}
  M.state.active = nil
  M.state.reopen = nil
  if win and type(win.close) == "function" then
    win.close()
  end
end

---@return ClaudinhoSession|nil The active tab
function M.active()
  if M.state.active then
    return M.state.tabs[M.state.active]
  end
  return nil
end

---The tab that owns the server a client connected to. A client from outside, connected through `/ide`, counts as the
---tab's (rule 63).
---@param client table|nil
---@return ClaudinhoSession|nil
function M.for_client(client)
  local server = require("claudinho.server.init").for_client(client)
  if not server then
    return nil
  end
  local n = M.state.by_server[server.id]
  return n and M.state.tabs[n] or nil
end

---The status data of a tab changed.
---@param s ClaudinhoSession
function M.on_change(s)
  if owns(s) then
    redraw()
  end
end

---The Claude of a tab completed its handshake. Rule 30: the Claude of the active tab gets the latest selection, once it
---is ready (connection_wait_delay ms after its handshake, as for the @-mentions), and only that client. Whether the tab
---is active is decided when the delay ends, so a tab activated inside the delay gets it then (the activation sent one
---before Claude was ready: the duplicate is accepted). A tab that stays in the background gets nothing (rule 29) until
---it is activated.
---@param s ClaudinhoSession
---@param client table The client that connected
function M.on_connect(s, client)
  if not owns(s) or s.state ~= "running" or not s.server or type(client) ~= "table" then
    return
  end
  local server = s.server
  local delay = require("claudinho.config").current().connection_wait_delay or 0
  local wait = math.max(0, (client.connected_at or vim.loop.now()) + delay - vim.loop.now())
  vim.defer_fn(function()
    if s.closing or s.server ~= server or not owns(s) or s ~= M.active() or client.state ~= "connected" then
      return
    end
    local selection = package.loaded["claudinho.selection"]
    local latest = type(selection) == "table" and selection.latest_for_connect and selection.latest_for_connect()
    if latest then
      server:send(client, "selection_changed", latest)
    end
  end, wait)
end

---The process of a tab ended without `close`.
---@param s ClaudinhoSession
function M.on_exit(s)
  if not owns(s) then
    return
  end
  for id, number in pairs(M.state.by_server) do
    if number == s.number then
      M.state.by_server[id] = nil
    end
  end
  notify.info(label(s.number) .. " exited")
  redraw()
end

---The process of a tab ended before Claude was ready (`session.lua` reports it, from either origin).
---@param s ClaudinhoSession
---@param failure { origin: "new"|"tab-restart", code: integer|nil, tail: string|nil }
function M.on_start_failed(s, failure)
  if not owns(s) then
    return
  end
  local detail = failure.tail
  if type(detail) ~= "string" or detail == "" then
    detail = ("exited with code %s"):format(tostring(failure.code))
  end
  local message = ("[Claudinho] %s: claude did not start: %s"):format(failure.origin, detail)
  if failure.origin == "new" then
    -- The tab goes away whole: the number is free and the tab that was active before comes back (rule 18).
    -- The session, not its number: a number freed meanwhile may belong to another tab now (the neighbour then).
    local previous = s.previous_active
    M.close(s.number, { prefer = owns(previous) and previous.number or nil })
  else
    -- A restart: the tab stays `[exited]`, with its options and the buffer with the output (rule 34).
    for id, number in pairs(M.state.by_server) do
      if number == s.number then
        M.state.by_server[id] = nil
      end
    end
    redraw()
  end
  notify.error(message)
end

---What the selection tracking sends through: only the server of the active tab, when it runs. Anything else gets
---`false`, and the selection stays known for the next tab (rule 29).
---@type ClaudinhoSelectionRouter
M.router = {
  broadcast = function(method, params, on_written)
    local s = M.active()
    if s and s.state == "running" and s.server then
      return s.server:broadcast(method, params, on_written)
    end
    return false
  end,
}

---The tab whose buffer is `buf`.
---@param buf integer
---@return integer|nil
local function tab_of_buffer(buf)
  for n, s in pairs(M.state.tabs) do
    if s.buf == buf then
      return n
    end
  end
  return nil
end

---Whether the exit that fires `ExitPre` can still be cancelled (`:h ExitPre`: "Exiting may still be cancelled").
---Neovim looks for changes to keep after the event: a buffer with changes that its change check counts (file, acwrite
---and prompt buffers; not nofile, nowrite or terminal buffers) stops `:qa` with E37 or E162 and `:wqa` writes it and
---then stops, and a terminal job that is not ours that still runs stops `:wqa` and `:xa` with E948. The proposal
---buffers of the pending diffs do not count: they are rejected first, and that discards them. A forced exit (`:qa!`)
---skips the check and needs nothing here: `VimLeavePre` ends the tabs.
---@return boolean
local function exit_can_be_cancelled()
  local proposals = {}
  local diff = package.loaded["claudinho.diff"]
  if type(diff) == "table" and type(diff._get_active_diffs) == "function" then
    for _, data in pairs(diff._get_active_diffs()) do
      if data.status == "pending" and data.new_buffer then
        proposals[data.new_buffer] = true
      end
    end
  end
  local ours = {}
  for _, n in ipairs(M.numbers()) do
    ours[M.state.tabs[n].buf or -1] = true
  end
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and not proposals[buf] then
      local buftype = vim.bo[buf].buftype
      if buftype == "terminal" then
        local job = vim.b[buf].terminal_job_id
        if not ours[buf] and job and vim.fn.jobwait({ job }, 0)[1] == -1 then
          return true
        end
      elseif vim.bo[buf].modified and buftype ~= "nofile" and buftype ~= "nowrite" then
        return true
      end
    end
  end
  return false
end

---Say to the diff module that an exit is going on, so a write of a proposal buffer (`:wqa` writes every buffer with
---changes) does not accept its diff. The flag goes when the command that fired `ExitPre` is over: `SafeState` comes
---when Neovim waits for input again, not while the command spins the loop (`vim.wait` in a `BufWritePre`).
local function guard_proposals_while_exiting()
  local diff = package.loaded["claudinho.diff"]
  if type(diff) ~= "table" then
    return
  end
  diff.exit_in_progress = true
  vim.api.nvim_create_autocmd("SafeState", {
    once = true,
    callback = function()
      diff.exit_in_progress = false
    end,
  })
end

---`ExitPre`: when nothing can cancel the exit, reject the diffs and stop the processes of every tab, now - Neovim
---looks for running jobs right after this event, and `:wqa` and `:xa` would stop with E948 (rule 46). When something
---can cancel it, nothing ends: `:qa` gives E37 or E162, `:wqa` writes the files and gives E948 once, the tabs and the
---diffs stay as they are, and the next `:wqa` or `:qa` finds nothing left and exits. The sessions stay registered;
---`VimLeavePre` closes them.
local function on_exit_pre()
  guard_proposals_while_exiting()
  if exit_can_be_cancelled() then
    return
  end
  reject_diffs("Neovim exiting")
  for _, n in ipairs(M.numbers()) do
    local job = M.state.tabs[n].job
    if job then
      pcall(vim.fn.jobstop, job)
    end
  end
end

---The autocmds that end the tabs with Neovim and with their buffers (rule 46). Calling it again replaces them.
function M.setup_autocmds()
  local group = vim.api.nvim_create_augroup(AUGROUP, { clear = true })
  -- See `on_exit_pre`.
  vim.api.nvim_create_autocmd("ExitPre", {
    group = group,
    callback = on_exit_pre,
  })
  -- The rest of the end: processes, servers, lock files and settings files.
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      -- Only the clock stops: the usage value is kept, and `kill_all` does not touch it.
      require("claudinho.usage").stop()
      M.kill_all()
    end,
  })
  -- `:bdelete` or `:bwipeout` of the buffer of a tab closes the tab; `closing` stops the loop when `close` itself
  -- deletes the buffer.
  vim.api.nvim_create_autocmd({ "BufDelete", "BufWipeout" }, {
    group = group,
    callback = function(args)
      local n = tab_of_buffer(args.buf)
      if n and not M.state.tabs[n].closing then
        M.close(n, { buf_gone = true })
      end
    end,
  })
end

return M
