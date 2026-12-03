---@brief [[
--- Reads the JSON that Claude Code sends to the status line command and to the hooks, and keeps only what the plugin
--- shows: the session id, the model, the effort, the usage limits, the context window, the vim mode and the permission
--- mode. A field that is missing, has the wrong type or is new never raises an error; what is missing is simply left
--- out.
---@brief ]]
---@module 'claudinho.sources.session_data'
local M = {}

---@class ClaudinhoStatuslineData
---@field session_id string|nil
---@field model string|nil Label such as "Opus 5.5"
---@field effort string|nil
---@field rate_limits ClaudinhoRateLimits|nil Nil when the JSON has no usable `rate_limits` object
---@field context ClaudinhoContext|nil Nil when the JSON has no usable `context_window` object
---@field vim_mode string|nil Raw `vim.mode` ("INSERT", "NORMAL"), when Claude Code runs in vim editor mode

---@class ClaudinhoHookData
---@field session_id string|nil
---@field mode string|nil The raw `permission_mode`

---Decode a JSON body. Invalid JSON, or JSON that is not an object, gives nil.
---@param body any
---@return table|nil data
function M.decode(body)
  if type(body) ~= "string" or body == "" then
    return nil
  end
  local ok, data = pcall(vim.json.decode, body)
  if not ok or type(data) ~= "table" or data[1] ~= nil then
    return nil
  end
  return data
end

---Return a non-empty string, or nil.
---@param value any
---@return string|nil
local function str(value)
  if type(value) == "string" and value ~= "" then
    return value
  end
  return nil
end

---Version and family found in a model id, or nil when the id has an unknown shape.
---@param id string
---@return string|nil family Lowercase family ("opus")
---@return string|nil version "5.5" or "5"
local function parse_id(id)
  local start = id:find("claude-", 1, true)
  if not start then
    return nil
  end
  local rest = id:sub(start + #"claude-")
  rest = rest:gsub("@.*$", ""):gsub("%[.-%]$", ""):gsub("%-v%d+:%d+$", ""):gsub("%-%d%d%d%d%d%d%d%d$", "")

  local parts = {}
  for part in rest:gmatch("[^-]+") do
    parts[#parts + 1] = part
  end

  -- claude-<family>-<major>[-<minor>]
  if parts[1] and parts[1]:match("^%a+$") and parts[2] and parts[2]:match("^%d+$") then
    if #parts == 2 then
      return parts[1], parts[2]
    end
    if #parts == 3 and parts[3]:match("^%d+$") then
      return parts[1], parts[2] .. "." .. parts[3]
    end
    return nil
  end

  -- claude-<major>[-<minor>]-<family>
  if parts[1] and parts[1]:match("^%d+$") then
    if #parts == 2 and parts[2]:match("^%a+$") then
      return parts[2], parts[1]
    end
    if #parts == 3 and parts[2]:match("^%d+$") and parts[3]:match("^%a+$") then
      return parts[3], parts[1] .. "." .. parts[2]
    end
  end
  return nil
end

---Label of a model: the display name when it has a version, else the version taken from the id.
---@param model any `{ id?, display_name? }`
---@return string|nil label
function M.model_label(model)
  if type(model) ~= "table" then
    return nil
  end
  local display = str(model.display_name)
  local id = str(model.id)

  if display and display:find("%d") then
    return display
  end
  if id then
    local family, version = parse_id(id)
    if family then
      local name = display or (family:sub(1, 1):upper() .. family:sub(2))
      return name .. " " .. version
    end
  end
  return display
end

---A session id is a UUID. Anything else is dropped: the id reaches the command line of `--resume` later.
---@param value any
---@return string|nil id
local function session_id(value)
  local id = str(value)
  if id and id:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") then
    return id
  end
  return nil
end

---Finite number check (rejects NaN and infinity).
---@param value any
---@return boolean
local function finite(value)
  return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

---Largest `used_percentage` kept; a window above it is dropped.
local MAX_USED = 1000

---Largest `resets_at` kept (epoch seconds, about year 5138); a larger one is dropped, the window stays.
local MAX_RESETS_AT = 1e11

---One usage window, or nil when `used_percentage` is not a finite number in 0..1000.
---@param w any
---@return ClaudinhoUsageWindow|nil
local function usage_window(w)
  if type(w) ~= "table" or not finite(w.used_percentage) or w.used_percentage < 0 or w.used_percentage > MAX_USED then
    return nil
  end
  local resets_at = w.resets_at
  if not finite(resets_at) or resets_at <= 0 or resets_at >= MAX_RESETS_AT then
    resets_at = nil
  end
  return { used = w.used_percentage, resets_at = resets_at }
end

---True for the empty table `vim.empty_dict()` makes (what the JSON decoder gives for `{}`).
---@param t table
---@return boolean
local function is_empty_dict(t)
  if next(t) ~= nil or type(vim.empty_dict) ~= "function" then
    return false
  end
  local mt = getmetatable(t)
  return mt ~= nil and mt == getmetatable(vim.empty_dict())
end

---Usage windows of the `rate_limits` field. Nil means absent (not a JSON object, or an array), so the caller keeps
---its previous value; a table, possibly empty, means "these are the windows now".
---@param t any
---@return ClaudinhoRateLimits|nil
function M.rate_limits(t)
  if type(t) ~= "table" or t[1] ~= nil then
    return nil
  end
  if next(t) == nil and not is_empty_dict(t) then
    return nil
  end
  return { five_hour = usage_window(t.five_hour), seven_day = usage_window(t.seven_day) }
end

---Largest `total_input_tokens` and `context_window_size` kept (a plausibility limit); a larger one is dropped.
M.MAX_TOKENS = 1e9

---Context window of the `context_window` field. Nil means absent (not a JSON object, or an array), so the caller keeps
---its previous value; a table means "this is the context now", each field nil when it is not valid.
---@param t any
---@return ClaudinhoContext|nil
function M.context_window(t)
  if type(t) ~= "table" or t[1] ~= nil then
    return nil
  end
  if next(t) == nil and not is_empty_dict(t) then
    return nil
  end
  local tokens, size, percent = t.total_input_tokens, t.context_window_size, t.used_percentage
  return {
    tokens = finite(tokens) and tokens >= 0 and tokens <= M.MAX_TOKENS and tokens or nil,
    size = finite(size) and size > 0 and size <= M.MAX_TOKENS and size or nil,
    percent = finite(percent) and percent >= 0 and percent <= MAX_USED and percent or nil,
  }
end

---True when two contexts are the same value (nil-safe).
---@param a ClaudinhoContext|nil
---@param b ClaudinhoContext|nil
---@return boolean
function M.same_context(a, b)
  if a == nil or b == nil then
    return a == b
  end
  return a.tokens == b.tokens and a.size == b.size and a.percent == b.percent
end

---Data of one status line JSON.
---@param t table|nil
---@return ClaudinhoStatuslineData data
function M.from_statusline(t)
  t = type(t) == "table" and t or {}
  local effort = type(t.effort) == "table" and t.effort.level or nil
  return {
    session_id = session_id(t.session_id),
    model = M.model_label(t.model),
    effort = str(effort),
    rate_limits = M.rate_limits(t.rate_limits),
    context = M.context_window(t.context_window),
    vim_mode = str(type(t.vim) == "table" and t.vim.mode or nil),
  }
end

---Data of one hook JSON.
---@param t table|nil
---@return ClaudinhoHookData data
function M.from_hook(t)
  t = type(t) == "table" and t or {}
  return {
    session_id = session_id(t.session_id),
    mode = str(t.permission_mode),
  }
end

return M
