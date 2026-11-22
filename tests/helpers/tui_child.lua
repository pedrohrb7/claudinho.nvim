--- A child Neovim for the specs that need real mouse input and a real terminal: `nvim --embed --headless --clean`,
--- driven over RPC (the way an embedding UI drives it), with the real plugin set up and the TUI stub
--- `tests/bin/claude_tui.lua` as the command of its tabs. The parent never touches the child's state directly: it runs
--- Lua in the child with `exec` and reads values back. It needs a real Neovim.
---
--- Files of the stubs are in `child.tui_dir`: `<port>.log` (bytes the stub received) and `<port>.screen` (write a screen
--- name there to change what the stub draws); see tests/bin/claude_tui.lua.
local http_post = require("tests.helpers.http_post")
local tab_env = require("tests.helpers.tab_env")
local tui_stub = require("tests.helpers.tui_stub")

local M = {}

local repo = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")

---@class TuiChild
---@field chan integer RPC channel of the child
---@field job integer
---@field env TabEnv
---@field tui_dir string
local Child = {}
Child.__index = Child

---Run Lua in the child and give back its value. The code is a function body: `return ...` hands a value back.
---@param code string
---@param ... any Arguments, as `...` in the code
---@return any
function Child:exec(code, ...)
  return vim.rpcrequest(self.chan, "nvim_exec_lua", code, { ... })
end

---Wait until the code, run in the child, returns something truthy.
---@param code string
---@param timeout_ms integer|nil Default 3000
---@param ... any
---@return boolean ok
function Child:wait(code, timeout_ms, ...)
  local args = { ... }
  return vim.wait(timeout_ms or 3000, function()
    return self:exec(code, unpack(args)) and true or false
  end, 10)
end

---Send a mouse event to the child's grid.
---@param button string "left", "right", "middle" or "wheel"
---@param action string "press", "release", "drag" or "up"
---@param row integer 0-based
---@param col integer 0-based
function Child:mouse(button, action, row, col)
  vim.rpcrequest(self.chan, "nvim_input_mouse", button, action, "", 0, row, col)
end

---A click: press and release.
---@param button string
---@param row integer
---@param col integer
function Child:click(button, row, col)
  self:mouse(button, "press", row, col)
  if self.hold_ms then
    self:settle(self.hold_ms)
  end
  self:mouse(button, "release", row, col)
end

---Type keys in the child as the user does (`nvim_input`).
---@param keys string
function Child:input(keys)
  vim.rpcrequest(self.chan, "nvim_input", keys)
end

---Let the child's event loop run for a while and come back.
---@param ms integer
function Child:settle(ms)
  vim.wait(ms, function()
    return false
  end, 10)
  self:exec("return 1")
end

---POST a statusline body to a tab of the child, as the relay of that tab would.
---@param number integer Tab number
---@param body table|string The JSON of the status line
---@return HttpPostResult
function Child:post(number, body)
  local info = self:exec(
    "local s = require('claudinho.sessions').state.tabs[...] return { port = s.lock_port, token = s.token }",
    number
  )
  local text = type(body) == "string" and body or vim.json.encode(body)
  return http_post.post(info.port, "/claudinho/statusline", text, { ["X-Claudinho-Token"] = info.token })
end

---The port of a tab of the child.
---@param number integer
---@return integer port
function Child:port(number)
  return self:exec("return require('claudinho.sessions').state.tabs[...].lock_port", number)
end

---Change the screen the stub of a tab draws.
---@param number integer Tab number
---@param name string Screen name (see tests/bin/claude_tui.lua), or `blank`
function Child:screen(number, name)
  tui_stub.set_screen(self.tui_dir, self:port(number), name)
end

---The bytes the stub of a tab has received so far.
---@param number integer
---@return string bytes Empty when it received nothing
function Child:received(number)
  return tui_stub.received(self.tui_dir, self:port(number))
end

---Forget the bytes the stub of a tab has received.
---@param number integer
function Child:clear_received(number)
  tui_stub.clear_received(self.tui_dir, self:port(number))
end

---Where a region of the status line of the Claude window is on the screen, as the mouse sees it.
---@param region "model"|"effort"|"mode"|"usage"
---@return { row: integer, col: integer } cell 0-based; a cell inside the region
function Child:cell(region)
  return self:exec(
    [[
    local region = ...
    local ids = { model = 1, effort = 2, mode = 3 }
    local win = require("claudinho.ui.window").win()
    local data = require("claudinho.sessions").active().data
    local base, row, width
    if vim.o.laststatus == 3 then
      -- The global line holds the status in the columns of the Claude window only (the band).
      local band = require("claudinho.ui.status").band(win)
      base, row, width = band.pad, vim.o.lines - vim.o.cmdheight - 1, band.width
    else
      local pos = vim.api.nvim_win_get_position(win)
      base, row, width = pos[2], pos[1] + vim.api.nvim_win_get_height(win), vim.api.nvim_win_get_width(win)
    end
    if region == "usage" then
      return { row = row, col = base + width - 2 }
    end
    local offset = 0
    for _, item in ipairs(require("claudinho.ui.status").items(data)) do
      if item.id == ids[region] then
        return { row = row, col = base + offset + 1 }
      end
      offset = offset + vim.fn.strdisplaywidth(item.text) + 3
    end
    error("no region " .. region)
  ]],
    region
  )
end

---Click a region of the status line.
---@param region "model"|"effort"|"mode"|"usage"
---@param button string|nil Default "left"
function Child:click_region(region, button)
  local cell = self:cell(region)
  self:click(button or "left", cell.row, cell.col)
end

---The mode of the child and the window that has the focus.
---@return { mode: string, in_claude: boolean }
function Child:state()
  return self:exec([[
    return {
      mode = vim.api.nvim_get_mode().mode,
      in_claude = vim.api.nvim_get_current_win() == require("claudinho.ui.window").win(),
    }
  ]])
end

---Put the focus and the mode where a user would be: the editor window or the Claude window, in normal mode, insert
---mode or terminal mode. Normal mode in the Claude window is `nt`.
---@param where "editor"|"claude"
---@param mode "n"|"i"|"t"
function Child:focus(where, mode)
  local wanted = mode
  if where == "claude" and mode == "n" then
    wanted = "nt"
  end
  -- Leaving insert or terminal mode takes one pass of the loop; the next steps wait for it.
  self:exec("vim.cmd.stopinsert()")
  assert(self:wait("return vim.api.nvim_get_mode().mode:sub(1, 1) == 'n'", 2000), "the child stayed in insert mode")
  self:exec(
    [[
    local where, mode = ...
    local claude = require("claudinho.ui.window").win()
    local target = claude
    if where == "editor" then
      for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if win ~= claude then
          target = win
        end
      end
    end
    vim.api.nvim_set_current_win(target)
    if mode == "t" then
      vim.cmd.startinsert()
    end
  ]],
    where,
    mode
  )
  if mode == "i" then
    self:input("i")
  end
  assert(
    self:wait("return vim.api.nvim_get_mode().mode == ...", 2000, wanted),
    ("the child did not reach mode %s in the %s window"):format(wanted, where)
  )
end

---Stop the child and remove its folder.
function Child:stop()
  if self.job then
    pcall(vim.rpcnotify, self.chan, "nvim_command", "silent! qa!")
    local exited = vim.wait(1500, function()
      return vim.fn.jobwait({ self.job }, 0)[1] ~= -1
    end, 10)
    if not exited then
      pcall(vim.fn.jobstop, self.job)
    end
    self.job = nil
  end
  tab_env.remove(self.env)
end

---@class TuiChildOpts
---@field columns integer|nil Default 120
---@field lines integer|nil Default 40
---@field laststatus integer|nil Default 2
---@field layout string|nil `window.layout` of the plugin, default "right"
---@field config table|nil Merged over the plugin configuration
---@field screen string|nil The screen the stubs draw at start (CLAUDINHO_TUI_SCREEN)
---@field tabs integer|nil How many tabs to open, default 1; tab 1 is the active one afterwards

---Start a child with the plugin set up and `tabs` running tabs.
---@param opts TuiChildOpts|nil
---@return TuiChild
function M.start(opts)
  opts = opts or {}
  local env = tab_env.new()
  local tui_dir = env.root .. "/tui"
  vim.fn.mkdir(tui_dir, "p")
  local child_env = {
    PATH = vim.env.PATH,
    HOME = env.home,
    CLAUDE_CONFIG_DIR = env.config_dir,
    TMPDIR = env.root,
    XDG_STATE_HOME = env.root .. "/state",
    XDG_CONFIG_HOME = env.root .. "/xdgconfig",
    XDG_DATA_HOME = env.root .. "/xdgdata",
    CLAUDINHO_TUI_DIR = tui_dir,
  }
  if opts.screen then
    child_env.CLAUDINHO_TUI_SCREEN = opts.screen
  end
  local job = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "--clean", "-i", "NONE" }, {
    rpc = true,
    clear_env = true,
    env = child_env,
  })
  assert(job > 0, "the child Neovim did not start")
  local child = setmetatable({ chan = job, job = job, env = env, tui_dir = tui_dir }, Child)

  local ok, err = pcall(function()
    child:exec(
      [[
      local o = ...
      vim.opt.runtimepath:prepend(o.repo)
      vim.o.columns = o.columns
      vim.o.lines = o.lines
      vim.o.laststatus = o.laststatus
      vim.cmd.runtime("plugin/claudinho.lua")
      require("claudinho.lockfile").lock_dir = o.lock_dir
      require("claudinho").setup(vim.tbl_deep_extend("force", {
        terminal_cmd = o.terminal_cmd,
        port_range = { min = 20000, max = 40000 },
        window = { layout = o.layout, right = { width = 0.8 }, left = { width = 0.8 } },
        env = { HOME = o.home, CLAUDE_CONFIG_DIR = o.config_dir },
        notify = false,
      }, o.config))
      -- Replies of the plugin (vim.notify, WARN) are kept for the spec.
      _G.replies = {}
      vim.notify = function(msg) table.insert(_G.replies, msg) end
      for _ = 1, o.tabs do
        assert(require("claudinho.sessions").new())
      end
    ]],
      {
        repo = repo,
        columns = opts.columns or 120,
        lines = opts.lines or 40,
        laststatus = opts.laststatus or 2,
        lock_dir = env.lock_dir,
        terminal_cmd = tui_stub.cmd(),
        layout = opts.layout or "right",
        home = env.home,
        config_dir = env.config_dir,
        config = opts.config or vim.empty_dict(),
        tabs = opts.tabs or 1,
      }
    )
  end)
  if not ok then
    child:stop()
    error(err, 0)
  end
  return child
end

---Wait for a tab of the child to draw a screen the plugin reads as the given mode.
---@param child TuiChild
---@param number integer
---@param mode string|nil
---@param timeout_ms integer|nil
---@return boolean
function M.wait_mode(child, number, mode, timeout_ms)
  return child:wait(
    [[
    local n, mode = ...
    local s = require("claudinho.sessions").state.tabs[n]
    local screen = require("claudinho.sources.tui_screen").read(s.buf)
    return screen ~= nil and screen.mode == mode
  ]],
    timeout_ms,
    number,
    mode
  )
end

return M
