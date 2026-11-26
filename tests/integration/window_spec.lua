-- Real-Neovim check of the Claude window: each layout opens with its winbar and statusline and takes the terminal
-- mode, toggle/open/hide/focus, `:q` and `<C-w>c` hiding without ending the process, the tab switch swapping buffer and
-- status, the title from a terminal OSC sequence, `gt`, the float and the diff, and `:q` on the last editor window.
-- Under busted's mock vim it is pending; scripts/run_integration_tests_individually.sh runs it in Neovim.
if vim == nil or vim.fn.has("nvim") ~= 1 or (vim.uv or vim.loop) == nil or vim.wait == nil or vim.system == nil then
  describe("window", function()
    pending("needs a real Neovim")
  end)
  return
end

describe("window", function()
  local uv = vim.uv or vim.loop
  local lockfile = require("claudinho.lockfile")
  local tab_env = require("tests.helpers.tab_env")

  local sessions, window, env, saved_lock_dir, saved_plugin, layout, terminal_cmd

  ---@return table config
  local function make_config()
    return vim.tbl_deep_extend("force", vim.deepcopy(require("claudinho.config").defaults), {
      port_range = { min = 20000, max = 40000 },
      terminal_cmd = terminal_cmd or env.idle_cmd,
      env = { HOME = env.home, CLAUDE_CONFIG_DIR = env.config_dir },
      window = { layout = layout or "right" },
    })
  end

  local function alive(pid)
    return uv.kill(pid, 0) == 0
  end

  local function setup_plugin()
    package.loaded["claudinho"] = { state = { config = make_config() } }
  end

  ---The winbar or statusline of a window as drawn: its `%!` expression evaluated for that window.
  ---@param win integer
  ---@param option "winbar"|"statusline"
  ---@return string
  local function drawn(win, option)
    local expression = vim.api.nvim_get_option_value(option, { scope = "local", win = win })
    assert.is_true(expression:find("^%%!") ~= nil, option .. " is " .. expression)
    vim.g.statusline_winid = win
    local text = vim.api.nvim_eval_statusline(vim.fn.eval(expression:sub(3)), { winid = win })
    return text.str
  end

  -- `startinsert` only takes effect when the command that runs the spec returns to the main loop, so the spec records
  -- the calls instead of reading the mode.
  local real_cmd, startinserts

  ---@param win integer
  ---@return boolean focused_and_asked_for_terminal_mode
  local function in_terminal_mode(win)
    return startinserts > 0 and vim.api.nvim_get_current_win() == win
  end

  local function pause(ms)
    vim.wait(ms, function()
      return false
    end, 10)
  end

  before_each(function()
    env = tab_env.new()
    layout, terminal_cmd = nil, nil
    saved_lock_dir = lockfile.lock_dir
    lockfile.lock_dir = env.lock_dir
    saved_plugin = package.loaded["claudinho"]
    setup_plugin()
    package.loaded["claudinho.sessions"] = nil
    package.loaded["claudinho.ui.window"] = nil
    package.loaded["claudinho.ui.tabbar"] = nil
    package.loaded["claudinho.ui.status"] = nil
    sessions = require("claudinho.sessions")
    window = require("claudinho.ui.window")
    vim.cmd("silent! tabonly | silent! only")
    real_cmd, startinserts = vim.cmd, 0
    vim.cmd = setmetatable({}, {
      __index = real_cmd,
      __call = function(_, command, ...)
        if command == "startinsert" then
          startinserts = startinserts + 1
        end
        return real_cmd(command, ...)
      end,
    })
  end)

  after_each(function()
    vim.cmd = real_cmd
    sessions.kill_all()
    window.teardown()
    pcall(vim.api.nvim_del_augroup_by_name, "ClaudinhoSessions")
    vim.cmd("stopinsert")
    vim.cmd("silent! tabonly | silent! only")
    package.loaded["claudinho"] = saved_plugin
    package.loaded["claudinho.sessions"] = nil
    package.loaded["claudinho.ui.window"] = nil
    lockfile.lock_dir = saved_lock_dir
    tab_env.remove(env)
  end)

  describe("layouts", function()
    local layouts = { "right", "left", "bottom", "float", "tab" }
    for _, name in ipairs(layouts) do
      it(("opens as %s with a winbar and a statusline and takes the terminal mode"):format(name), function()
        layout = name
        setup_plugin()
        local first = assert(sessions.new())

        local win = assert(window.win())
        assert.equals(first.buf, vim.api.nvim_win_get_buf(win))
        assert.is_true(in_terminal_mode(win))
        local bar = drawn(win, "winbar")
        assert.is_true(bar:find("1 Claude 1", 1, true) ~= nil)
        assert.is_true(bar:find("+", 1, true) ~= nil)
        assert.equals("", drawn(win, "statusline"))
        assert.is_true(vim.wo[win].winfixbuf)
        assert.is_false(vim.wo[win].number)
        assert.equals("no", vim.wo[win].signcolumn)
      end)
    end

    it("right takes floor(columns * 0.40) columns on the far right", function()
      local first = assert(sessions.new())
      local win = assert(window.win())
      assert.equals(math.floor(vim.o.columns * 0.40), vim.api.nvim_win_get_width(win))
      assert.is_true(vim.wo[win].winfixwidth)
      assert.equals(first.buf, vim.api.nvim_win_get_buf(win))
      assert.equals(win, vim.fn.win_getid(vim.fn.winnr("$")))
    end)

    ---@return integer left, integer right the two editor windows of the spec
    local function two_editor_splits()
      vim.cmd("vsplit")
      local right = vim.api.nvim_get_current_win()
      vim.cmd("vsplit")
      return vim.api.nvim_get_current_win(), right
    end

    ---@param width integer
    ---@return integer win a simulated explorer on the left edge: a fixed-width window with the NvimTree filetype
    local function open_explorer(width)
      local buf = vim.api.nvim_create_buf(false, true)
      vim.bo[buf].filetype = "NvimTree"
      local win = vim.api.nvim_open_win(buf, false, { split = "left", win = -1, width = width })
      vim.wo[win].winfixwidth = true
      return win
    end

    it("right and left keep a width of 0.30 set by the user", function()
      for _, side in ipairs({ "right", "left" }) do
        window.teardown()
        sessions.kill_all()
        vim.cmd("silent! tabonly | silent! only")
        layout = side
        local config = make_config()
        config.window[side].width = 0.30
        package.loaded["claudinho"] = { state = { config = config } }
        assert(sessions.new())
        local win = assert(window.win())
        assert.equals(math.floor(vim.o.columns * 0.30), vim.api.nvim_win_get_width(win))
      end
    end)

    it("left takes floor(columns * 0.40) columns on column 0, the whole height, beside two editor splits", function()
      layout = "left"
      setup_plugin()
      local first_editor, second_editor = two_editor_splits()
      local first = assert(sessions.new())
      local win = assert(window.win())

      assert.equals(first.buf, vim.api.nvim_win_get_buf(win))
      assert.equals(math.floor(vim.o.columns * 0.40), vim.api.nvim_win_get_width(win))
      assert.is_true(vim.wo[win].winfixwidth)
      local position = vim.api.nvim_win_get_position(win)
      assert.equals(0, position[2])
      for _, editor in ipairs({ first_editor, second_editor }) do
        assert.equals(vim.api.nvim_win_get_position(editor)[1], position[1])
        assert.equals(vim.api.nvim_win_get_height(editor), vim.api.nvim_win_get_height(win))
      end
      local top = vim.fn.winlayout()
      assert.equals("row", top[1])
      assert.equals(4, #top[2], "Claude and three editor windows in one row")
      assert.same({ "leaf", win }, top[2][1])
    end)

    it("left follows window.left.width and ignores window.right.width", function()
      layout = "left"
      local config = make_config()
      config.window.left.width = 0.45
      config.window.right.width = 0.10
      package.loaded["claudinho"] = { state = { config = config } }
      assert(sessions.new())
      local win = assert(window.win())
      assert.equals(math.floor(vim.o.columns * 0.45), vim.api.nvim_win_get_width(win))
    end)

    it("left: open from another Neovim tab and toggle put the window on the left edge there", function()
      layout = "left"
      setup_plugin()
      assert(sessions.new())
      vim.cmd("stopinsert")
      vim.cmd("tabnew")
      two_editor_splits()

      window.open()

      local win = assert(window.win())
      assert.equals(vim.api.nvim_get_current_tabpage(), vim.api.nvim_win_get_tabpage(win))
      assert.equals(0, vim.api.nvim_win_get_position(win)[2])

      window.toggle()
      assert.is_nil(window.win())
      window.toggle()
      win = assert(window.win())
      assert.equals(0, vim.api.nvim_win_get_position(win)[2])
      assert.same({ "leaf", win }, vim.fn.winlayout()[2][1])
    end)

    it("left opens to the left of an explorer that was open, and the explorer keeps its columns", function()
      layout = "left"
      setup_plugin()
      local explorer = open_explorer(30)

      assert(sessions.new())
      local win = assert(window.win())

      assert.equals(0, vim.api.nvim_win_get_position(win)[2])
      assert.is_true(vim.api.nvim_win_get_position(explorer)[2] > 0)
      assert.equals(30, vim.api.nvim_win_get_width(explorer))
    end)

    it("left does not move when an explorer opens after it, and hide plus open bring it back to column 0", function()
      layout = "left"
      setup_plugin()
      assert(sessions.new())
      local win = assert(window.win())
      vim.cmd("stopinsert")
      local explorer = open_explorer(30)

      assert.equals(win, window.win())
      assert.equals(0, vim.api.nvim_win_get_position(explorer)[2])
      assert.is_true(vim.api.nvim_win_get_position(win)[2] > 0)

      window.hide()
      window.open()

      win = assert(window.win())
      assert.equals(0, vim.api.nvim_win_get_position(win)[2])
      assert.equals(30, vim.api.nvim_win_get_width(explorer))
    end)

    it("bottom takes about floor(lines * 0.30) rows at the bottom", function()
      layout = "bottom"
      setup_plugin()
      assert(sessions.new())
      local win = assert(window.win())
      local expected = math.floor(vim.o.lines * 0.30)
      assert.is_true(math.abs(vim.api.nvim_win_get_height(win) - expected) <= 2)
      assert.is_true(vim.wo[win].winfixheight)
      assert.equals(win, vim.fn.win_getid(vim.fn.winnr("$")))
    end)

    it("float is centered, and VimResized fits it to the screen again", function()
      layout = "float"
      setup_plugin()
      assert(sessions.new())
      local win = assert(window.win())
      local config = vim.api.nvim_win_get_config(win)
      assert.equals("editor", config.relative)
      assert.equals(math.floor(vim.o.columns * 0.80), config.width)
      assert.equals(math.floor((vim.o.columns - config.width) / 2), config.col)

      vim.api.nvim_win_set_config(win, { relative = "editor", width = 10, height = 5, row = 0, col = 0 })
      vim.api.nvim_exec_autocmds("VimResized", { modeline = false })
      local resized = vim.api.nvim_win_get_config(win)
      assert.equals(config.width, resized.width)
      assert.equals(config.col, resized.col)
    end)

    it("tab fills a Neovim tab of its own", function()
      layout = "tab"
      setup_plugin()
      assert(sessions.new())
      local win = assert(window.win())
      assert.equals(2, #vim.api.nvim_list_tabpages())
      assert.equals(1, #vim.api.nvim_tabpage_list_wins(vim.api.nvim_win_get_tabpage(win)))
      assert.equals(vim.api.nvim_get_current_tabpage(), vim.api.nvim_win_get_tabpage(win))
    end)

    it("an invalid layout opens as right", function()
      layout = "diagonal"
      setup_plugin()
      assert(sessions.new())
      local win = assert(window.win())
      assert.equals("", vim.api.nvim_win_get_config(win).relative)
      assert.equals(math.floor(vim.o.columns * 0.40), vim.api.nvim_win_get_width(win))
    end)
  end)

  describe("toggle, open, hide and focus", function()
    it("toggle hides a visible window and shows a hidden one, and the process lives on", function()
      local first = assert(sessions.new())
      local pid = first.pid
      assert.is_true(window.is_visible())

      window.toggle()
      assert.is_false(window.is_visible())
      assert.is_true(alive(pid))
      assert.equals("running", first.state)

      window.toggle()
      assert.is_true(window.is_visible())
      assert.is_true(in_terminal_mode(assert(window.win())))
      assert.equals(pid, first.pid)
    end)

    it("open shows a hidden window and only focuses a visible one", function()
      assert(sessions.new())
      local editor = vim.fn.win_getid(1)
      window.hide()
      assert.is_false(window.is_visible())

      window.open()
      local win = assert(window.win())
      assert.equals(win, vim.api.nvim_get_current_win())

      vim.cmd("stopinsert")
      vim.api.nvim_set_current_win(editor)
      local count = #vim.api.nvim_list_wins()
      window.open()
      assert.equals(win, vim.api.nvim_get_current_win())
      assert.equals(count, #vim.api.nvim_list_wins())
    end)

    it("hide hides, and does nothing when it is already hidden", function()
      assert(sessions.new())
      window.hide()
      assert.is_false(window.is_visible())
      window.hide()
      assert.is_false(window.is_visible())
      assert.equals(1, vim.tbl_count(sessions.state.tabs))
    end)

    it("focus shows a hidden window, hides one in focus and focuses one out of focus", function()
      assert(sessions.new())
      local editor = vim.fn.win_getid(1)
      window.hide()

      window.focus()
      local win = assert(window.win())
      assert.equals(win, vim.api.nvim_get_current_win())

      window.focus()
      assert.is_false(window.is_visible())

      window.show({ focus = true })
      vim.cmd("stopinsert")
      vim.api.nvim_set_current_win(editor)
      window.focus()
      assert.equals(assert(window.win()), vim.api.nvim_get_current_win())
    end)

    it("with auto_insert off the window takes focus but not the terminal mode", function()
      package.loaded["claudinho"].state.config.terminal.auto_insert = false
      assert(sessions.new())
      local win = assert(window.win())
      assert.equals(win, vim.api.nvim_get_current_win())
      assert.equals(0, startinserts)
    end)

    it("show does nothing without a tab", function()
      assert.is_false(window.show({ focus = true }))
      assert.is_false(window.is_visible())
    end)
  end)

  describe("closing the window with Neovim commands", function()
    it(":q and <C-w>c hide the window and the process keeps its PID", function()
      local first = assert(sessions.new())
      local pid = first.pid

      vim.cmd("stopinsert")
      local claude_win = assert(window.win())
      vim.api.nvim_set_current_win(claude_win)
      vim.cmd("quit")
      assert.is_false(window.is_visible())
      assert.is_true(alive(pid))

      window.show({ focus = true })
      vim.cmd("stopinsert")
      vim.cmd("wincmd c")
      assert.is_false(window.is_visible())
      assert.is_true(alive(pid))
      assert.equals(pid, first.pid)
      assert.equals("running", first.state)
    end)

    it(":tabclose of the tab layout hides the window and keeps the session", function()
      layout = "tab"
      setup_plugin()
      local first = assert(sessions.new())
      vim.cmd("stopinsert")
      vim.cmd("tabclose")
      assert.is_false(window.is_visible())
      assert.is_true(alive(first.pid))
    end)

    it("hide in the tab layout closes the Neovim tab of the window", function()
      layout = "tab"
      setup_plugin()
      assert(sessions.new())
      assert.equals(2, #vim.api.nvim_list_tabpages())
      vim.cmd("stopinsert")
      window.hide()
      assert.equals(1, #vim.api.nvim_list_tabpages())
      assert.is_false(window.is_visible())
    end)

    it("hide of a window that is alone in the only Neovim tab opens an empty tab first", function()
      assert(sessions.new())
      vim.cmd("stopinsert")
      local claude_win = assert(window.win())
      vim.api.nvim_set_current_win(claude_win)
      vim.cmd("wincmd o")
      assert.equals(1, #vim.api.nvim_tabpage_list_wins(0))

      window.hide()

      assert.is_false(window.is_visible())
      assert.equals(1, #vim.api.nvim_list_tabpages())
      assert.equals(1, #vim.api.nvim_list_wins())
    end)
  end)

  describe("tabs", function()
    it("the tab switch changes buffer and status in the same window", function()
      local first = assert(sessions.new())
      first.data = { model = "Opus 5.5", effort = "high", mode = "plan" }
      local second = assert(sessions.new())
      second.data = { model = "Haiku 4.5", mode = "auto" }
      local win = assert(window.win())
      assert.equals(second.buf, vim.api.nvim_win_get_buf(win))
      assert.equals("Haiku 4.5 \xC2\xB7 auto", drawn(win, "statusline"))

      assert.is_true(sessions.activate(1))

      assert.equals(win, window.win())
      assert.equals(first.buf, vim.api.nvim_win_get_buf(win))
      assert.equals("Opus 5.5 \xC2\xB7 high \xC2\xB7 plan", drawn(win, "statusline"))
      local bar = drawn(win, "winbar")
      -- The window is narrow, so the titles may shrink; the numbers and the `+` stay.
      assert.is_true(bar:find("1", 1, true) ~= nil and bar:find("2", 1, true) ~= nil and bar:find("+", 1, true) ~= nil)
      assert.is_true(vim.wo[win].winfixbuf)
    end)

    it("an ended tab keeps its last status and shows the mark", function()
      local first = assert(sessions.new())
      first.data = { model = "Opus 5.5" }
      vim.fn.jobstop(first.job)
      assert.is_true(vim.wait(3000, function()
        return first.state == "exited"
      end, 20))
      local win = assert(window.win())
      assert.equals("Opus 5.5", drawn(win, "statusline"))
      assert.is_true(drawn(win, "winbar"):find("[exited]", 1, true) ~= nil)
    end)

    it("closing the active tab shows its neighbour in the same window, and the last one closes the window", function()
      local first = assert(sessions.new())
      local second = assert(sessions.new())
      local second_buf = second.buf
      local win = assert(window.win())

      assert.is_true(sessions.close(2))
      assert.equals(win, window.win())
      assert.equals(first.buf, vim.api.nvim_win_get_buf(win))
      assert.is_false(vim.api.nvim_buf_is_valid(second_buf))

      assert.is_true(sessions.close(1))
      assert.is_false(window.is_visible())
    end)

    for _, name in ipairs({ "right", "left", "bottom", "float", "tab" }) do
      it(
        ("wiping the buffer of the active tab shows the neighbour in a window that comes back (%s)"):format(name),
        function()
          layout = name
          setup_plugin()
          sessions.setup_autocmds()
          local first = assert(sessions.new())
          local second = assert(sessions.new())
          local second_buf = second.buf

          vim.cmd("bwipeout! " .. second_buf)

          assert.is_true(vim.wait(500, window.is_visible, 10), "the Claude window did not come back")
          assert.same({ first.number }, sessions.numbers())
          assert.equals(first.number, sessions.state.active)
          local win = assert(window.win())
          assert.is_true(vim.api.nvim_win_is_valid(win))
          assert.equals(first.buf, vim.api.nvim_win_get_buf(win))
          assert.is_false(vim.api.nvim_buf_is_valid(second_buf))
        end
      )
    end

    it("wiping the buffer of the active tab keeps the cursor in the editor when it was there", function()
      sessions.setup_autocmds()
      assert(sessions.new())
      local second = assert(sessions.new())
      local claude_win = assert(window.win())
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if w ~= claude_win then
          vim.api.nvim_set_current_win(w)
          break
        end
      end
      assert.are_not.equals(claude_win, vim.api.nvim_get_current_win())

      vim.cmd("bwipeout! " .. second.buf)

      assert.is_true(vim.wait(500, window.is_visible, 10), "the Claude window did not come back")
      local after = window.win()
      assert.is_truthy(after)
      assert.are_not.equals(after, vim.api.nvim_get_current_win())
    end)

    it("wiping the buffer of the active tab keeps the cursor in the Claude window when it was there", function()
      sessions.setup_autocmds()
      assert(sessions.new())
      local second = assert(sessions.new())
      local before = assert(window.win())
      vim.api.nvim_set_current_win(before)
      assert.equals(before, vim.api.nvim_get_current_win())

      vim.cmd("bwipeout! " .. second.buf)

      assert.is_true(vim.wait(500, window.is_visible, 10), "the Claude window did not come back")
      local after = window.win()
      assert.is_truthy(after)
      assert.equals(after, vim.api.nvim_get_current_win())
    end)

    it("wiping the buffer of a tab that is not active leaves the window on the active tab", function()
      sessions.setup_autocmds()
      local first = assert(sessions.new())
      local second = assert(sessions.new())
      local win = assert(window.win())
      assert.is_true(sessions.activate(1))

      vim.cmd("bwipeout! " .. second.buf)
      pause(100)

      assert.equals(win, window.win())
      assert.equals(first.buf, vim.api.nvim_win_get_buf(win))
      assert.same({ first.number }, sessions.numbers())
      assert.equals(first.number, sessions.state.active)
    end)

    it("wiping the buffer of the only tab closes the window and leaves no active tab", function()
      sessions.setup_autocmds()
      local first = assert(sessions.new())

      vim.cmd("bwipeout! " .. first.buf)
      pause(100)

      assert.is_false(window.is_visible())
      assert.is_nil(sessions.state.active)
      assert.same({}, sessions.numbers())
    end)

    it(
      "wiping the active tab with a waiting diff on the neighbour: the diff opens first and keeps the cursor",
      function()
        sessions.setup_autocmds()
        local first = assert(sessions.new())
        local second = assert(sessions.new())
        -- A waiting diff that takes the cursor when it opens, as a real one does.
        local co = coroutine.create(function()
          coroutine.yield()
          vim.cmd("new")
        end)
        coroutine.resume(co)
        first.pending_diffs = { { co = co } }
        vim.api.nvim_set_current_win((assert(window.win())))
        local inserts = startinserts

        vim.cmd("bwipeout! " .. second.buf)

        assert.is_true(vim.wait(500, window.is_visible, 10), "the Claude window did not come back")
        assert.same({}, first.pending_diffs)
        assert.equals("dead", coroutine.status(co))
        assert.are_not.equals(window.win(), vim.api.nvim_get_current_win())
        assert.equals(inserts, startinserts)
      end
    )

    for _, case in ipairs({
      { active = 2, wipe = { 2, 3 }, shown = 1 },
      { active = 3, wipe = { 3, 2 }, shown = 1 },
      { active = 1, wipe = { 1, 2 }, shown = 3 },
    }) do
      it(
        ("wiping tabs %d and %d in one command with tab %d active leaves the window on tab %d"):format(
          case.wipe[1],
          case.wipe[2],
          case.active,
          case.shown
        ),
        function()
          sessions.setup_autocmds()
          local tabs = { assert(sessions.new()), assert(sessions.new()), assert(sessions.new()) }
          assert.is_true(sessions.activate(case.active))

          vim.cmd(("bwipeout! %d %d"):format(tabs[case.wipe[1]].buf, tabs[case.wipe[2]].buf))

          assert.is_true(vim.wait(500, window.is_visible, 10), "the Claude window did not come back")
          assert.equals(case.shown, sessions.state.active)
          assert.equals(tabs[case.shown].buf, vim.api.nvim_win_get_buf((assert(window.win()))))
          assert.same({ case.shown }, sessions.numbers())
        end
      )
    end

    it("float: a waiting diff of the neighbour finds the window and hides it, and no terminal mode starts", function()
      layout = "float"
      setup_plugin()
      sessions.setup_autocmds()
      local first = assert(sessions.new())
      local second = assert(sessions.new())
      -- What the diff does when it opens: the float hides under it (rule 25).
      local co = coroutine.create(function()
        coroutine.yield()
        vim.api.nvim_exec_autocmds("User", { pattern = "ClaudinhoDiffOpened", modeline = false })
      end)
      coroutine.resume(co)
      first.pending_diffs = { { co = co } }
      vim.api.nvim_set_current_win((assert(window.win())))
      local inserts = startinserts

      vim.cmd("bwipeout! " .. second.buf)

      assert.is_true(vim.wait(500, function()
        return coroutine.status(co) == "dead"
      end, 10))
      assert.is_true(window.state.hidden_by_diff)
      assert.is_false(window.is_visible())
      assert.equals(inserts, startinserts)
    end)

    it("wiping the active tab and then closing its neighbour in the same step still brings the window back", function()
      sessions.setup_autocmds()
      local tabs = { assert(sessions.new()), assert(sessions.new()), assert(sessions.new()) }
      assert.is_true(sessions.activate(2))

      vim.cmd("bwipeout! " .. tabs[2].buf)
      assert.is_true(sessions.close(3))

      assert.is_true(vim.wait(500, window.is_visible, 10), "the Claude window did not come back")
      assert.equals(1, sessions.state.active)
      assert.equals(tabs[1].buf, vim.api.nvim_win_get_buf((assert(window.win()))))
      assert.is_nil(sessions.state.reopen)

      -- Nothing waits any more: a hidden window stays hidden.
      window.hide()
      pause(100)
      assert.is_false(window.is_visible())
    end)

    it("a window the user closed with :close stays closed when the active tab is wiped later", function()
      sessions.setup_autocmds()
      local first = assert(sessions.new())
      local second = assert(sessions.new())
      vim.api.nvim_set_current_win((assert(window.win())))
      vim.cmd("close")
      pause(50)

      vim.cmd("bwipeout! " .. second.buf)
      pause(100)

      assert.is_false(window.is_visible())
      assert.same({ first.number }, sessions.numbers())
      assert.equals(first.number, sessions.state.active)
    end)

    it("a window the user hid stays hidden when the active tab is wiped later", function()
      sessions.setup_autocmds()
      local first = assert(sessions.new())
      local second = assert(sessions.new())
      window.hide()

      vim.cmd("bwipeout! " .. second.buf)
      pause(100)

      assert.is_false(window.is_visible())
      assert.equals(first.number, sessions.state.active)
    end)

    it("a restart puts the new buffer in the window", function()
      terminal_cmd = env.exit_cmd(0)
      setup_plugin()
      local first = assert(sessions.new())
      assert.is_true(vim.wait(3000, function()
        return first.state == "exited"
      end, 20))
      local old = first.buf
      first.base_cmd = env.idle_cmd

      assert.is_true(sessions.restart(1))

      local win = assert(window.win())
      assert.are_not.equals(old, first.buf)
      assert.equals(first.buf, vim.api.nvim_win_get_buf(win))
      assert.is_true(vim.wo[win].winfixbuf)
    end)

    it("showing an ended tab with focus does not ask for the terminal mode", function()
      terminal_cmd = env.exit_cmd(0)
      setup_plugin()
      local first = assert(sessions.new())
      assert.is_true(vim.wait(3000, function()
        return first.state == "exited"
      end, 20))
      local win = assert(window.win())
      vim.cmd("stopinsert")
      startinserts = 0

      window.show({ focus = true })

      assert.equals(win, vim.api.nvim_get_current_win())
      assert.equals(0, startinserts)
    end)
  end)

  describe("title", function()
    it("an OSC 2 sequence from the process updates the winbar", function()
      terminal_cmd = [[sh -c 'printf "\033]2;Fix the parser\007"; exec sleep 30' claude-test]]
      setup_plugin()
      local first = assert(sessions.new())
      local win = assert(window.win())

      assert.is_true(vim.wait(3000, function()
        return first.title == "Fix the parser"
      end, 20))
      assert.is_true(drawn(win, "winbar"):find("1 Fix the parser", 1, true) ~= nil)
    end)

    it("a generic title is ignored", function()
      terminal_cmd = [[sh -c 'printf "\033]0;Claude Code\007"; exec sleep 30' claude-test]]
      setup_plugin()
      local first = assert(sessions.new())
      pause(500)
      assert.is_nil(first.title)
      assert.is_true(drawn(assert(window.win()), "winbar"):find("1 Claude 1", 1, true) ~= nil)
    end)
  end)

  describe("other Neovim tabs", function()
    it("open from another tab closes the window there and opens it here", function()
      assert(sessions.new())
      local first_win = assert(window.win())
      vim.cmd("stopinsert")
      vim.cmd("tabnew")
      local second_tab = vim.api.nvim_get_current_tabpage()
      assert.are_not.equals(second_tab, vim.api.nvim_win_get_tabpage(first_win))

      window.open()

      local win = assert(window.win())
      assert.equals(second_tab, vim.api.nvim_win_get_tabpage(win))
      assert.is_false(vim.api.nvim_win_is_valid(first_win))
      assert.equals(win, vim.api.nvim_get_current_win())
    end)

    it("layout tab: open from another Neovim tab goes to the Claude tab", function()
      layout = "tab"
      setup_plugin()
      assert(sessions.new())
      local win = assert(window.win())
      vim.cmd("stopinsert")
      vim.cmd("tabprevious")
      assert.are_not.equals(vim.api.nvim_get_current_tabpage(), vim.api.nvim_win_get_tabpage(win))

      window.open()

      assert.equals(win, window.win())
      assert.equals(vim.api.nvim_win_get_tabpage(win), vim.api.nvim_get_current_tabpage())
    end)
  end)

  describe("windows made from the Claude window", function()
    for _, command in ipairs({ "split", "vsplit" }) do
      it((":%s does not copy the tab bar and the status line"):format(command), function()
        assert(sessions.new())
        local claude = assert(window.win())
        vim.api.nvim_set_current_win(claude)
        vim.cmd("stopinsert")

        vim.cmd(command)
        local made = vim.api.nvim_get_current_win()

        assert.are_not.equal(claude, made)
        for _, name in ipairs({ "winbar", "statusline" }) do
          assert.equals(
            vim.api.nvim_get_option_value(name, { scope = "global" }),
            vim.api.nvim_get_option_value(name, { scope = "local", win = made })
          )
        end
        -- The other options of the Claude window are not copied either: the split can show any buffer again.
        assert.is_false(vim.wo[made].winfixbuf)
        assert.equals(vim.go.signcolumn, vim.wo[made].signcolumn)
        assert.equals(vim.go.number, vim.wo[made].number)
        assert.equals(vim.go.foldcolumn, vim.wo[made].foldcolumn)
        -- The Claude window keeps both.
        assert.is_true(drawn(claude, "winbar"):find("1 Claude 1", 1, true) ~= nil)
        assert.equals("", drawn(claude, "statusline"))
        assert.is_true(vim.api.nvim_get_option_value("statusline", { scope = "local", win = claude }) ~= "")
      end)
    end
  end)

  describe("float and diff", function()
    it("a diff hides the float, ensure_visible does not bring it back, and open does", function()
      layout = "float"
      setup_plugin()
      local first = assert(sessions.new())
      assert.is_true(window.is_visible())

      vim.api.nvim_exec_autocmds("User", { pattern = "ClaudinhoDiffOpened", modeline = false })
      assert.is_false(window.is_visible())
      assert.is_true(window.state.hidden_by_diff)
      assert.is_true(alive(first.pid))

      window.ensure_visible()
      assert.is_false(window.is_visible())

      window.open()
      assert.is_true(window.is_visible())
      assert.is_false(window.state.hidden_by_diff)
    end)

    it("toggle and focus also bring the float back", function()
      layout = "float"
      setup_plugin()
      assert(sessions.new())
      vim.api.nvim_exec_autocmds("User", { pattern = "ClaudinhoDiffOpened", modeline = false })
      window.toggle()
      assert.is_true(window.is_visible())

      vim.api.nvim_exec_autocmds("User", { pattern = "ClaudinhoDiffOpened", modeline = false })
      window.focus()
      assert.is_true(window.is_visible())
    end)

    it("in the other layouts a diff leaves the window alone", function()
      assert(sessions.new())
      vim.api.nvim_exec_autocmds("User", { pattern = "ClaudinhoDiffOpened", modeline = false })
      assert.is_true(window.is_visible())
      assert.is_false(window.state.hidden_by_diff)
    end)

    it("ensure_visible shows a hidden window without taking focus", function()
      assert(sessions.new())
      local editor = vim.fn.win_getid(1)
      window.hide()
      vim.cmd("stopinsert")
      vim.api.nvim_set_current_win(editor)

      window.ensure_visible()

      assert.is_true(window.is_visible())
      assert.equals(editor, vim.api.nvim_get_current_win())
    end)
  end)

  describe("status line click, usage groups and left mode", function()
    local function hl(name)
      return vim.api.nvim_get_hl(0, { name = name, link = true })
    end

    before_each(function()
      _G.ClaudinhoStatusClick = nil
      vim.cmd("highlight clear ClaudinhoUsageWarn")
      vim.cmd("highlight clear ClaudinhoUsageError")
    end)

    after_each(function()
      _G.ClaudinhoStatusClick = nil
      pcall(vim.api.nvim_del_augroup_by_name, "UserClaudinhoColors")
      vim.cmd("highlight clear ClaudinhoUsageWarn")
      vim.cmd("highlight clear ClaudinhoUsageError")
      vim.cmd("colorscheme default")
    end)

    it("setup installs the click handler and links the usage groups to the theme", function()
      window.setup()
      assert.equals(require("claudinho.ui.status").click, _G.ClaudinhoStatusClick)
      assert.equals("DiagnosticWarn", hl("ClaudinhoUsageWarn").link)
      assert.equals("DiagnosticError", hl("ClaudinhoUsageError").link)
    end)

    it("keeps a group the user defined before the setup", function()
      vim.api.nvim_set_hl(0, "ClaudinhoUsageWarn", { fg = 255 })
      window.setup()
      assert.equals(255, hl("ClaudinhoUsageWarn").fg)
      assert.is_nil(hl("ClaudinhoUsageWarn").link)
    end)

    it("keeps a group the user defined after the setup", function()
      window.setup()
      vim.api.nvim_set_hl(0, "ClaudinhoUsageError", { fg = 65280 })
      assert.equals(65280, hl("ClaudinhoUsageError").fg)
    end)

    it("keeps the user's own definition made in a ColorScheme autocmd, whatever the autocmd order", function()
      local user = vim.api.nvim_create_augroup("UserClaudinhoColors", { clear = true })
      vim.api.nvim_create_autocmd("ColorScheme", {
        group = user,
        callback = function()
          vim.api.nvim_set_hl(0, "ClaudinhoUsageWarn", { fg = 255 })
        end,
      })
      window.setup()
      vim.cmd("colorscheme default")
      assert.equals(255, hl("ClaudinhoUsageWarn").fg)
      assert.equals("DiagnosticError", hl("ClaudinhoUsageError").link)
    end)

    it("keeps a definition the user made after the colorscheme", function()
      window.setup()
      vim.cmd("colorscheme default")
      vim.api.nvim_set_hl(0, "ClaudinhoUsageWarn", { fg = 255 })
      assert.equals(255, hl("ClaudinhoUsageWarn").fg)
    end)

    it("follows DiagnosticWarn and DiagnosticError again after a colorscheme", function()
      window.setup()
      vim.cmd("colorscheme default")
      assert.equals("DiagnosticWarn", hl("ClaudinhoUsageWarn").link)
      assert.equals("DiagnosticError", hl("ClaudinhoUsageError").link)
    end)

    it("records the mode an insert exit left and clears it at the end of the step", function()
      local status = require("claudinho.ui.status")
      window.setup()
      vim.cmd("enew")
      local seen = {}
      local user = vim.api.nvim_create_augroup("UserClaudinhoColors", { clear = true })
      vim.api.nvim_create_autocmd("ModeChanged", {
        group = user,
        pattern = "i:n",
        callback = function()
          seen[#seen + 1] = status.left_mode
        end,
      })
      vim.api.nvim_feedkeys(vim.keycode("i<Esc>"), "x", false)
      assert.same({ "i" }, seen)
      pause(50)
      assert.is_nil(status.left_mode)
    end)

    it("teardown removes the new autocmds", function()
      window.setup()
      local group = vim.api.nvim_get_autocmds({ group = "ClaudinhoWindow", event = "ModeChanged" })
      assert.equals(2, #group)
      window.teardown()
      assert.is_false(pcall(vim.api.nvim_get_autocmds, { group = "ClaudinhoWindow" }))
      assert.is_nil(require("claudinho.ui.status").left_mode)
    end)

    it("setup twice leaves one ModeChanged autocmd per pattern", function()
      window.setup()
      window.setup()
      assert.equals(2, #vim.api.nvim_get_autocmds({ group = "ClaudinhoWindow", event = "ModeChanged" }))
    end)

    describe("redraw of the status in the band of the window", function()
      local real_redraw, redraws, saved_laststatus

      before_each(function()
        saved_laststatus = vim.o.laststatus
        real_redraw, redraws = vim.api.nvim__redraw, {}
        vim.api.nvim__redraw = function(opts)
          redraws[#redraws + 1] = opts.win
        end
      end)

      after_each(function()
        vim.api.nvim__redraw = real_redraw
        vim.o.laststatus = saved_laststatus
      end)

      local function open_claude()
        assert(sessions.new())
        local win = assert(window.win())
        vim.api.nvim_set_current_win(win)
        redraws = {}
        return win
      end

      it("redraws on WinResized with laststatus=3 and the focus in the Claude window", function()
        local win = open_claude()
        vim.o.laststatus = 3
        vim.api.nvim_exec_autocmds("WinResized", { modeline = false })
        assert.same({ win }, redraws)
      end)

      it("redraws on VimResized with laststatus=3 and the focus in the Claude window", function()
        local win = open_claude()
        vim.o.laststatus = 3
        vim.api.nvim_exec_autocmds("VimResized", { modeline = false })
        assert.same({ win }, redraws)
      end)

      it("does not redraw on WinResized or VimResized with laststatus=2", function()
        open_claude()
        vim.o.laststatus = 2
        vim.api.nvim_exec_autocmds("WinResized", { modeline = false })
        vim.api.nvim_exec_autocmds("VimResized", { modeline = false })
        assert.same({}, redraws)
      end)

      it("does not redraw with the focus outside the Claude window", function()
        local win = open_claude()
        vim.o.laststatus = 3
        for _, other in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if other ~= win then
            vim.api.nvim_set_current_win(other)
          end
        end
        redraws = {}
        vim.api.nvim_exec_autocmds("WinResized", { modeline = false })
        assert.same({}, redraws)
      end)

      it("teardown removes the WinResized autocmd", function()
        window.setup()
        assert.equals(1, #vim.api.nvim_get_autocmds({ group = "ClaudinhoWindow", event = "WinResized" }))
        window.teardown()
        assert.is_false(pcall(vim.api.nvim_get_autocmds, { group = "ClaudinhoWindow" }))
      end)
    end)

    it("refresh without a visible window draws nothing and does not fail", function()
      assert.has_no.errors(function()
        window.refresh()
      end)
      assert.is_false(window.is_visible())
    end)
  end)

  describe("the edge of the right layout", function()
    local saved_columns

    before_each(function()
      saved_columns = vim.o.columns
      vim.o.columns, vim.o.lines = 200, 50
    end)

    after_each(function()
      vim.o.columns = saved_columns
    end)

    local function open_claude(name)
      layout = name or "right"
      setup_plugin()
      local editor = vim.api.nvim_get_current_win()
      assert(sessions.new())
      pause(100) -- the check that follows the window's own creation runs here
      return assert(window.win()), editor
    end

    local function col(win)
      return vim.api.nvim_win_get_position(win)[2]
    end

    local function sidebar(command)
      vim.cmd(command)
      local win = vim.api.nvim_get_current_win()
      vim.api.nvim_win_set_buf(win, vim.api.nvim_create_buf(false, true))
      return win
    end

    local function assert_stays(claude, width, before_wins)
      assert.equals(vim.o.columns, col(claude) + vim.api.nvim_win_get_width(claude))
      assert.equals(width, vim.api.nvim_win_get_width(claude))
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        if not before_wins[w] then
          assert.is_true(vim.api.nvim_win_get_width(w) > 1, "the new window is not a sliver")
        end
      end
    end

    local function grid_set()
      local set = {}
      for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
        set[w] = true
      end
      return set
    end

    for _, command in ipairs({ "split", "help help" }) do
      it((":%s from the Claude window leaves Claude in its column and makes no sliver"):format(command), function()
        local claude = open_claude()
        vim.api.nvim_set_current_win(claude)
        local width, before = vim.api.nvim_win_get_width(claude), grid_set()

        vim.cmd(command)
        pause(300)

        assert_stays(claude, width, before)
      end)
    end

    it("does not undo a move of the user when a float opens", function()
      local claude = open_claude()
      vim.api.nvim_set_current_win(claude)
      vim.cmd("wincmd H")
      assert.equals(0, col(claude), vim.inspect(vim.fn.winlayout()) .. vim.o.columns)

      vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, {
        relative = "editor",
        row = 2,
        col = 2,
        width = 10,
        height = 3,
      })
      pause(300)

      assert.equals(0, col(claude))
    end)

    it("gives back the focus and the terminal mode when the check runs in the Claude window", function()
      local claude = open_claude()
      vim.api.nvim_set_current_win(claude)
      -- A headless job does not reach terminal mode, so the first read of the mode says "t" and the next ones "nt".
      local real_mode, reads = window._mode, 0
      window._mode = function()
        reads = reads + 1
        return reads == 1 and "t" or real_mode()
      end
      local before = startinserts

      local tree =
        vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, { split = "right", win = -1, width = 30 })
      pause(300)
      window._mode = real_mode

      assert.equals(claude, vim.api.nvim_get_current_win())
      assert.equals(before + 1, startinserts)
      assert.is_true(col(tree) < col(claude))
      assert.equals(vim.o.columns, col(claude) + vim.api.nvim_win_get_width(claude))
    end)

    it("leaves the mode, the focus and the cursor of the editor alone when a sidebar opens without focus", function()
      local claude, editor = open_claude()
      vim.cmd("stopinsert")
      vim.api.nvim_set_current_win(editor)
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "one two", "three" })
      vim.api.nvim_win_set_cursor(editor, { 2, 3 })
      vim.cmd("startinsert")
      vim.wait(200, function()
        return vim.api.nvim_get_mode().mode == "i"
      end, 10)
      local cursor = vim.api.nvim_win_get_cursor(editor)
      local mode_before, asks = vim.api.nvim_get_mode().mode, startinserts

      local tree =
        vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), false, { split = "right", win = -1, width = 30 })
      pause(300)

      assert.is_true(col(tree) < col(claude))
      assert.equals(editor, vim.api.nvim_get_current_win())
      assert.equals(mode_before, vim.api.nvim_get_mode().mode)
      assert.equals(asks, startinserts)
      assert.same(cursor, vim.api.nvim_win_get_cursor(editor))
    end)

    ---Applies a window option to the config the window reads, as a second setup() would.
    local function set_keep_outermost(value)
      package.loaded["claudinho"].state.config.window.keep_outermost = value
    end

    it("keep_outermost = false leaves the sidebar between Claude and the edge: editor, claude, sidebar", function()
      layout = "right"
      setup_plugin()
      set_keep_outermost(false)
      local editor = vim.api.nvim_get_current_win()
      assert(sessions.new())
      local claude = assert(window.win())
      pause(100)
      vim.api.nvim_set_current_win(editor)

      local tree = sidebar("botright 30vsplit")
      pause(300)

      assert.is_true(col(editor) < col(claude) and col(claude) < col(tree))
    end)

    it("turning keep_outermost off after the setup takes effect on the next sidebar", function()
      local claude, editor = open_claude()
      vim.api.nvim_set_current_win(editor)
      local first = sidebar("botright 30vsplit")
      pause(300)
      assert.is_true(col(first) < col(claude))

      set_keep_outermost(false)
      vim.api.nvim_set_current_win(editor)
      local second = sidebar("botright 25vsplit")
      pause(300)

      assert.is_true(col(claude) < col(second), "the second sidebar stays outside Claude")
    end)

    local function widths_of(wins)
      local t = {}
      for _, w in ipairs(wins) do
        t[w] = vim.api.nvim_win_get_width(w)
      end
      return t
    end

    for _, side in ipairs({ "right", "left" }) do
      it(("keeps every width with two editor columns and a sidebar, %s layout"):format(side), function()
        local claude, e1 = open_claude(side)
        vim.api.nvim_set_current_win(e1)
        vim.cmd("vsplit")
        local e2 = vim.api.nvim_get_current_win()
        pause(100)
        local tree = sidebar((side == "left" and "topleft" or "botright") .. " 30vsplit")
        local wins = { e1, e2, tree, claude }
        local before = widths_of(wins)
        pause(300)

        for _, w in ipairs(wins) do
          assert.equals(before[w], vim.api.nvim_win_get_width(w), "window " .. w)
          assert.is_true(vim.api.nvim_win_get_width(w) > 1)
        end
        local edge = side == "left" and 0 or vim.o.columns - vim.api.nvim_win_get_width(claude)
        assert.equals(edge, col(claude))
      end)
    end

    it("leaves Claude where the user put it with wincmd H when a grid window opens", function()
      local claude, editor = open_claude()
      vim.api.nvim_set_current_win(claude)
      vim.cmd("wincmd H")
      assert.equals(0, col(claude))

      vim.api.nvim_set_current_win(editor)
      vim.cmd("vsplit")
      pause(300)

      assert.equals(0, col(claude))
    end)

    it("keeps the width of two sidebars on the same side", function()
      local claude = open_claude()
      vim.cmd("wincmd p")

      local first = sidebar("botright 30vsplit")
      pause(300)
      local second = sidebar("botright 25vsplit")
      -- Neovim's own split took columns from the first sidebar; the move must give back what the windows had.
      local widths = {}
      for _, w in ipairs({ first, second }) do
        widths[w] = vim.api.nvim_win_get_width(w)
      end
      pause(300)

      assert.equals(vim.o.columns, col(claude) + vim.api.nvim_win_get_width(claude))
      assert.is_true(col(first) < col(second) and col(second) < col(claude), "sidebars stay inside Claude")
      assert.equals(widths[first], vim.api.nvim_win_get_width(first))
      assert.equals(widths[second], vim.api.nvim_win_get_width(second))
      assert.equals(math.floor(vim.o.columns * 0.40), vim.api.nvim_win_get_width(claude))
    end)
  end)

  describe("leaving Neovim", function()
    it(":q on the last editor window closes the Claude window first and Neovim leaves", function()
      local repo = vim.fn.getcwd()
      local script = env.root .. "/child.lua"
      vim.fn.writefile({
        "package.path = '" .. repo .. "/?.lua;" .. repo .. "/lua/?.lua;" .. repo .. "/lua/?/init.lua;' .. package.path",
        "vim.opt.runtimepath:prepend('" .. repo .. "')",
        "require('claudinho.lockfile').lock_dir = '" .. env.lock_dir .. "'",
        "local config = vim.tbl_deep_extend('force', vim.deepcopy(require('claudinho.config').defaults), {",
        "  port_range = { min = 20000, max = 40000 },",
        "  terminal_cmd = [[" .. env.idle_cmd .. "]],",
        "  env = { HOME = '" .. env.home .. "', CLAUDE_CONFIG_DIR = '" .. env.config_dir .. "' },",
        "})",
        "package.loaded['claudinho'] = { state = { config = config } }",
        "local sessions = require('claudinho.sessions')",
        "sessions.setup_autocmds()",
        "assert(sessions.new())",
        "vim.cmd('stopinsert')",
        "vim.cmd('wincmd h')",
        "vim.cmd('quit')",
        "-- Reaching the next line means Neovim did not leave.",
        "local out = io.open('" .. env.root .. "/still-here', 'w'); out:write('x'); out:close()",
        "vim.cmd('cquit 3')",
      }, script)

      local result = vim
        .system({ "nvim", "--headless", "-i", "NONE", "-u", "NONE", "-c", "luafile " .. script }, {
          env = { HOME = env.home, XDG_STATE_HOME = env.root .. "/state", XDG_CONFIG_HOME = env.root .. "/xdgconfig" },
          text = true,
        })
        :wait(20000)

      assert.equals(0, result.code, (result.stderr or "") .. (result.stdout or ""))
      assert.equals(0, vim.fn.filereadable(env.root .. "/still-here"))
      assert.same({}, vim.fn.glob(env.lock_dir .. "/*.lock", false, true))
    end)
  end)
end)
