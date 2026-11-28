-- Stand-in for the Claude Code TUI in the integration specs of the interactive status line. It is run by Neovim
-- (`nvim --clean -l tests/bin/claude_tui.lua`) as the `terminal_cmd` of a tab, puts its TTY in raw mode, draws a screen
-- taken from `tests/fixtures/tui/` (the real screens measured in Claude Code), records every byte it receives and
-- changes screen according to a script. Extra arguments (`--settings <file>`, `--model x`) are ignored, but recorded.
--
-- Any `--help` argument makes it print the measured `claude --help` of Claude Code 2.1.332
-- (`tests/fixtures/claude_help/2.1.332.txt`, or the file named by CLAUDINHO_TUI_HELP) and exit 0, as the plugin reads
-- the options of `:Claudinho new` through the command of the tab.
--
-- Environment (all optional):
--   CLAUDINHO_TUI_DIR     Folder of the stub's files; a stub finds its own by the tab port (CLAUDINHO_PORT, set by
--                         the plugin): `<dir>/<port>.log` gets the raw bytes received, in order, and `<dir>/<port>.screen`
--                         is read every 10 ms: when its text changes, the screen it names (its first word; `blank` draws
--                         nothing) is drawn. Words after the first only make the text differ, so the same screen can be
--                         asked for again.
--   CLAUDINHO_TUI_SCRIPT  Path of a JSON file that replaces the built-in script (`SCRIPT` below).
--   CLAUDINHO_TUI_SCREEN  The screen drawn at start; `blank` draws nothing (the footer "arrives later").
--   CLAUDINHO_TUI_HELP    Path of a file printed for `--help` instead of the 2.1.332 fixture.
--   CLAUDINHO_TUI_EXIT    An exit code: the stub prints CLAUDINHO_TUI_EXIT_TEXT (if set) and exits with it at start,
--                         before it draws anything or reads the input, like a `claude` that refuses its arguments.
--   CLAUDINHO_TUI_EXIT_TEXT  The text printed by CLAUDINHO_TUI_EXIT, followed by a line feed (the terminal makes it
--                         CR LF, as it does for the real `claude`).
--
-- With CLAUDINHO_TUI_DIR, `<dir>/<port>.argv` gets the stub's own arguments (the ones after the script), each ended by
-- a NUL byte, written before anything else happens (also when the stub exits at start).
--
-- A script is `{ "screen": <name>, "on": { <bytes>: <target> } }`. `<bytes>` are the last bytes received; `<target>` is
-- a screen name, `"back"` (the screen before the last change) or `{ "cycle": [<name>, ...] }` (the screen after the
-- current one in the list, or the first when the current one is not in it). A screen name is a path under
-- `tests/fixtures/tui/` without `.txt`; a bare name is looked up in `2.1.328/`, `2.1.329/` then `2.1.330/`. A `<target>`
-- can also be `{ "exit": <code> }`: the stub ends with that exit code, the terminal restored.
--
-- The script matches the end of the bytes received, so `/effort\r` also matches `\5\21/effort\r` (the plugin clears a
-- one-row prompt with Ctrl-E, Ctrl-U in the same send). The stub does not edit the prompt it draws.
--
-- Ctrl-C (byte 0x03 in raw mode), the end of the input and SIGTERM end it with the terminal restored; it also ends by
-- itself after 120 s, so a stub that no test stops does not stay.
local uv = vim.uv

local VERSIONS = { "2.1.328", "2.1.329", "2.1.330" }
local MAX_LIFETIME_MS = 120000
local POLL_MS = 10
local KEEP_BYTES = 64

local SHIFT_TAB = "\27[Z"

---The built-in script: Shift+Tab walks the permission modes, `/effort` opens the picker and Esc closes it.
local SCRIPT = {
  screen = "2.1.328/start_no_suggestion",
  on = {
    [SHIFT_TAB] = {
      cycle = {
        "2.1.328/start_no_suggestion",
        "2.1.328/manual",
        "2.1.328/accept_edits",
        "2.1.328/plan",
      },
    },
    ["/effort\r"] = "2.1.328/effort_picker",
    ["\27"] = "back",
  },
}

local here = debug.getinfo(1, "S").source:sub(2)
local fixtures = vim.fn.fnamemodify(here, ":p:h:h") .. "/fixtures/tui/"

---@param path string
---@return string|nil text
local function read_file(path)
  local file = io.open(path, "rb")
  if not file then
    return nil
  end
  local text = file:read("*a")
  file:close()
  return text
end

local args = arg or {}

if args[1] == "--version" then
  io.stdout:write("claude-stub-tui (claudinho.nvim tests)\n")
  os.exit(0)
end

for _, word in ipairs(args) do
  if word == "--help" then
    local help_path = os.getenv("CLAUDINHO_TUI_HELP")
    if not help_path or help_path == "" then
      help_path = vim.fn.fnamemodify(fixtures, ":h:h") .. "/claude_help/2.1.332.txt"
    end
    io.stdout:write(assert(read_file(help_path), "cannot read " .. help_path))
    io.stdout:flush()
    os.exit(0)
  end
end

---The lines of a screen, as the fixture holds them.
---@param name string
---@return string[]|nil lines
local function load_screen(name)
  local candidates = { fixtures .. name .. ".txt" }
  for _, version in ipairs(VERSIONS) do
    table.insert(candidates, fixtures .. version .. "/" .. name .. ".txt")
  end
  for _, path in ipairs(candidates) do
    local text = read_file(path)
    if text then
      local lines = vim.split(text, "\n", { plain = true })
      if lines[#lines] == "" then
        table.remove(lines)
      end
      return lines
    end
  end
  return nil
end

local script = SCRIPT
if (os.getenv("CLAUDINHO_TUI_SCRIPT") or "") ~= "" then
  local text = assert(read_file(os.getenv("CLAUDINHO_TUI_SCRIPT")), "cannot read CLAUDINHO_TUI_SCRIPT")
  script = assert(vim.json.decode(text))
end

local port = os.getenv("CLAUDINHO_PORT") or "0"
local dir = os.getenv("CLAUDINHO_TUI_DIR")
local log_path = dir and (dir .. "/" .. port .. ".log") or nil
local argv_path = dir and (dir .. "/" .. port .. ".argv") or nil
local control_path = dir and (dir .. "/" .. port .. ".screen") or nil

if argv_path then
  local file = io.open(argv_path, "wb")
  if file then
    for _, word in ipairs(args) do
      file:write(word, "\0")
    end
    file:close()
  end
end

local startup_exit = tonumber(os.getenv("CLAUDINHO_TUI_EXIT") or "")
if startup_exit then
  local text = os.getenv("CLAUDINHO_TUI_EXIT_TEXT") or ""
  if text ~= "" then
    io.stdout:write(text, "\n")
    io.stdout:flush()
  end
  os.exit(startup_exit)
end

local tty = uv.new_tty(0, true)
local timer = uv.new_timer()
local restored = false
local done = false
local exit_code = 0

---Put the terminal back the way it was found. Safe to call more than once.
local function restore()
  if restored then
    return
  end
  restored = true
  pcall(function()
    tty:read_stop()
  end)
  pcall(function()
    tty:set_mode(0)
  end)
  pcall(function()
    timer:stop()
    timer:close()
  end)
  io.stdout:write("\27[?25h\27[0m")
  io.stdout:flush()
end

local current ---@type string|nil
local previous ---@type string|nil

---Draw a screen from the top of the terminal, clearing what was there. `blank` draws nothing.
---@param name string
local function draw(name)
  local out = { "\27[2J\27[H" }
  if name ~= "blank" then
    local lines = load_screen(name)
    if not lines then
      error("claude_tui: no screen named " .. name)
    end
    out[#out + 1] = table.concat(lines, "\r\n")
  end
  io.stdout:write(table.concat(out))
  io.stdout:flush()
end

---@param name string
---@param remember boolean|nil
local function show(name, remember)
  if name == current then
    return
  end
  if remember then
    previous = current
  end
  current = name
  draw(name)
end

---@param bytes string
local function log(bytes)
  if not log_path then
    return
  end
  local file = io.open(log_path, "ab")
  if file then
    file:write(bytes)
    file:close()
  end
end

---@param target string|{ cycle: string[] }|{ exit: integer }
local function follow(target)
  if target == "back" then
    if previous then
      local back = previous
      previous = current
      current = back
      draw(back)
    end
  elseif type(target) == "table" and target.exit then
    exit_code = target.exit
    done = true
  elseif type(target) == "table" and target.cycle then
    local index = 0
    for i, name in ipairs(target.cycle) do
      if name == current then
        index = i
      end
    end
    show(target.cycle[index % #target.cycle + 1], true)
  elseif type(target) == "string" then
    show(target, true)
  end
end

local received = ""

---@param data string
local function on_input(data)
  log(data)
  if data:find("\3", 1, true) then
    done = true
    return
  end
  received = (received .. data):sub(-KEEP_BYTES)
  for bytes, target in pairs(script.on or {}) do
    if received:sub(-#bytes) == bytes then
      received = ""
      follow(target)
      return
    end
  end
end

local function run()
  tty:set_mode(1)
  io.stdout:write("\27[?25l")
  show(os.getenv("CLAUDINHO_TUI_SCREEN") or script.screen or "blank")

  tty:read_start(function(err, data)
    if err or not data then
      done = true
      return
    end
    vim.schedule(function()
      local ok, problem = pcall(on_input, data)
      if not ok then
        io.stderr:write(tostring(problem) .. "\n")
        done = true
      end
    end)
  end)

  local last_control
  timer:start(POLL_MS, POLL_MS, function()
    vim.schedule(function()
      if done or not control_path then
        return
      end
      local text = read_file(control_path)
      text = text and vim.trim(text) or nil
      if text and text ~= "" and text ~= last_control then
        last_control = text
        local ok, problem = pcall(show, text:match("^%S+"), true)
        if not ok then
          io.stderr:write(tostring(problem) .. "\n")
          done = true
        end
      end
    end)
  end)

  local signal = uv.new_signal()
  signal:start("sigterm", function()
    done = true
  end)

  vim.wait(MAX_LIFETIME_MS, function()
    return done
  end, 5)
end

local ok, problem = xpcall(run, debug.traceback)
restore()
if not ok then
  io.stderr:write(tostring(problem) .. "\n")
  os.exit(1)
end
os.exit(exit_code)
