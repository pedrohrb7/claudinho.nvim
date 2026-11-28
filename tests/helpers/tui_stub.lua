--- Files of the TUI stub (`tests/bin/claude_tui.lua`) as the specs use them: the command a tab runs, the bytes the stub
--- received, the arguments it was started with and the screen it draws. A stub finds its files in `CLAUDINHO_TUI_DIR`, by the port of its tab.
local M = {}

local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")

local nonce = 0

---@return string cmd `terminal_cmd` of a tab that runs the stub
function M.cmd()
  local path = repo .. "/tests/bin/claude_tui.lua"
  assert(not (path .. vim.v.progpath):find("%s"), "the stub paths must not hold a space")
  assert(vim.fn.filereadable(path) == 1, "missing " .. path)
  return vim.v.progpath .. " --clean -l " .. path
end

---Make a folder for the files of the stubs of one test.
---@return string dir
function M.new_dir()
  local dir = vim.fn.tempname() .. "-claudinho-tui"
  vim.fn.mkdir(dir, "p")
  return dir
end

---@param dir string|nil
function M.remove_dir(dir)
  if dir then
    vim.fn.delete(dir, "rf")
  end
end

---The bytes the stub of a tab has received so far.
---@param dir string
---@param port integer Port of the tab
---@return string bytes Empty when it received nothing
function M.received(dir, port)
  local file = io.open(("%s/%d.log"):format(dir, port), "rb")
  if not file then
    return ""
  end
  local bytes = file:read("*a")
  file:close()
  return bytes
end

---The arguments the stub of a tab was started with (the words after the script, as the plugin built them).
---@param dir string
---@param port integer Port of the tab
---@return string[]|nil argv Nil when the stub wrote none
function M.argv(dir, port)
  local file = io.open(("%s/%d.argv"):format(dir, port), "rb")
  if not file then
    return nil
  end
  local bytes = file:read("*a")
  file:close()
  local words = {}
  for word in bytes:gmatch("([^%z]*)%z") do
    words[#words + 1] = word
  end
  return words
end

---The ports of the stubs that have recorded their arguments, in numeric order: the way to find a stub whose tab is
---gone (a start that failed).
---@param dir string
---@return integer[] ports
function M.ports(dir)
  local ports = {}
  for name, kind in vim.fs.dir(dir) do
    local port = kind == "file" and name:match("^(%d+)%.argv$") or nil
    if port then
      ports[#ports + 1] = tonumber(port)
    end
  end
  table.sort(ports)
  return ports
end

---Forget the bytes received so far.
---@param dir string
---@param port integer
function M.clear_received(dir, port)
  local file = assert(io.open(("%s/%d.log"):format(dir, port), "wb"))
  file:close()
end

---Make the stub of a tab draw a screen (a name as in tests/bin/claude_tui.lua, or `blank`).
---@param dir string
---@param port integer
---@param name string
function M.set_screen(dir, port, name)
  nonce = nonce + 1
  local file = assert(io.open(("%s/%d.screen"):format(dir, port), "w"))
  file:write(("%s %d"):format(name, nonce))
  file:close()
end

return M
