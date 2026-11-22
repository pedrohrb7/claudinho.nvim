--- Keys sent to the Claude TUI of the active tab, behind a guard that reads the screen first. The guard never sends
--- keys over an open dialog or picker. The effort and model commands also refuse a prompt of two or more rows and, in
--- vim editor mode, a screen without the INSERT marker; a prompt of one row (empty, typed, or a gray suggestion) gets
--- `CLEAR_LINE` in the same send as the command. Shift+Tab (`mode_next`) goes over any prompt. The read and the send happen in one call
--- with nothing deferred between them, so the terminal buffer cannot change in between.
--- @module 'claudinho.tui_keys'

local logger = require("claudinho.logger")

local M = {}

--- The replies of the guard; `%d` is the number of the tab.
M.REPLIES = {
  busy = "Claude %d: finish the open prompt in Claude first",
  text = "Claude %d: clear the prompt first (only a single line is cleared for you)",
  vim = "Claude %d: switch the Claude prompt to insert mode first",
}

--- Shift+Tab: Claude's next permission mode.
M.SHIFT_TAB = "\27[Z"

--- Ctrl-E (end of the line), Ctrl-U (delete to its start): clears the one row of the prompt wherever the cursor is.
--- Claude keeps the deleted text for Ctrl-Y.
M.CLEAR_LINE = "\5\21"

---Whether keys can go to the tab now, from its vim mode and the screen read at this moment.
---@param s ClaudinhoSession A running tab
---@param need_empty boolean|nil The action needs an empty prompt
---@return boolean ok
---@return string|nil reply The reply to show, already formatted, when not ok
---@return boolean clear When ok: the row on the prompt has to be cleared before the command
function M.ready(s, need_empty)
  if s.vim_mode ~= nil and s.vim_mode ~= "INSERT" then
    logger.debug("status", "guard refused: vim")
    return false, M.REPLIES.vim:format(s.number), false
  end
  local tui_screen = require("claudinho.sources.tui_screen")
  local screen = tui_screen.read(s.buf)
  local verdict = tui_screen.ready(screen, need_empty)
  -- vim_mode comes from the last status line POST and lags: with the vim editor mode on, the screen must show INSERT.
  if
    need_empty
    and s.vim_mode ~= nil
    and (verdict == "clear" or verdict == "ok")
    and not (screen and screen.vim_insert)
  then
    logger.debug("status", "guard refused: vim")
    return false, M.REPLIES.vim:format(s.number), false
  end
  if verdict == "ok" then
    return true, nil, false
  end
  if verdict == "clear" then
    logger.debug("status", "guard: clear line")
    return true, nil, true
  end
  logger.debug("status", "guard refused: " .. tostring(verdict))
  return false, M.REPLIES[verdict]:format(s.number), false
end

---The active tab when it can receive keys now; otherwise the reply is shown and nil comes back.
---@param need_empty boolean
---@return ClaudinhoSession|nil
---@return boolean|nil clear The row on the prompt has to be cleared before the command
local function guarded_tab(need_empty)
  local sessions = require("claudinho.sessions")
  local notify = require("claudinho.notify")
  local s = sessions.active()
  if not s then
    logger.debug("status", "guard refused: no tab")
    notify.reply(sessions.NO_TABS)
    return nil
  end
  if s.state ~= "running" then
    logger.debug("status", "guard refused: exited")
    notify.reply(sessions.exited_message(s))
    return nil
  end
  local ok, reply, clear = M.ready(s, need_empty)
  if not ok then
    notify.reply(reply)
    return nil
  end
  return s, clear
end

---Shift+Tab to the active tab: the next permission mode. It needs no empty prompt, and shows nothing and moves no
---window, mode or cursor.
---@return boolean sent
function M.mode_next()
  if not guarded_tab(false) then
    return false
  end
  return require("claudinho.terminal").send_to_terminal(M.SHIFT_TAB, { submit = false })
end

---`/effort` to the active tab (after clearing a one-row prompt), then show its window with focus and in terminal mode.
---@return boolean sent
function M.select_effort()
  local s, clear = guarded_tab(true)
  if not s then
    return false
  end
  if not require("claudinho.terminal").send_to_terminal((clear and M.CLEAR_LINE or "") .. "/effort") then
    return false
  end
  require("claudinho.ui.window").show({ focus = true })
  if vim.api.nvim_get_mode().mode ~= "t" then
    vim.cmd.startinsert()
  end
  return true
end

---`/model <value>` to the active tab at this moment (after clearing a one-row prompt).
---@param value string
---@return boolean sent
function M.send_model(value)
  local s, clear = guarded_tab(true)
  if not s then
    return false
  end
  return require("claudinho.terminal").send_to_terminal((clear and M.CLEAR_LINE or "") .. "/model " .. value)
end

return M
