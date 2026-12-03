---@brief [[
--- Text of the status line of the Claude window: model, effort and permission mode of the active tab on the left (each
--- one a click region), the context window of the tab and the usage limits of the account on the right. Pure: the data,
--- the usage value, the width and the clock come as arguments; only `render` reads the editor.
---@brief ]]
---@module 'claudinho.ui.status'
local M = {}

local SEPARATOR = " \xC2\xB7 "

---Name of the global function the click regions call (installed by the window setup).
M.CLICK_FUNC = "ClaudinhoStatusClick"

---Smallest gap between the left side and the usage on the right.
M.MIN_GAP = 2

---Day names by `os.date("*t").wday` (1 = Sunday) and month names by `month`; fixed English, never `%a` or `%b`, which
---follow the locale.
M.DAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
M.MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

---Usage highlight groups and the theme groups they link to (never a fixed color).
M.HIGHLIGHTS = { ClaudinhoUsageWarn = "DiagnosticWarn", ClaudinhoUsageError = "DiagnosticError" }

---Label of the context item.
M.CONTEXT_LABEL = "ctx"

local USAGE_LABELS = { five_hour = "5h", seven_day = "7d" }
local USAGE_ORDER = { "five_hour", "seven_day" }

---What each `permission_mode` shows. `manual` is defensive: the hooks send the Manual mode as `default`.
M.MODES = {
  default = "manual",
  manual = "manual",
  plan = "plan",
  auto = "auto",
  acceptEdits = "accept edits",
  dontAsk = "don't ask",
  bypassPermissions = "bypass permissions",
}

---Text of a permission mode; an unknown value is shown as it came.
---@param mode string
---@return string
function M.mode_label(mode)
  return M.MODES[mode] or mode
end

---@class ClaudinhoStatusItem
---@field id integer 1 model, 2 effort, 3 mode
---@field text string

---@class ClaudinhoRightItem
---@field text string
---@field level string|nil Highlight group

---Items of the left side, in order, without the missing ones.
---@param data { model: string|nil, effort: string|nil, mode: string|nil }|nil
---@return ClaudinhoStatusItem[]
function M.items(data)
  data = data or {}
  local items = {}
  local function add(id, value)
    if type(value) == "string" and value ~= "" then
      items[#items + 1] = { id = id, text = value }
    end
  end
  add(1, data.model)
  add(2, data.effort)
  add(3, data.mode and M.mode_label(data.mode))
  return items
end

---@param items { text: string }[]
---@return string
local function plain(items)
  local texts = {}
  for i, item in ipairs(items) do
    texts[i] = item.text
  end
  return table.concat(texts, SEPARATOR)
end

---Join model, effort and mode, skipping what is missing. `%` is doubled for the statusline.
---@param data { model: string|nil, effort: string|nil, mode: string|nil }|nil
---@return string text Empty when there is no data
function M.text(data)
  return (plain(M.items(data)):gsub("%%", "%%%%"))
end

---Usage percentage as shown: rounded, half up.
---@param used number
---@return integer
function M.percent(used)
  return math.floor(used + 0.5)
end

---Highlight group of a rounded percentage: error from 95, warning from 80, none below.
---@param pct number
---@return string|nil
function M.level(pct)
  if pct >= 95 then
    return "ClaudinhoUsageError"
  elseif pct >= 80 then
    return "ClaudinhoUsageWarn"
  end
  return nil
end

---Local time of a reset: `HH:MM` today, `Ddd HH:MM` within 1 to 6 calendar days, `Mmm D HH:MM` from 7 days on.
---Seconds are dropped; the zone is the one of the Neovim process, the names are always English.
---@param resets_at number Epoch seconds
---@param now number Epoch seconds
---@return string time Empty when a date is out of the range of `os.date`
function M.format_reset(resets_at, now)
  local ok, r, n = pcall(function()
    return os.date("*t", math.floor(resets_at)), os.date("*t", math.floor(now))
  end)
  if not ok or type(r) ~= "table" or type(n) ~= "table" then
    return ""
  end
  -- Noon on both dates keeps the day count right across a daylight saving change.
  local r_noon = os.time({ year = r.year, month = r.month, day = r.day, hour = 12 })
  local n_noon = os.time({ year = n.year, month = n.month, day = n.day, hour = 12 })
  local days = math.floor((r_noon - n_noon) / 86400 + 0.5)
  local clock = string.format("%02d:%02d", r.hour, r.min)
  if days <= 0 then
    return clock
  elseif days <= 6 then
    return string.format("%s %s", M.DAYS[r.wday], clock)
  end
  return string.format("%s %d %s", M.MONTHS[r.month], r.day, clock)
end

---Token count as shown: rounded half up, `k` from 1000, `M` from 999500 with one decimal when it is not a whole number.
---Integer arithmetic and `%d` only, so the separator is always the dot, whatever the locale.
---@param n number
---@return string
function M.format_tokens(n)
  local r = math.floor(n + 0.5)
  if r < 1000 then
    return string.format("%d", r)
  elseif r < 999500 then
    return string.format("%dk", math.floor((r + 500) / 1000))
  end
  local t = math.floor((r + 50000) / 100000)
  if t % 10 == 0 then
    return string.format("%dM", t / 10)
  end
  return string.format("%d.%dM", math.floor(t / 10), t % 10)
end

---Context item of the right side, nil when there is nothing to show. Nothing is computed or checked: the values are
---shown as they came.
---@param context ClaudinhoContext|nil
---@param compact boolean Percentage only, when there is one
---@return ClaudinhoRightItem|nil
function M.context_item(context, compact)
  if type(context) ~= "table" then
    return nil
  end
  local size, tokens, percent = context.size, context.tokens, context.percent
  local has_size, has_pct = type(size) == "number", type(percent) == "number"
  local label = M.CONTEXT_LABEL
  if has_pct then
    local pct = M.percent(percent)
    local text
    if has_size and not compact and type(tokens) == "number" then
      text = string.format("%s %s/%s (%d%%)", label, M.format_tokens(tokens), M.format_tokens(size), pct)
    else
      text = string.format("%s %d%%", label, pct)
    end
    return { text = text, level = M.level(pct) }
  elseif has_size then
    return { text = string.format("%s %s", label, M.format_tokens(size)) }
  end
  return nil
end

---Usage items in the order 5h, 7d.
---@param usage ClaudinhoUsageValue|nil
---@param now number
---@param with_reset boolean
---@param only_first boolean|nil Keep just the first present item
---@return ClaudinhoRightItem[]
local function usage_items(usage, now, with_reset, only_first)
  local items = {}
  for _, key in ipairs(USAGE_ORDER) do
    local w = usage and usage[key]
    if type(w) == "table" and type(w.used) == "number" then
      local pct = M.percent(w.used)
      local text = string.format("%s %d%%", USAGE_LABELS[key], pct)
      local reset = with_reset and w.resets_at and M.format_reset(w.resets_at, now) or ""
      if reset ~= "" then
        text = string.format("%s (%s)", text, reset)
      end
      items[#items + 1] = { text = text, level = M.level(pct) }
      if only_first then
        break
      end
    end
  end
  return items
end

---Items of a right-side variant: the context item (when there is one) in front of the usage items.
---@param context_item ClaudinhoRightItem|nil
---@param items ClaudinhoRightItem[]
---@return ClaudinhoRightItem[]
local function with_context(context_item, items)
  local out = {}
  if context_item then
    out[1] = context_item
  end
  for _, item in ipairs(items) do
    out[#out + 1] = item
  end
  return out
end

---Right side that fits, the first non-empty variant of: context and usage with the times, both without the times, the
---compact context and the usage, the compact context and the first usage item, the compact context, nothing. Steps
---without effect repeat the previous one. The left side has priority and is never cut for the right.
---@param left_width integer Display width of the left side, 0 when empty
---@param context ClaudinhoContext|nil
---@param usage ClaudinhoUsageValue|nil
---@param width integer|nil Width of the status line; nil means no limit
---@param now number|nil Epoch seconds, default `os.time()`
---@return ClaudinhoRightItem[]
function M.layout(left_width, context, usage, width, now)
  now = now or os.time()
  width = width or math.huge
  local full, compact = M.context_item(context, false), M.context_item(context, true)
  local variants = {
    with_context(full, usage_items(usage, now, true)),
    with_context(full, usage_items(usage, now, false)),
    with_context(compact, usage_items(usage, now, false)),
    with_context(compact, usage_items(usage, now, false, true)),
    with_context(compact, {}),
  }
  for _, items in ipairs(variants) do
    if #items > 0 then
      local right = vim.fn.strdisplaywidth(plain(items))
      local gap = left_width > 0 and M.MIN_GAP or 0
      if left_width + gap + right <= width then
        return items
      end
    end
  end
  return {}
end

---@param text string
---@return string
local function escape(text)
  return (text:gsub("%%", "%%%%"))
end

---@class ClaudinhoStatusBand
---@field pad integer Columns of the global line before the band (0-based column of its first cell)
---@field width integer Width of the band, at least 1
---@field columns integer Width of the global line (`vim.o.columns`)

---Width of the left border of a float: 1 when the border has an 8th (left) item that is not empty, else 0.
---@param border any `nvim_win_get_config().border`
---@return integer
function M.left_border(border)
  if type(border) ~= "table" or #border ~= 8 then
    return 0
  end
  local item = border[8]
  if type(item) == "table" then
    item = item[1]
  end
  return (type(item) == "string" and item ~= "") and 1 or 0
end

---Columns of the global line the window covers: where its content starts and how wide it is. A closed window or any
---failing call gives the whole line, as before the band existed.
---@param win integer
---@return ClaudinhoStatusBand
function M.band(win)
  local columns = vim.o.columns
  local ok, pad, width = pcall(function()
    local col = vim.api.nvim_win_get_position(win)[2]
    local cfg = vim.api.nvim_win_get_config(win)
    if cfg.relative ~= "" then
      col = col + M.left_border(cfg.border)
    end
    return col, vim.api.nvim_win_get_width(win)
  end)
  if not ok then
    return { pad = 0, width = columns, columns = columns }
  end
  pad = math.min(math.max(pad, 0), columns - 1)
  width = math.max(1, math.min(width, columns - pad))
  return { pad = pad, width = width, columns = columns }
end

---Final statusline text: the left items (one click region each), the context and usage items (colored, no region). Without a
---band, `%=` separates them within `width`. With a band, the text is spaces, `%<`, the left items, spaces, the usage
---and spaces, so that the content fills only the columns of the band (and `width` is ignored).
---@param data { model: string|nil, effort: string|nil, mode: string|nil, context: ClaudinhoContext|nil }|nil
---@param usage ClaudinhoUsageValue|nil
---@param width integer|nil
---@param now number|nil
---@param band ClaudinhoStatusBand|nil
---@return string
function M.build(data, usage, width, now, band)
  local left = M.items(data)
  local left_w = vim.fn.strdisplaywidth(plain(left))
  local right = M.layout(left_w, data and data.context, usage, band and band.width or width, now)
  local left_parts = {}
  for i, item in ipairs(left) do
    left_parts[i] = string.format("%%%d@v:lua.%s@%s%%X", item.id, M.CLICK_FUNC, escape(item.text))
  end
  local right_parts = {}
  for i, item in ipairs(right) do
    local text = escape(item.text)
    right_parts[i] = item.level and string.format("%%$%s$%s%%*", item.level, text) or text
  end
  if #left_parts == 0 and #right_parts == 0 then
    return ""
  end
  local left_text = table.concat(left_parts, SEPARATOR)
  if band then
    local right_w = #right > 0 and vim.fn.strdisplaywidth(plain(right)) or 0
    local fill = math.max(0, band.width - left_w - right_w)
    local tail = math.max(0, band.columns - band.pad - band.width)
    return string.rep(" ", band.pad)
      .. "%<"
      .. left_text
      .. string.rep(" ", fill)
      .. table.concat(right_parts, SEPARATOR)
      .. string.rep(" ", tail)
  end
  local out = left_text
  if #right_parts > 0 then
    out = out .. "%=" .. table.concat(right_parts, SEPARATOR)
  end
  return out
end

---Mode the Neovim left just before a click, `"t"` or `"i"`: written by the `ModeChanged` autocmd of the window setup
---and cleared in a `vim.schedule` of that autocmd, so only a click handled in the same input step as the exit sees it.
---@type string|nil
M.left_mode = nil

---Whether the current window shows a terminal buffer.
---@return boolean
local function in_terminal_window()
  local ok, buftype = pcall(function()
    return vim.api.nvim_get_option_value("buftype", { buf = vim.api.nvim_win_get_buf(0) })
  end)
  return ok and buftype == "terminal"
end

---Give the mode back that the click took away: terminal mode in a window that still shows a terminal, insert mode
---from an editor buffer.
---@param restore string|nil
local function restore_mode(restore)
  if restore == "t" then
    if in_terminal_window() then
      vim.cmd.startinsert()
    end
  elseif restore == "i" then
    vim.api.nvim_feedkeys("gi", "n", false)
  end
end

---How long a click waits for its `<LeftRelease>` before it acts anyway (a lost release never leaves a click dead).
M.RELEASE_TIMEOUT_MS = 500

---Test seam: the timer of the release wait.
---@return uv.uv_timer_t|nil
function M.new_timer()
  return (vim.uv or vim.loop).new_timer()
end

---How long after the timeout the late `<LeftRelease>` of a slow click is still waited for.
M.LATE_RELEASE_MS = 3000

---Mouse events that arrive while the button is held; they do not end the wait for the release.
local HELD_KEYS = { ["<LeftDrag>"] = true, ["<MouseMove>"] = true }

---Run `fire` once, on the next tick, after the `<LeftRelease>` of the click arrives or after `RELEASE_TIMEOUT_MS`,
---whichever comes first. The release takes terminal mode away again when it comes after a restore, so the action and
---the restore wait for it. When the timeout wins (a button held longer), the one-shot key listener stays until the late
---release, any other key or `LATE_RELEASE_MS`; the late release runs only `on_late`, never `fire` again. The listener
---and the timer are gone when `fire` runs, or, after a timeout, when the late wait ends.
---@param fire fun()
---@param on_late fun()|nil Runs once on the release that comes after the timeout fired `fire`
function M.after_release(fire, on_late)
  local done, closed = false, false
  local ns, timer
  local function cleanup()
    if closed then
      return
    end
    closed = true
    if ns then
      pcall(vim.on_key, nil, ns)
    end
    if timer then
      pcall(function()
        timer:stop()
        timer:close()
      end)
    end
  end
  local function finish(timed_out)
    if done then
      return
    end
    done = true
    vim.schedule(function()
      if timed_out and on_late then
        -- Keep the listener (and rearm the timer as a bound) for the late release.
        if timer and not closed then
          pcall(function()
            timer:stop()
            timer:start(M.LATE_RELEASE_MS, 0, function()
              vim.schedule(cleanup)
            end)
          end)
        end
      else
        cleanup()
      end
      fire()
    end)
  end
  ns = vim.on_key(function(key, typed)
    local ok, name = pcall(vim.fn.keytrans, typed ~= "" and typed or key)
    if not ok then
      return
    end
    if name == "<LeftRelease>" then
      if not done then
        finish(false)
      elseif not closed then
        vim.schedule(function()
          if closed then
            return
          end
          cleanup()
          if on_late then
            on_late()
          end
        end)
      end
    elseif done and not HELD_KEYS[name] then
      vim.schedule(cleanup)
    end
  end)
  timer = M.new_timer()
  if timer then
    timer:start(M.RELEASE_TIMEOUT_MS, 0, function()
      finish(true)
    end)
  end
end

---Click handler of the left regions of the status line: the left button only; every call is one action. The mode the
---click took away is read now; the action and the restore run after the release of the click. `minwid` 1 is the model,
---2 the effort, 3 the mode.
---@param minwid integer
---@param _clicks integer
---@param button string
---@param _mods string
function M.click(minwid, _clicks, button, _mods)
  if button ~= "l" then
    return
  end
  if minwid ~= 1 and minwid ~= 2 and minwid ~= 3 then
    return
  end
  local restore = M.left_mode
  -- A late release only gives the mode back; it is armed unless the action took the input over.
  local late = false
  M.after_release(function()
    local acted
    if minwid == 1 then
      acted = require("claudinho").open_with_model()
    elseif minwid == 2 then
      acted = require("claudinho.tui_keys").select_effort()
    else
      require("claudinho.tui_keys").mode_next()
      acted = false
    end
    -- The model choice and the `/effort` window take over the input; anything else gives the mode back.
    if minwid == 1 and acted ~= false then
      return
    end
    if minwid == 2 and acted then
      return
    end
    late = true
    restore_mode(restore)
  end, function()
    if late and restore and vim.api.nvim_get_mode().mode ~= restore then
      restore_mode(restore)
    end
  end)
end

---Expose the click handler as the global the status line regions call. Called once by the window code.
function M.install_click_handler()
  _G[M.CLICK_FUNC] = M.click
end

---Link the usage groups to theme groups. `default` keeps any definition of the user, made before or after.
function M.setup_highlights()
  for name, target in pairs(M.HIGHLIGHTS) do
    vim.api.nvim_set_hl(0, name, { link = target, default = true })
  end
end

---The status line of the window being drawn: the data of the active tab and the usage of the account. An ended tab
---keeps its last status.
---@return string
function M.render()
  local usage = require("claudinho.usage")
  local s = require("claudinho.sessions").active()
  local now = usage.now()
  local win = vim.g.statusline_winid or vim.api.nvim_get_current_win()
  if vim.o.laststatus == 3 then
    -- The global line shows the local status line of the focused window, the Claude window: draw in its columns.
    return M.build(s and s.data or nil, usage.windows(now), nil, now, M.band(win))
  end
  return M.build(s and s.data or nil, usage.windows(now), vim.api.nvim_win_get_width(win), now)
end

return M
