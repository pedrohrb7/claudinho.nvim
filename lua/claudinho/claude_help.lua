---@brief [[
--- Reads and interprets the `claude --help` of the command in `terminal_cmd`, so `:Claudinho new` can validate and
--- complete the options it passes on. `parse` is pure; `get`, `prefetch` and `status` read once per command and keep the
--- result (success or failure) for the Neovim session.
---@brief ]]
---@module 'claudinho.claude_help'
local M = {}

local logger = require("claudinho.logger")
local utils = require("claudinho.utils")

---The time the `--help` run may take, in milliseconds.
M.TIMEOUT_MS = 2000

---@param text string
---@return string
local function trim(text)
  return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

---@param text string
---@param separator string Plain text
---@return string[]
local function split(text, separator)
  local parts, from = {}, 1
  while true do
    local at, to = text:find(separator, from, true)
    if not at then
      parts[#parts + 1] = text:sub(from)
      return parts
    end
    parts[#parts + 1] = text:sub(from, at - 1)
    from = to + 1
  end
end

---@param placeholder string|nil
---@return "none"|"required"|"optional"|"list"
local function value_kind(placeholder)
  if not placeholder then
    return "none"
  end
  if placeholder:match("%.%.%.>$") or placeholder:match("%.%.%.%]$") then
    return "list"
  end
  if placeholder:sub(1, 1) == "<" then
    return "required"
  end
  return "optional"
end

---The quoted items of "(choices: ...)", up to the first item that is not quoted (`default: "host"`).
---@param description string
---@return string[]|nil
local function parse_choices(description)
  local _, start = description:find("(choices: ", 1, true)
  if not start then
    return nil
  end
  local close = description:find(")", start + 1, true)
  if not close then
    return nil
  end
  local choices = {}
  for _, item in ipairs(split(description:sub(start + 1, close - 1), ", ")) do
    local name = item:match('^"(.*)"$')
    if not name then
      break
    end
    choices[#choices + 1] = name
  end
  return choices
end

---The last parenthesis of the description that is a list of words: `(low, medium, high)`.
---@param description string
---@return string[]|nil
local function parse_levels(description)
  local found
  for inner in description:gmatch("%(([^()]*)%)") do
    local items = split(inner, ", ")
    local words = #items >= 2
    for _, item in ipairs(items) do
      if not item:match("^%w+$") then
        words = false
        break
      end
    end
    if words then
      found = items
    end
  end
  return found
end

---@param head string The flags of the first line of an entry, e.g. "--allowedTools, --allowed-tools <tools...>"
---@param description string
---@return ClaudinhoCliOption|nil
local function build_option(head, description)
  local at = head:find("[<%[]")
  local names_text = trim(at and head:sub(1, at - 1) or head)
  local placeholder = at and trim(head:sub(at)) or nil
  local names = {}
  for _, name in ipairs(split(names_text, ", ")) do
    if name:match("^%-%S+$") then
      names[#names + 1] = name
    end
  end
  if #names == 0 then
    return nil
  end
  local kind = value_kind(placeholder)
  local option = {
    long = names[#names],
    names = names,
    value = kind,
    placeholder = placeholder,
    choices = parse_choices(description),
    repeatable = kind == "list" or description:find("(default: [])", 1, true) ~= nil,
  }
  if not option.choices then
    for _, name in ipairs(names) do
      if name == "--effort" then
        option.levels = parse_levels(description)
      end
    end
  end
  return option
end

---Interprets the text of `claude --help`.
---@param text string
---@return ClaudinhoCliHelp|nil help
---@return string|nil reason
function M.parse(text)
  local options, by_name = {}, {}
  local in_section, head, parts = false, nil, nil

  local function flush()
    if head then
      local option = build_option(head, table.concat(parts, " "))
      if option then
        options[#options + 1] = option
        for _, name in ipairs(option.names) do
          by_name[name] = option
        end
      end
    end
    head, parts = nil, nil
  end

  for line in ((type(text) == "string" and text or "") .. "\n"):gmatch("(.-)\r?\n") do
    if not in_section then
      in_section = line:match("^Options:%s*$") ~= nil
    elseif line:match("^%S") then
      break
    elseif line:match("^%s*$") then
      flush()
    elseif line:match("^  %-") then
      flush()
      local body = line:gsub("%s+$", "")
      local gap_start, gap_end = body:find("  +", 3)
      if gap_start then
        head, parts = body:sub(3, gap_start - 1), { trim(body:sub(gap_end + 1)) }
      else
        head, parts = body:sub(3), {}
      end
    elseif head and line:match("^   ") then
      parts[#parts + 1] = trim(line)
    end
  end
  flush()

  if not by_name["--settings"] then
    return nil, "no Claude options in the output"
  end
  return { options = options, by_name = by_name }
end

---@alias ClaudinhoCliHelpResult { help: ClaudinhoCliHelp|nil, reason: string|nil }

---@type table<string, ClaudinhoCliHelpResult>
local cache = {}
---@type table<string, vim.SystemObj>
local reading = {}

---@return number nanoseconds
local function now()
  local uv = vim.uv
  return uv and uv.hrtime() or os.time() * 1e9
end

---@param cmd string|nil
---@return string
local function key_of(cmd)
  if cmd == nil or cmd == "" then
    return "claude"
  end
  return cmd
end

---@param result vim.SystemCompleted
---@return ClaudinhoCliHelpResult
local function interpret(result)
  if result.code == 124 then
    return { reason = ("timed out after %d ms"):format(M.TIMEOUT_MS) }
  elseif result.code ~= 0 then
    return { reason = ("exited with code %d"):format(result.code) }
  end
  local help, reason = M.parse(result.stdout or "")
  if not help then
    return { reason = reason }
  end
  return { help = help }
end

---Stores the result of the reading of a key, once.
---@param key string
---@param result ClaudinhoCliHelpResult
---@param started integer
local function finish(key, result, started)
  reading[key] = nil
  if cache[key] then
    return
  end
  cache[key] = result
  local elapsed = math.floor((now() - started) / 1e6)
  if result.help then
    logger.debug("new", "claude --help read for", key, "in", elapsed, "ms:", #result.help.options, "options")
  else
    logger.debug("new", "claude --help failed for", key, "in", elapsed, "ms:", result.reason)
  end
end

---Starts the reading of a key, when it has neither a result nor a reading in course.
---@param key string
---@return boolean started false when it is already read or reading
local function start(key)
  if cache[key] or reading[key] then
    return false
  end
  local started = now()
  local argv = utils.parse_command(key)
  if #argv == 0 then
    cache[key] = { reason = "'' is not executable" }
    return false
  end
  argv[#argv + 1] = "--help"
  local ok, object = pcall(vim.system, argv, { text = true, timeout = M.TIMEOUT_MS }, function(result)
    -- A fast event context: the result goes into the cache from the main loop.
    vim.schedule(function()
      finish(key, interpret(result), started)
    end)
  end)
  if not ok then
    finish(key, { reason = ("'%s' is not executable"):format(argv[1]) }, started)
    return false
  end
  if not cache[key] then
    reading[key] = object
  end
  return true
end

---Starts the asynchronous reading of the `--help` of `cmd`, unless it was read or is being read.
---@param cmd string|nil The `terminal_cmd` of the config
function M.prefetch(cmd)
  start(key_of(cmd))
end

---Returns the interpreted `--help` of `cmd`, waiting for the reading in course or reading it now.
---@param cmd string|nil The `terminal_cmd` of the config
---@return ClaudinhoCliHelp|nil help
---@return string|nil reason
function M.get(cmd)
  local key = key_of(cmd)
  start(key)
  local object = reading[key]
  if object then
    local started = now()
    finish(key, interpret(object:wait()), started)
  end
  local result = cache[key]
  return result.help, result.reason
end

---@param cmd string|nil The `terminal_cmd` of the config
---@return ClaudinhoCliHelpStatus
function M.status(cmd)
  local key = key_of(cmd)
  local result = cache[key]
  if result then
    if result.help then
      return { state = "ok", count = #result.help.options }
    end
    return { state = "failed", reason = result.reason }
  end
  if reading[key] then
    return { state = "reading" }
  end
  return { state = "unread" }
end

---Forgets every reading (tests).
function M._reset()
  cache, reading = {}, {}
end

return M
