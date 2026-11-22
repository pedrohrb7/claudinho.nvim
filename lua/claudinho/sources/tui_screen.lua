---@brief [[
--- Reads the screen of the Claude Code TUI from the lines of the terminal buffer: whether the prompt field is
--- there (and empty or not) and which permission mode the mode line shows. `parse` is pure; `read` only fetches the
--- last lines of a buffer. Nothing of the screen is stored, logged or sent anywhere.
---@brief ]]
---@module 'claudinho.sources.tui_screen'
local M = {}

M.TAIL = 120 -- last lines of the buffer that `read` looks at
M.MIN_RULE = 20 -- shortest run of U+2500 that counts as a rule
M.MAX_FOOTER = 8 -- most lines below the lower rule
M.MAX_INPUT = 60 -- most lines between the two rules
M.FALLBACK_LINES = 4 -- lines looked at for the mode line when the field is not recognized
M.MAX_LABEL = 32 -- widest mode label, in cells

M.PROMPT_MARK = "\226\157\175\194\160" -- U+276F followed by U+00A0
M.MODE_SYMBOLS = { "\226\143\181\226\143\181", "\226\143\184" } -- U+23F5 U+23F5, U+23F8

---Label on the screen -> permission mode code.
M.LABELS = {
  ["manual mode"] = "default",
  ["accept edits"] = "acceptEdits",
  ["plan mode"] = "plan",
  ["auto mode"] = "auto",
  ["bypass permissions"] = "bypassPermissions",
}

---Footer messages that only show for a moment and hide the mode line (Lua patterns, anchored after the leading spaces).
M.TRANSIENT = { "^Press Ctrl%-[CD] again to exit", "^paste again to expand" }

---Markers that a one-line prompt must not hold to be cleared with Ctrl-U (Lua patterns). A pasted image was not measured,
---so a line with it is never `clearable`. The pasted text marker was measured and comes back with Ctrl-Y: not listed.
M.UNSAFE_MARKERS = { "%[Image #%d+%]" }

local NBSP = "\194\160"
local RULE_CHAR = "\226\148\128" -- U+2500
local MIDDLE_DOT = "\194\183"
local FORBIDDEN = { MIDDLE_DOT, "(", ")", "\226\143\181", "\226\143\184", "\226\157\175" }

---@param s string
---@return boolean
local function is_blank(s)
  return (s:gsub(NBSP, " ")):match("^ *$") ~= nil
end

---@param s string
---@return string
local function trim_end(s)
  local out = s:gsub(NBSP, " "):gsub(" +$", "")
  return out
end

---@param s string
---@return boolean
local function is_rule(s)
  local text = trim_end(s)
  local len = #text
  if len % 3 ~= 0 or len < 3 * M.MIN_RULE then
    return false
  end
  return text == RULE_CHAR:rep(len / 3)
end

---@param s string
---@return string
local function strip_start(s)
  local out = s:gsub(NBSP, " "):gsub("^ +", "")
  return out
end

---What follows " on" in a mode line: the end of the line, " (" or "·" (a single space may come before it).
---@param after string
---@return boolean
local function ends_label(after)
  return after:match("^ *$") ~= nil
    or after:sub(1, 2) == " ("
    or after:sub(1, 2) == MIDDLE_DOT
    or after:sub(1, 3) == " " .. MIDDLE_DOT
end

---@param label string
---@return boolean
local function valid_label(label)
  if label == "" then
    return false
  end
  local width = vim.fn.strdisplaywidth(label)
  if width < 1 or width > M.MAX_LABEL then
    return false
  end
  for _, bad in ipairs(FORBIDDEN) do
    if label:find(bad, 1, true) then
      return false
    end
  end
  return true
end

---The label of a mode line, or nil when the line is not one.
---@param line string
---@return string|nil label
local function mode_label(line)
  local s = strip_start(line)
  -- The vim editor mode puts "-- INSERT -- " before the mode line.
  s = s:gsub("^%-%- %u[%u ]*%-%- ", "")
  s = s:gsub(" +$", "")

  local label
  for _, symbol in ipairs(M.MODE_SYMBOLS) do
    if s:sub(1, #symbol + 1) == symbol .. " " then
      local rest = s:sub(#symbol + 2)
      local from = 1
      while true do
        local at = rest:find(" on", from, true)
        if not at then
          break
        end
        if ends_label(rest:sub(at + 3)) then
          label = rest:sub(1, at - 1)
          break
        end
        from = at + 1
      end
      break
    end
  end

  if not label then
    for known in pairs(M.LABELS) do
      if s:sub(1, #known + 3) == known .. " on" and ends_label(s:sub(#known + 4)) then
        label = known
        break
      end
    end
  end

  if not label then
    return nil
  end
  label = label:gsub("^ +", ""):gsub(" +$", "")
  if not valid_label(label) then
    return nil
  end
  return label
end

---@param lines string[]
---@param from integer
---@param to integer
---@return string|nil label
local function find_mode(lines, from, to)
  for i = from, to do
    local label = mode_label(lines[i])
    if label then
      return label
    end
  end
  return nil
end

---Whether a footer line shows the vim INSERT marker (`-- INSERT --`, before the mode line or alone).
---@param lines string[]
---@param from integer
---@param to integer
---@return boolean
local function has_insert_marker(lines, from, to)
  for i = from, to do
    local text = strip_start(lines[i]):gsub(" +$", "")
    if text == "-- INSERT --" or text:sub(1, 13) == "-- INSERT -- " then
      return true
    end
  end
  return false
end

---@param lines string[]
---@param from integer
---@param to integer
---@return boolean
local function has_transient(lines, from, to)
  for i = from, to do
    local text = strip_start(lines[i])
    for _, pattern in ipairs(M.TRANSIENT) do
      if text:match(pattern) then
        return true
      end
    end
  end
  return false
end

---Find the prompt field. Returns its text and its rows on the screen, or nil when the field is not recognized.
---@param lines string[]
---@param r2 integer
---@return string|nil text
---@return integer|nil rows The prompt line plus its continuation lines
local function find_field(lines, r2)
  local j = r2 - 1
  local continuation = {}
  while j >= 1 and lines[j]:sub(1, 2) == "  " do
    table.insert(continuation, 1, lines[j]:sub(3))
    j = j - 1
    if #continuation > M.MAX_INPUT then
      return nil
    end
  end
  if j < 1 or lines[j]:sub(1, #M.PROMPT_MARK) ~= M.PROMPT_MARK then
    return nil
  end
  if j < 2 or not is_rule(lines[j - 1]) then
    return nil
  end
  if r2 - j > M.MAX_INPUT then
    return nil
  end
  local parts = { lines[j]:sub(#M.PROMPT_MARK + 1) }
  for _, extra in ipairs(continuation) do
    table.insert(parts, extra)
  end
  return table.concat(parts, "\n"), #parts
end

---@param lines string[]
---@return ClaudinhoScreen
local function parse_lines(lines)
  local n = #lines
  while n > 0 and is_blank(lines[n]) do
    n = n - 1
  end

  local r2
  for i = n, 1, -1 do
    if is_rule(lines[i]) then
      r2 = i
      break
    end
  end

  local text, rows
  local footer_from = math.max(1, n - M.FALLBACK_LINES + 1)
  if r2 and n - r2 <= M.MAX_FOOTER then
    text, rows = find_field(lines, r2)
    if text then
      footer_from = r2 + 1
    end
  end

  local prompt
  if text then
    prompt = is_blank((text:gsub("\n", " "))) and "empty" or "text"
  end

  local clearable = false
  if prompt == "text" and rows == 1 then
    clearable = true
    for _, marker in ipairs(M.UNSAFE_MARKERS) do
      if text:find(marker) then
        clearable = false
      end
    end
  end

  local vim_insert = has_insert_marker(lines, footer_from, n)
  local label = find_mode(lines, footer_from, n)
  if label then
    return {
      prompt = prompt,
      rows = rows,
      clearable = clearable,
      vim_insert = vim_insert,
      mode = M.LABELS[label] or label,
      mode_line = true,
    }
  end
  if text and not has_transient(lines, footer_from, n) then
    return {
      prompt = prompt,
      rows = rows,
      clearable = clearable,
      vim_insert = vim_insert,
      mode = "default",
      mode_line = false,
    }
  end
  return { prompt = prompt, rows = rows, clearable = clearable, vim_insert = vim_insert, mode = nil, mode_line = false }
end

---Parse the lines of the terminal buffer. Never raises: anything that is not a list of strings reads as no screen.
---@param lines string[]|nil
---@return ClaudinhoScreen
function M.parse(lines)
  local clean = {}
  if type(lines) == "table" then
    for i, line in ipairs(lines) do
      clean[i] = type(line) == "string" and line or ""
    end
  end
  local ok, screen = pcall(parse_lines, clean)
  if ok then
    return screen
  end
  return { prompt = nil, rows = nil, clearable = false, vim_insert = false, mode = nil, mode_line = false }
end

---Read the last lines of a terminal buffer and parse them. Gives nil for an invalid buffer or any error.
---@param buf integer|nil
---@return ClaudinhoScreen|nil
function M.read(buf)
  if type(buf) ~= "number" then
    return nil
  end
  local ok, screen = pcall(function()
    if not vim.api.nvim_buf_is_valid(buf) then
      return nil
    end
    return M.parse(vim.api.nvim_buf_get_lines(buf, -(M.TAIL + 1), -1, false))
  end)
  if ok then
    return screen
  end
  return nil
end

---Whether a key can be sent now. `busy`: a dialog is open or the screen is not recognized; `text`: the action needs an
---empty prompt and the prompt is two or more rows (blank or not), or has text that cannot be cleared (a pasted image);
---`clear`: the prompt is exactly one row, empty or text, to be cleared before the command (on an empty row or a lone
---suggestion Ctrl-E and Ctrl-U change nothing); `ok`: go on (the action needs no empty prompt).
---@param screen ClaudinhoScreen|nil
---@param need_empty boolean|nil
---@return "ok"|"clear"|"text"|"busy"
function M.ready(screen, need_empty)
  if screen == nil or screen.prompt == nil then
    return "busy"
  end
  if not need_empty then
    return "ok"
  end
  if screen.rows ~= 1 then
    return "text"
  end
  if screen.prompt == "empty" or (screen.prompt == "text" and screen.clearable) then
    return "clear"
  end
  return "text"
end

return M
