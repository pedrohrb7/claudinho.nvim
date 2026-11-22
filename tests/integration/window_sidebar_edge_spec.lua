-- Real-Neovim check that the Claude window stays the outermost column of its side (layouts `right` and `left`) when
-- a sidebar (neo-tree, nvim-tree) opens at the same edge afterwards, keeping the sidebar's own width and the focus.
-- Under busted's mock vim it is pending; scripts/run_integration_tests_individually.sh runs it in Neovim.
if vim == nil or vim.fn.has("nvim") ~= 1 or (vim.uv or vim.loop) == nil or vim.wait == nil or vim.system == nil then
  describe("window sidebar edge", function()
    pending("needs a real Neovim")
  end)
  return
end

describe("window sidebar edge", function()
  local lockfile = require("claudinho.lockfile")
  local tab_env = require("tests.helpers.tab_env")

  local sessions, window, env, saved_lock_dir, saved_plugin, layout, saved_columns

  local function setup_plugin()
    package.loaded["claudinho"] = {
      state = {
        config = vim.tbl_deep_extend("force", vim.deepcopy(require("claudinho.config").defaults), {
          port_range = { min = 20000, max = 40000 },
          terminal_cmd = env.idle_cmd,
          env = { HOME = env.home, CLAUDE_CONFIG_DIR = env.config_dir },
          window = { layout = layout },
        }),
      },
    }
  end

  ---Opens the Claude window in `name`, with the cursor back in the editor window (unless `keep_focus`).
  ---@return integer claude_win, integer editor_win
  local function open_claude(name, keep_focus)
    layout = name
    setup_plugin()
    local editor = vim.api.nvim_get_current_win()
    assert(sessions.new())
    local claude = assert(window.win())
    if not keep_focus then
      vim.cmd("wincmd p")
      assert.equals(editor, vim.api.nvim_get_current_win())
    end
    return claude, editor
  end

  ---Opens a sidebar with `command` the way a file explorer does, in a scratch buffer.
  ---@return integer win
  local function open_sidebar(command)
    vim.cmd(command)
    local win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(win, vim.api.nvim_create_buf(false, true))
    return win
  end

  ---Waits (bounded) for the scheduled edge check that follows a new window.
  local function settle()
    vim.wait(500, function()
      return false
    end, 10)
  end

  local function col(win)
    return vim.api.nvim_win_get_position(win)[2]
  end

  local function geometry(win)
    return {
      pos = vim.api.nvim_win_get_position(win),
      width = vim.api.nvim_win_get_width(win),
      height = vim.api.nvim_win_get_height(win),
    }
  end

  local function configured_width()
    return math.floor(vim.o.columns * 0.40)
  end

  before_each(function()
    env = tab_env.new()
    layout = nil
    saved_columns = vim.o.columns
    saved_lock_dir = lockfile.lock_dir
    lockfile.lock_dir = env.lock_dir
    saved_plugin = package.loaded["claudinho"]
    package.loaded["claudinho.sessions"] = nil
    package.loaded["claudinho.ui.window"] = nil
    package.loaded["claudinho.ui.tabbar"] = nil
    package.loaded["claudinho.ui.status"] = nil
    sessions = require("claudinho.sessions")
    window = require("claudinho.ui.window")
    vim.cmd("silent! tabonly | silent! only")
    vim.o.columns, vim.o.lines = 200, 50
  end)

  after_each(function()
    sessions.kill_all()
    window.teardown()
    pcall(vim.api.nvim_del_augroup_by_name, "ClaudinhoSessions")
    vim.cmd("stopinsert")
    vim.cmd("silent! tabonly | silent! only")
    vim.o.columns = saved_columns
    package.loaded["claudinho"] = saved_plugin
    package.loaded["claudinho.sessions"] = nil
    package.loaded["claudinho.ui.window"] = nil
    lockfile.lock_dir = saved_lock_dir
    tab_env.remove(env)
  end)

  it("right: a botright sidebar opens inside the Claude window, which keeps its width and the focus stays", function()
    local claude, editor = open_claude("right")

    local tree = open_sidebar("botright 30vsplit")
    settle()

    assert.is_true(col(editor) < col(tree), "editor left of tree")
    assert.is_true(
      col(tree) < col(claude),
      ("order is editor(%d) : tree(%d) : claude(%d)"):format(col(editor), col(tree), col(claude))
    )
    assert.equals(30, vim.api.nvim_win_get_width(tree))
    assert.equals(configured_width(), vim.api.nvim_win_get_width(claude))
    assert.equals(tree, vim.api.nvim_get_current_win())
  end)

  it("left: a topleft sidebar opens inside the Claude window, which keeps its width and the focus stays", function()
    local claude, editor = open_claude("left")

    local tree = open_sidebar("topleft 30vsplit")
    settle()

    assert.is_true(col(tree) < col(editor), "tree left of editor")
    assert.is_true(
      col(claude) < col(tree),
      ("order is claude(%d) : tree(%d) : editor(%d)"):format(col(claude), col(tree), col(editor))
    )
    assert.equals(30, vim.api.nvim_win_get_width(tree))
    assert.equals(configured_width(), vim.api.nvim_win_get_width(claude))
    assert.equals(tree, vim.api.nvim_get_current_win())
  end)

  it("moves nothing when the Claude window is already the outermost column", function()
    local claude, editor = open_claude("right")
    local before = geometry(claude)

    vim.api.nvim_set_current_win(editor)
    vim.cmd("vsplit")
    settle()

    assert.same(before.pos, geometry(claude).pos)
    assert.equals(before.width, geometry(claude).width)
    assert.equals(before.height, geometry(claude).height)
    assert.equals(vim.o.columns, col(claude) + vim.api.nvim_win_get_width(claude))
  end)

  it("bottom: a botright sidebar does not move the Claude window", function()
    local claude = open_claude("bottom")
    local before = geometry(claude)

    local tree = open_sidebar("botright 30vsplit")
    settle()

    -- The sidebar takes its columns from the bottom window (Neovim's own layout), which stays where it was.
    local after = geometry(claude)
    assert.same(before.pos, after.pos)
    assert.equals(before.height, after.height)
    assert.is_true(col(claude) < col(tree), "the bottom window stays left of the sidebar")
  end)

  it("keeps the focus and the terminal mode when the sidebar opens from the Claude window", function()
    local claude = open_claude("right", true)
    vim.api.nvim_set_current_win(claude)
    vim.cmd("startinsert")
    vim.wait(100, function()
      return vim.api.nvim_get_mode().mode == "t"
    end, 10)
    local mode_before = vim.api.nvim_get_mode().mode

    vim.cmd("botright 30vsplit")
    local tree = vim.api.nvim_get_current_win()
    local focus_before = vim.api.nvim_get_current_win()
    settle()

    assert.is_true(
      col(tree) < col(claude),
      ("order is tree(%d) : claude(%d), the Claude window is the outermost"):format(col(tree), col(claude))
    )
    assert.equals(focus_before, vim.api.nvim_get_current_win())
    assert.equals(mode_before, vim.api.nvim_get_mode().mode)
  end)
end)
