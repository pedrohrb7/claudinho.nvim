---@brief [[
--- Finds the `statusLine` of the user's own Claude Code settings, so the relay of a tab can run it after posting. The
--- plugin's `--settings` file overrides the user's `statusLine`, which would otherwise never run in the tabs.
---
--- Resolution follows Claude's precedence without managed settings (a managed `statusLine` outranks `--settings` and
--- runs natively): the first file with a `statusLine` key wins, among `<cwd>/.claude/settings.local.json`,
--- `<cwd>/.claude/settings.json` and `${CLAUDE_CONFIG_DIR}/settings.json` (or `~/.claude/settings.json`).
---@brief ]]
---@module 'claudinho.user_statusline'
local M = {}

---The marker of the plugin's own relay command. The relay (sources/relay.lua) repeats this literal to stay standalone.
M.RELAY_MARKER = "claudinho/sources/relay.lua"

---@class ClaudinhoUserStatusline
---@field command string
---@field refresh_interval integer|nil

---@param path string
---@return string|nil
local function read_file(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local content = file:read("*a")
  file:close()
  return content
end

---The files to look at, highest precedence first.
---@param cwd string
---@param getenv fun(name: string): string|nil
---@return string[]
local function candidates(cwd, getenv)
  local config_dir = getenv("CLAUDE_CONFIG_DIR")
  if not config_dir or config_dir == "" then
    config_dir = (getenv("HOME") or "") .. "/.claude"
  end
  return {
    cwd .. "/.claude/settings.local.json",
    cwd .. "/.claude/settings.json",
    config_dir .. "/settings.json",
  }
end

---Resolve the user's `statusLine` command for a folder.
---@param cwd string The folder of the tab
---@param deps { read: (fun(path: string): string|nil), getenv: (fun(name: string): string|nil), decode: (fun(text: string): any) }|nil Replaced in tests
---@return ClaudinhoUserStatusline|nil resolved Nil when there is no usable command statusLine
function M.resolve(cwd, deps)
  local read = deps and deps.read or read_file
  local getenv = deps and deps.getenv or os.getenv
  local decode = deps and deps.decode or vim.json.decode
  if type(cwd) ~= "string" or cwd == "" then
    return nil
  end
  for _, path in ipairs(candidates(cwd, getenv)) do
    local text = read(path)
    local ok, data = pcall(decode, text or "")
    if ok and type(data) == "table" and data.statusLine ~= nil then
      local entry = data.statusLine
      if type(entry) ~= "table" or entry.type ~= "command" then
        return nil
      end
      local command = entry.command
      if type(command) ~= "string" or command == "" or command:find(M.RELAY_MARKER, 1, true) then
        return nil
      end
      local interval = entry.refreshInterval
      if type(interval) ~= "number" or interval < 1 or interval % 1 ~= 0 then
        interval = nil
      end
      return { command = command, refresh_interval = interval }
    end
  end
  return nil
end

return M
