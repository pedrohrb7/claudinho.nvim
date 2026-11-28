---@brief [[
--- The options of `:Claudinho new <options>`: validation against the interpreted `claude --help`, removal of the
--- options a tab overrides from the `terminal_cmd`, the permission mode of the tab, and the completion. Pure: no
--- Neovim API, no I/O.
---@brief ]]
---@module 'claudinho.new_args'
local M = {}

local RESUME = "new always starts a new conversation; tab-restart resumes one"
local OUTSIDE = "the session would run outside the tab's terminal"
local EXITS = "it prints and exits"
local NO_TUI = "it answers and exits without opening the Claude TUI"

-- names -> reason (rule 6); short and long names, as the plan lists them
M.RESERVED = {
  ["--settings"] = "the plugin passes the session's own settings file",
  ["--ide"] = "the tab already connects to its own Neovim server",
  ["-r"] = RESUME,
  ["--resume"] = RESUME,
  ["-c"] = RESUME,
  ["--continue"] = RESUME,
  ["--fork-session"] = RESUME,
  ["--from-pr"] = RESUME,
  ["--teleport"] = RESUME,
  ["--session-id"] = RESUME,
  ["-p"] = NO_TUI,
  ["--print"] = NO_TUI,
  ["--bg"] = OUTSIDE,
  ["--background"] = OUTSIDE,
  ["--desktop"] = OUTSIDE,
  ["--cloud"] = OUTSIDE,
  ["--environment"] = OUTSIDE,
  ["--tmux"] = OUTSIDE,
  ["-h"] = EXITS,
  ["--help"] = EXITS,
  ["-v"] = EXITS,
  ["--version"] = EXITS,
  ["--bare"] = "Claude does not connect to Neovim in bare mode", -- M13; user decision 2026-11-27
}

-- rule 12: accepted beyond what --help lists (measured M5, M6); never offered by the completion except ultracode
M.EXTRA_VALUES = { ["--permission-mode"] = { "default" }, ["--effort"] = { "ultracode" } }

-- rules 15 and 42: without --help; values of Claude Code 2.1.328, the same in 2.1.332
M.FALLBACK = {
  { long = "--model", placeholder = "<model>" },
  { long = "--effort", placeholder = "<level>", values = { "low", "medium", "high", "xhigh", "max", "ultracode" } },
  {
    long = "--permission-mode",
    placeholder = "<mode>",
    values = { "acceptEdits", "auto", "bypassPermissions", "manual", "dontAsk", "plan" },
  },
}

local FALLBACK_LONG = {}
for _, entry in ipairs(M.FALLBACK) do
  FALLBACK_LONG[entry.long] = true
end

local MODE_NAMES = { "--permission-mode", "--dangerously-skip-permissions" }

---The options known without `--help`: the three of FALLBACK (value required, once) and the bypass flag.
---@type table<string, ClaudinhoCliOption>
local REDUCED = {}
for _, entry in ipairs(M.FALLBACK) do
  REDUCED[entry.long] = {
    long = entry.long,
    names = { entry.long },
    value = "required",
    placeholder = entry.placeholder,
    repeatable = false,
  }
end
REDUCED["--dangerously-skip-permissions"] = {
  long = "--dangerously-skip-permissions",
  names = { "--dangerously-skip-permissions" },
  value = "none",
  repeatable = false,
}

---@param words string[]
---@return string
local function join(words)
  return table.concat(words, ", ")
end

---@param list string[]
---@param value string
---@return boolean
local function contains(list, value)
  for _, item in ipairs(list) do
    if item == value then
      return true
    end
  end
  return false
end

---@param word string
---@return boolean
local function starts_with_dash(word)
  return word:sub(1, 1) == "-"
end

---@param name string
---@param help ClaudinhoCliHelp|nil
---@return ClaudinhoCliOption|nil
local function lookup(name, help)
  if help then
    return help.by_name[name]
  end
  return REDUCED[name]
end

---@param option ClaudinhoCliOption
---@return boolean
local function is_reserved(option)
  for _, name in ipairs(option.names) do
    if M.RESERVED[name] then
      return true
    end
  end
  return false
end

---The name of a word and its inline value: `--model=x` gives `--model`, `x`; short names have no inline value.
---@param word string
---@return string name
---@return string|nil inline
local function split_word(word)
  if word:sub(1, 2) == "--" then
    local eq = word:find("=", 1, true)
    if eq then
      return word:sub(1, eq - 1), word:sub(eq + 1)
    end
  end
  return word, nil
end

---@param option ClaudinhoCliOption
---@return string
local function label(option)
  return option.long .. " " .. (option.placeholder or "")
end

---@param option ClaudinhoCliOption
---@return string
local function dedup_key(option)
  if option.long == "--permission-mode" or option.long == "--dangerously-skip-permissions" then
    return "mode"
  end
  return option.long
end

---@param option ClaudinhoCliOption
---@return boolean
local function dedup_once(option)
  if dedup_key(option) == "mode" then
    return true
  end
  return (option.value == "required" or option.value == "optional") and not option.repeatable
end

---@param option ClaudinhoCliOption
---@param values string[]
---@return string|nil message
local function check_values(option, values)
  local allowed, shown
  if option.choices then
    shown = option.choices
    allowed = { unpack(shown) }
    for _, extra in ipairs(M.EXTRA_VALUES[option.long] or {}) do
      allowed[#allowed + 1] = extra
    end
  elseif option.long == "--effort" and option.levels then
    shown = { unpack(option.levels) }
    for _, extra in ipairs(M.EXTRA_VALUES["--effort"]) do
      shown[#shown + 1] = extra
    end
    allowed = shown
  else
    return nil
  end
  for _, value in ipairs(values) do
    if not contains(allowed, value) then
      return ("option '%s' argument '%s' is invalid. Allowed choices are %s."):format(label(option), value, join(shown))
    end
  end
  return nil
end

---Reads the item that starts at `words[i]`.
---@param words string[]
---@param i integer
---@param help ClaudinhoCliHelp|nil
---@return table|nil item { key = string|nil, once = boolean, words = string[] }
---@return integer|string next The index after the item, or the message
local function read_item(words, i, help)
  local word = words[i]
  if not starts_with_dash(word) or word == "-" or word == "--" then
    if help or i == 1 then
      return nil, ("'%s' is not an option"):format(word)
    end
    return { once = false, words = { word } }, i + 1
  end

  local name, inline = split_word(word)
  if not help and word:sub(2, 2) ~= "-" then
    -- A short name only stands on its own (`-c`, never `-cp` or `-r<id>`): without the help, a longer single-dash word
    -- could hide a reserved option, so it is refused as when the help was read.
    local short = word:match("^([^=]*)")
    if #short > 2 then
      return nil, ("unknown option '%s'"):format(word)
    end
  end
  local known = help and help.by_name[name]
  if M.RESERVED[name] or (known and is_reserved(known)) then
    return nil, ("%s can't be used with new (%s)"):format(name, M.RESERVED[name] or M.RESERVED[known.names[1]] or "")
  end
  local option = lookup(name, help)
  if not option then
    if help then
      return nil, ("unknown option '%s'"):format(word)
    end
    return { once = false, words = { word } }, i + 1
  end

  local missing = ("option '%s' argument missing"):format(label(option))
  local values, last = {}, i
  if option.value == "none" then
    if inline then
      return nil, ("option '%s' takes no value"):format(option.long)
    end
  elseif option.value == "required" then
    if inline ~= nil then
      if inline == "" then
        return nil, missing
      end
      values[1] = inline
    else
      local following = words[i + 1]
      if following == nil or (starts_with_dash(following) and #following > 1) then
        return nil, missing
      end
      values[1], last = following, i + 1
    end
  elseif option.value == "optional" then
    if inline ~= nil then
      if inline == "" then
        return nil, missing
      end
      values[1] = inline
    elseif words[i + 1] and not starts_with_dash(words[i + 1]) then
      values[1], last = words[i + 1], i + 1
    end
  else
    if inline ~= nil and inline ~= "" then
      values[1] = inline
    end
    while words[last + 1] and not starts_with_dash(words[last + 1]) do
      last = last + 1
      values[#values + 1] = words[last]
    end
    if #values == 0 then
      return nil, missing
    end
  end

  local err = check_values(option, values)
  if err then
    return nil, err
  end
  return {
    key = dedup_key(option),
    once = dedup_once(option),
    words = { unpack(words, i, last) },
  },
    last + 1
end

---Validates the words of `:Claudinho new` and removes the repeated options (the last one wins).
---@param words string[] The words of the new subcommand, as `utils.parse_command` splits them
---@param help ClaudinhoCliHelp|nil The interpreted `claude --help`; nil for the reduced validation
---@return string[]|nil args The words for the `claude`
---@return string|nil message The text after `[Claudinho] new: `
function M.validate(words, help)
  local items = {}
  local i = 1
  while i <= #words do
    local item, next_i = read_item(words, i, help)
    if not item then
      return nil, next_i --[[@as string]]
    end
    items[#items + 1] = item
    i = next_i --[[@as integer]]
  end

  local last = {}
  for index, item in ipairs(items) do
    if item.once then
      last[item.key] = index
    end
  end
  local args = {}
  for index, item in ipairs(items) do
    if not item.once or last[item.key] == index then
      for _, word in ipairs(item.words) do
        args[#args + 1] = word
      end
    end
  end
  return args
end

---The index of the last word of `argv[i]` and the words the `claude` reads as its value.
---@param option ClaudinhoCliOption
---@param inline boolean Whether the word has `=value`
---@param argv string[]
---@param i integer
---@return integer
local function span_end(option, inline, argv, i)
  if inline and option.value ~= "list" then
    return i
  end
  if option.value == "required" then
    return math.min(i + 1, #argv)
  elseif option.value == "optional" then
    if argv[i + 1] and not starts_with_dash(argv[i + 1]) then
      return i + 1
    end
  elseif option.value == "list" then
    local last = i
    while argv[last + 1] and not starts_with_dash(argv[last + 1]) do
      last = last + 1
    end
    return last
  end
  return i
end

---Removes from `argv` the options that `args` sets again, with their values. `argv[1]` (the program) stays.
---@param argv string[]
---@param args string[]
---@param help ClaudinhoCliHelp|nil
---@return string[] A new list
function M.strip(argv, args, help)
  ---@type table<string, ClaudinhoCliOption>
  local remove = {}
  local mode = false
  for _, word in ipairs(args) do
    if starts_with_dash(word) then
      local option = lookup((split_word(word)), help)
      if option then
        for _, name in ipairs(option.names) do
          remove[name] = option
        end
        mode = mode or dedup_key(option) == "mode"
      end
    end
  end
  if mode then
    for _, name in ipairs(MODE_NAMES) do
      remove[name] = remove[name] or lookup(name, help) or REDUCED[name]
    end
  end

  local result = { argv[1] }
  local i = 2
  while i <= #argv do
    local name, inline = split_word(argv[i])
    local option = remove[name]
    if option then
      i = span_end(option, inline ~= nil, argv, i) + 1
    else
      result[#result + 1] = argv[i]
      i = i + 1
    end
  end
  return result
end

---The permission mode the options start the tab in: the last `--permission-mode` or bypass flag.
---`--allow-dangerously-skip-permissions` does not count.
---@param args string[]
---@return string|nil
function M.start_mode(args)
  local mode
  local i = 1
  while i <= #args do
    local word = args[i]
    if word == "--dangerously-skip-permissions" then
      mode = "bypassPermissions"
    elseif word == "--permission-mode" then
      if args[i + 1] then
        mode = args[i + 1]
        i = i + 1
      end
    elseif word:sub(1, 18) == "--permission-mode=" then
      mode = word:sub(19)
    end
    i = i + 1
  end
  return mode
end

---@param number integer The tab number
---@param args string[]
---@return string|nil
function M.mode_warning(number, args)
  local mode = M.start_mode(args)
  if mode == "bypassPermissions" then
    return ("Claude %d started in bypassPermissions mode: every tool runs without asking"):format(number)
  elseif mode == "dontAsk" then
    return ("Claude %d started in dontAsk mode: every tool that would ask is denied"):format(number)
  end
  return nil
end

---@param values string[]
---@param prefix string
---@param head string|nil Put in front of each value
---@return string[]
local function filter(values, prefix, head)
  local result = {}
  for _, value in ipairs(values) do
    local text = (head or "") .. value
    if text:sub(1, #prefix) == prefix then
      result[#result + 1] = text
    end
  end
  return result
end

---The values offered for `--model`, `--effort` or `--permission-mode`.
---@param long string
---@param help ClaudinhoCliHelp|nil
---@param models table[]|nil
---@return string[]
local function values_of(long, help, models)
  if long == "--model" then
    local values, seen = {}, {}
    for _, model in ipairs(models or {}) do
      local value = type(model) == "table" and model.value or nil
      if type(value) == "string" and value ~= "" and not value:find("%s") and not seen[value] then
        seen[value] = true
        values[#values + 1] = value
      end
    end
    return values
  end
  local option = help and help.by_name[long]
  local values
  if long == "--effort" then
    values = option and (option.levels or option.choices)
    if values then
      values = { unpack(values) }
      for _, extra in ipairs(M.EXTRA_VALUES["--effort"]) do
        if not contains(values, extra) then
          values[#values + 1] = extra
        end
      end
      return values
    end
  elseif option and option.choices then
    return { unpack(option.choices) }
  end
  for _, entry in ipairs(M.FALLBACK) do
    if entry.long == long then
      return { unpack(entry.values or {}) }
    end
  end
  return {}
end

---The completion candidates after `:Claudinho new `.
---@param arg_lead string The word being completed
---@param previous_words string[] The complete words after `new`
---@param help ClaudinhoCliHelp|nil
---@param models table[]|nil The `models` of the config
---@return string[]
function M.complete(arg_lead, previous_words, help, models)
  arg_lead = arg_lead or ""
  previous_words = previous_words or {}

  for _, long in ipairs({ "--model", "--effort", "--permission-mode" }) do
    if arg_lead:sub(1, #long + 1) == long .. "=" then
      return filter(values_of(long, help, models), arg_lead, long .. "=")
    end
  end

  local previous = previous_words[#previous_words]
  local option = previous and lookup(previous, help)
  if option then
    if option.long == "--model" or option.long == "--effort" or option.long == "--permission-mode" then
      return filter(values_of(option.long, help, models), arg_lead)
    elseif (option.value == "required" or option.value == "list") and not starts_with_dash(arg_lead) then
      return {}
    end
  end

  local present = {}
  for _, word in ipairs(previous_words) do
    if starts_with_dash(word) then
      local found = lookup((split_word(word)), help)
      if found then
        present[found.long] = true
      end
    end
  end

  local names = {}
  for _, entry in ipairs(M.FALLBACK) do
    if not present[entry.long] then
      names[#names + 1] = entry.long
    end
  end
  if help then
    for _, entry in ipairs(help.options) do
      if not FALLBACK_LONG[entry.long] and not is_reserved(entry) then
        names[#names + 1] = entry.long
      end
    end
  end
  return filter(names, arg_lead)
end

return M
