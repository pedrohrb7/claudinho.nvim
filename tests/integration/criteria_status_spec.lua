-- Success criteria of the interactive status line (interactive-status plan): the real plugin, a TUI stub as the Claude
-- command (tests/bin/claude_tui.lua draws the screens measured in Claude Code) and the status line POSTs of Claude sent
-- through the tab's own server.
--   * the mode follows 20 switches in a row, each reflected in less than a second;
--   * the mode is read at the first POST, and by a later read when the footer is drawn after the POST;
--   * a tab in the background keeps its own mode;
--   * the guard refuses over a dialog, a picker and two or more rows on the prompt, with the right reply, and sends
--     nothing; one row is cleared with Ctrl-E, Ctrl-U in the same send as the command;
--   * the usage of one tab shows in another tab, leaves when its window resets (running, hidden and ended tab) and is
--     cut to fit a narrow window;
--   * with `laststatus=0` the subcommands still work.
-- Under busted's mock vim it is pending; scripts/run_integration_tests_individually.sh runs it in Neovim.
if vim == nil or vim.fn.has("nvim") ~= 1 or (vim.uv or vim.loop) == nil or vim.wait == nil or vim.system == nil then
  describe("criteria: interactive status", function()
    pending("needs a real Neovim")
  end)
  return
end

describe("criteria: interactive status", function()
  local criteria = require("tests.helpers.criteria")
  local http_post = require("tests.helpers.http_post")
  local tui_stub = require("tests.helpers.tui_stub")

  local uv = vim.uv or vim.loop

  local SHIFT_TAB = "\27[Z"
  local CLEAR = "\5\21"

  local BODY = {
    session_id = "123e4567-e89b-12d3-a456-426614174000",
    model = { id = "claude-opus-5-5", display_name = "Opus 5.5" },
    effort = { level = "high" },
  }

  local saved = {}
  local ctx, dir, replies

  ---@param extra table|nil
  ---@return table body A statusline body with the fields of BODY and `extra`
  local function body(extra)
    return vim.tbl_extend("force", BODY, extra or {})
  end

  ---Start the plugin with the TUI stub as the Claude command.
  ---@param opts { screen: string|nil, config: table|nil }|nil
  local function start(opts)
    opts = opts or {}
    dir = tui_stub.new_dir()
    local env = { CLAUDINHO_TUI_DIR = dir }
    if opts.screen then
      env.CLAUDINHO_TUI_SCREEN = opts.screen
    end
    ctx = criteria.start(vim.tbl_deep_extend("force", {
      terminal_cmd = tui_stub.cmd(),
      -- The stub draws 80 columns: a wider window keeps the rules in one line.
      window = { layout = "right", right = { width = 0.8 } },
      env = env,
    }, opts.config or {}))
  end

  ---@return ClaudinhoSession
  local function new_tab()
    return assert(ctx.sessions.new())
  end

  ---POST a body to the status line route of a tab, as its relay does.
  ---@param tab ClaudinhoSession
  ---@param data table
  local function post(tab, data)
    local result = http_post.post(tab.lock_port, "/claudinho/statusline", vim.json.encode(data), {
      ["X-Claudinho-Token"] = tab.token,
    })
    assert.equals(204, result.status)
  end

  ---@param tab ClaudinhoSession
  ---@return ClaudinhoScreen|nil
  local function screen_of(tab)
    return require("claudinho.sources.tui_screen").read(tab.buf)
  end

  ---Wait until the screen the tab shows satisfies a test.
  ---@param tab ClaudinhoSession
  ---@param test fun(screen: ClaudinhoScreen): boolean
  ---@param timeout_ms integer|nil
  ---@return boolean
  local function wait_screen(tab, test, timeout_ms)
    return vim.wait(timeout_ms or 3000, function()
      local screen = screen_of(tab)
      return screen ~= nil and test(screen)
    end, 10)
  end

  ---@param tab ClaudinhoSession
  ---@param mode string
  ---@return boolean
  local function wait_screen_mode(tab, mode)
    return wait_screen(tab, function(screen)
      return screen.mode == mode
    end)
  end

  ---Make the stub of a tab draw a screen and wait until the plugin reads it.
  ---@param tab ClaudinhoSession
  ---@param name string
  ---@param test fun(screen: ClaudinhoScreen): boolean
  local function draw(tab, name, test)
    tui_stub.set_screen(dir, tab.lock_port, name)
    assert.is_true(wait_screen(tab, test), "the stub did not draw " .. name)
  end

  ---@param tab ClaudinhoSession
  ---@return string bytes What the stub of the tab has received
  local function received(tab)
    return tui_stub.received(dir, tab.lock_port)
  end

  local function now_ms()
    return uv.hrtime() / 1e6
  end

  ---@return string text The status line of the Claude window as the active tab draws it
  local function status_text()
    local window = require("claudinho.ui.window")
    vim.g.statusline_winid = window.win()
    local text = require("claudinho.ui.status").render()
    return vim.api.nvim_eval_statusline(text, { winid = window.win(), maxwidth = 500 }).str
  end

  before_each(function()
    saved.columns, saved.lines = vim.o.columns, vim.o.lines
    saved.laststatus, saved.notify = vim.o.laststatus, vim.notify
    vim.o.columns, vim.o.lines = 120, 40
    replies = {}
    vim.notify = function(msg)
      table.insert(replies, msg)
    end
  end)

  after_each(function()
    vim.notify = saved.notify
    criteria.stop(ctx)
    ctx = nil
    tui_stub.remove_dir(dir)
    dir = nil
    vim.o.laststatus = saved.laststatus
    vim.o.columns, vim.o.lines = saved.columns, saved.lines
  end)

  describe("the mode", function()
    it("follows 20 switches in a row, each reflected in less than a second", function()
      start()
      local tab = new_tab()
      assert.is_true(wait_screen_mode(tab, "auto"))
      post(tab, body())
      assert.is_true(vim.wait(1000, function()
        return tab.data.mode == "auto"
      end, 5))

      -- The order of the stub; the plugin never assumes it, it reads the screen.
      local cycle = { "default", "acceptEdits", "plan", "auto" }
      local tui_keys = require("claudinho.tui_keys")
      for i = 1, 20 do
        local expected = cycle[(i - 1) % #cycle + 1]
        local started = now_ms()

        assert.is_true(tui_keys.mode_next(), "switch " .. i .. " was refused")
        assert.is_true(wait_screen_mode(tab, expected), "the stub did not switch to " .. expected)
        post(tab, body())
        assert.is_true(
          vim.wait(1000, function()
            return tab.data.mode == expected
          end, 5),
          ("switch %d: the mode is %s, not %s"):format(i, tostring(tab.data.mode), expected)
        )

        assert.is_true(now_ms() - started < 1000, "switch " .. i .. " took " .. (now_ms() - started) .. " ms")
      end
      assert.equals(SHIFT_TAB:rep(20), received(tab))
    end)

    it("is read at the first POST, before any prompt", function()
      start()
      local tab = new_tab()
      local started = now_ms()

      post(tab, body())

      -- The stub may draw its footer after the POST arrives: the later reads of the screen cover that.
      assert.is_true(vim.wait(1000, function()
        return tab.data.mode == "auto"
      end, 5))
      assert.is_true(now_ms() - started < 1000)
      assert.equals("Opus 5.5", tab.data.model)
    end)

    it("is read again when the footer is drawn after the POST", function()
      start({ screen = "blank" })
      local tab = new_tab()
      post(tab, body())
      -- Nothing to read yet: the mode stays unknown.
      assert.is_nil(tab.data.mode)
      local started = now_ms()

      tui_stub.set_screen(dir, tab.lock_port, "2.1.328/accept_edits")

      assert.is_true(vim.wait(1500, function()
        return tab.data.mode == "acceptEdits"
      end, 5))
      assert.is_true(now_ms() - started < 1000, "the mode took " .. (now_ms() - started) .. " ms")
    end)

    it("is kept by a tab in the background, which updates its own mode", function()
      start()
      local background = new_tab()
      local active = new_tab()
      assert.is_true(ctx.sessions.active() == active)
      assert.is_true(wait_screen_mode(background, "auto"))
      assert.is_true(wait_screen_mode(active, "auto"))
      post(active, body())
      assert.is_true(vim.wait(1000, function()
        return active.data.mode == "auto"
      end, 5))

      draw(background, "2.1.328/plan", function(screen)
        return screen.mode == "plan"
      end)
      post(background, body())

      assert.is_true(vim.wait(1000, function()
        return background.data.mode == "plan"
      end, 5))
      assert.equals("auto", active.data.mode)
      assert.is_true(ctx.sessions.active() == active)
    end)
  end)

  describe("the guard", function()
    local tui_keys

    ---Run the three actions over a screen and check that each one replied as expected and sent nothing.
    ---@param name string Screen drawn by the stub
    ---@param test fun(screen: ClaudinhoScreen): boolean What the plugin reads from it
    ---@param actions table<string, string> Action name -> key of `tui_keys.REPLIES` it must reply with
    local function assert_refuses(name, test, actions)
      local tab = new_tab()
      assert.is_true(wait_screen_mode(tab, "auto"))
      draw(tab, name, test)
      tui_keys = require("claudinho.tui_keys")
      local run = {
        mode_next = tui_keys.mode_next,
        select_effort = tui_keys.select_effort,
        send_model = function()
          return tui_keys.send_model("sonnet")
        end,
      }
      for _, action in ipairs({ "mode_next", "select_effort", "send_model" }) do
        local key = actions[action]
        if key then
          replies = {}

          local sent = run[action]()

          assert.is_false(sent, action .. " sent over " .. name)
          assert.same({ tui_keys.REPLIES[key]:format(tab.number) }, replies, action .. " over " .. name)
        end
      end
      -- Let a late write reach the log before looking at it.
      vim.wait(200, function()
        return false
      end, 10)
      assert.equals("", received(tab), "bytes reached the stub over " .. name)
    end

    local function no_prompt(screen)
      return screen.prompt == nil
    end

    it("refuses all three actions over a permission dialog", function()
      start()
      assert_refuses(
        "2.1.329/permission_edit",
        no_prompt,
        { mode_next = "busy", select_effort = "busy", send_model = "busy" }
      )
    end)

    it("refuses all three actions over a picker that is open", function()
      start()
      assert_refuses(
        "2.1.328/effort_picker",
        no_prompt,
        { mode_next = "busy", select_effort = "busy", send_model = "busy" }
      )
    end)

    local function has_text(screen)
      return screen.prompt == "text"
    end

    for _, screen_name in ipairs({ "2.1.328/typed_text", "2.1.328/start_auto" }) do
      it("clears one row (" .. screen_name .. ") and sends /effort in a single write", function()
        start()
        local tab = new_tab()
        assert.is_true(wait_screen_mode(tab, "auto"))
        draw(tab, screen_name, has_text)

        assert.is_true(require("claudinho.tui_keys").select_effort())

        assert.is_true(vim.wait(2000, function()
          return received(tab) == CLEAR .. "/effort\r"
        end, 10))
        assert.is_true(
          wait_screen(tab, function(screen)
            return screen.prompt == nil
          end),
          "the stub did not draw the picker"
        )
        assert.same({}, replies)
      end)
    end

    it("clears one row and sends /model <value> in a single write", function()
      start()
      local tab = new_tab()
      assert.is_true(wait_screen_mode(tab, "auto"))
      draw(tab, "2.1.328/typed_text", has_text)

      assert.is_true(require("claudinho.tui_keys").send_model("sonnet"))

      assert.is_true(vim.wait(2000, function()
        return received(tab) == CLEAR .. "/model sonnet\r"
      end, 10))
    end)

    for _, screen_name in ipairs({ "2.1.328/multiline", "2.1.330/wrapped_line" }) do
      it("refuses /effort and /model over two or more rows (" .. screen_name .. ") with the text reply", function()
        start()
        assert_refuses(screen_name, has_text, { select_effort = "text", send_model = "text" })
      end)
    end

    it("sends the clear with /effort on an empty prompt when suggestions are off", function()
      start({ screen = "2.1.328/start_no_suggestion", config = { terminal = { prompt_suggestions = false } } })
      local tab = new_tab()
      assert.is_true(wait_screen_mode(tab, "auto"))

      assert.is_true(require("claudinho.tui_keys").select_effort())

      assert.is_true(vim.wait(2000, function()
        return received(tab) == CLEAR .. "/effort\r"
      end, 10))
    end)

    it("sends Shift+Tab over text on the prompt, which the mode does not need empty", function()
      start()
      local tab = new_tab()
      assert.is_true(wait_screen_mode(tab, "auto"))
      draw(tab, "2.1.328/typed_text", function(screen)
        return screen.prompt == "text"
      end)

      assert.is_true(require("claudinho.tui_keys").mode_next())

      assert.is_true(vim.wait(2000, function()
        return received(tab) == SHIFT_TAB
      end, 10))
      assert.is_nil(received(tab):find(CLEAR, 1, true))
      assert.same({}, replies)
    end)
  end)

  local LIMITS = function(five_reset, seven_reset)
    return {
      five_hour = { used_percentage = 23.5, resets_at = five_reset },
      seven_day = { used_percentage = 41.2, resets_at = seven_reset },
    }
  end

  describe("the usage", function()
    it("of one tab shows in the other tab when the user switches to it", function()
      start()
      local first = new_tab()
      local second = new_tab()
      assert.is_true(wait_screen_mode(first, "auto"))
      post(first, body({ rate_limits = LIMITS(os.time() + 3600, os.time() + 3 * 86400) }))
      assert.is_true(vim.wait(1000, function()
        return first.data.model == "Opus 5.5"
      end, 5))
      assert.is_nil(second.data.model)

      vim.cmd("Claudinho tab " .. second.number)

      assert.is_true(ctx.sessions.active() == second)
      local text = status_text()
      assert.truthy(text:find("5h 24%% %("), text)
      assert.truthy(text:find("7d 41%% %("), text)
      assert.is_nil(text:find("Opus", 1, true), "the model of the other tab leaked: " .. text)
    end)

    ---A window that resets in 2 seconds leaves the value in less than a second after its reset.
    ---@param tab ClaudinhoSession
    ---@param resets_at integer
    local function assert_window_leaves(tab, resets_at)
      local usage = require("claudinho.usage")
      assert.is_not_nil(usage.state.value.five_hour)
      local gone = vim.wait(5000, function()
        return usage.state.value.five_hour == nil
      end, 5)
      local late = usage.now() - resets_at
      assert.is_true(gone, "the window did not leave")
      assert.is_true(late <= 1.0, ("the window left %.2f s after its reset"):format(late))
      assert.is_not_nil(usage.state.value.seven_day, "the other window left with it")
      assert.is_true(tab.lock_port ~= nil or tab.state == "exited")
    end

    it("of a window that resets in 2 s leaves the status line within a second, with the tab running", function()
      start()
      local tab = new_tab()
      local refreshes = 0
      local window = require("claudinho.ui.window")
      local refresh = window.refresh
      window.refresh = function(...)
        refreshes = refreshes + 1
        return refresh(...)
      end
      local resets_at = os.time() + 2
      post(tab, body({ rate_limits = LIMITS(resets_at, os.time() + 3 * 86400) }))
      assert.is_true(vim.wait(1000, function()
        return tab.data.model ~= nil
      end, 5))
      assert.truthy(status_text():find("5h 24%%"))

      assert_window_leaves(tab, resets_at)

      assert.is_true(refreshes >= 1, "the window was not redrawn")
      local text = status_text()
      assert.is_nil(text:find("5h", 1, true), text)
      assert.truthy(text:find("7d 41%%"), text)
      assert.truthy(text:find("Opus 5.5", 1, true), text)
    end)

    it("of a window that resets in 2 s leaves with the window hidden", function()
      start()
      local tab = new_tab()
      local resets_at = os.time() + 2
      post(tab, body({ rate_limits = LIMITS(resets_at, os.time() + 3 * 86400) }))
      assert.is_true(vim.wait(1000, function()
        return tab.data.model ~= nil
      end, 5))
      vim.cmd("Claudinho hide")
      assert.is_false(require("claudinho.ui.window").is_visible())

      assert_window_leaves(tab, resets_at)

      -- The next open draws the right thing.
      vim.cmd("Claudinho open")
      assert.is_nil(status_text():find("5h", 1, true))
    end)

    it("of a window that resets in 2 s leaves with the tab ended", function()
      start()
      local tab = new_tab()
      local resets_at = os.time() + 2
      post(tab, body({ rate_limits = LIMITS(resets_at, os.time() + 3 * 86400) }))
      assert.is_true(vim.wait(1000, function()
        return tab.data.model ~= nil
      end, 5))
      vim.fn.jobstop(tab.job)
      assert.is_true(vim.wait(3000, function()
        return tab.state == "exited"
      end, 10))

      assert_window_leaves(tab, resets_at)

      -- An ended tab keeps its last status: the model stays, the expired window does not.
      local text = status_text()
      assert.is_nil(text:find("5h", 1, true), text)
      assert.truthy(text:find("Opus 5.5", 1, true), text)
    end)

    it("is cut to fit a narrow window: the hours first, then the second item, then both", function()
      start()
      local tab = new_tab()
      assert.is_true(wait_screen_mode(tab, "auto"))
      local now = require("claudinho.usage").now()
      local five_reset, seven_reset = math.floor(now) + 3600, math.floor(now) + 3 * 86400
      post(tab, body({ rate_limits = LIMITS(five_reset, seven_reset) }))
      assert.is_true(vim.wait(1000, function()
        return tab.data.mode == "auto" and tab.data.model ~= nil
      end, 5))
      local status = require("claudinho.ui.status")
      local win = require("claudinho.ui.window").win()
      local left = "Opus 5.5 · high · auto"
      local five_time = status.format_reset(five_reset, now)
      local seven_time = status.format_reset(seven_reset, now)
      local full = ("5h 24%% (%s) · 7d 41%% (%s)"):format(five_time, seven_time)

      ---@param width integer
      ---@return string
      local function at(width)
        vim.api.nvim_win_set_width(win, width)
        vim.g.statusline_winid = win
        return vim.api.nvim_eval_statusline(status.render(), { winid = win, maxwidth = 500 }).str
      end

      local fits_all = vim.fn.strdisplaywidth(left) + status.MIN_GAP + vim.fn.strdisplaywidth(full)
      local text = at(fits_all)
      assert.truthy(text:find("5h 24% (" .. five_time .. ")", 1, true), text)
      assert.truthy(text:find("7d 41% (" .. seven_time .. ")", 1, true), text)

      text = at(fits_all - 1)
      assert.is_nil(text:find("(", 1, true), text)
      assert.truthy(text:find("5h 24% · 7d 41%", 1, true), text)

      local fits_short = vim.fn.strdisplaywidth(left) + status.MIN_GAP + vim.fn.strdisplaywidth("5h 24% · 7d 41%")
      text = at(fits_short)
      assert.truthy(text:find("5h 24% · 7d 41%", 1, true), text)

      text = at(fits_short - 1)
      assert.truthy(text:find("5h 24%", 1, true), text)
      assert.is_nil(text:find("7d", 1, true), text)

      local fits_one = vim.fn.strdisplaywidth(left) + status.MIN_GAP + vim.fn.strdisplaywidth("5h 24%")
      text = at(fits_one - 1)
      assert.is_nil(text:find("5h", 1, true), text)
      -- The left side is never cut for the usage.
      assert.truthy(text:find(left, 1, true), text)
    end)
  end)

  describe("the usage with laststatus=3 and the focus in the Claude window", function()
    it("is cut by the width of the Claude window, and the global line follows resizes with no other action", function()
      local tui_child = require("tests.helpers.tui_child")
      local status = require("claudinho.ui.status")
      local now = os.time()
      local five_reset, seven_reset = now + 3600, now + 3 * 86400
      local child = tui_child.start({
        layout = "right",
        laststatus = 3,
        columns = 200,
        lines = 40,
        screen = "2.1.328/start_no_suggestion",
      })
      local ok, err = pcall(function()
        assert(tui_child.wait_mode(child, 1, "auto"), "the stub did not draw the start screen")
        assert.equals(204, child:post(1, body({ rate_limits = LIMITS(five_reset, seven_reset) })).status)
        assert(child:wait("return require('claudinho.sessions').active().data.model ~= nil", 2000))
        child:focus("claude", "n")

        local left = "Opus 5.5 · high · auto"
        local five_time = status.format_reset(five_reset, now)
        local seven_time = status.format_reset(seven_reset, now)
        local full = ("5h 24%% (%s) · 7d 41%% (%s)"):format(five_time, seven_time)
        local fits_all = vim.fn.strdisplaywidth(left) + status.MIN_GAP + vim.fn.strdisplaywidth(full)
        local fits_short = vim.fn.strdisplaywidth(left) + status.MIN_GAP + vim.fn.strdisplaywidth("5h 24% · 7d 41%")
        local fits_one = vim.fn.strdisplaywidth(left) + status.MIN_GAP + vim.fn.strdisplaywidth("5h 24%")

        ---The global line as the screen shows it, read after the child drew it (nothing asks for a redraw here).
        ---@return string line
        local function line()
          child:settle(200)
          return table.concat(child:exec([[
            local row = vim.o.lines - vim.o.cmdheight
            local cells = {}
            for col = 1, vim.o.columns do
              cells[#cells + 1] = vim.fn.screenstring(row, col)
            end
            return cells
          ]]))
        end

        ---@param width integer
        ---@return string
        local function at(width)
          child:exec("vim.api.nvim_set_current_win(require('claudinho.ui.window').win())")
          child:exec("vim.cmd(('vertical resize %d'):format(...))", width)
          return line()
        end

        local text = at(fits_all)
        assert.truthy(text:find("5h 24% (" .. five_time .. ")", 1, true), text)
        assert.truthy(text:find("7d 41% (" .. seven_time .. ")", 1, true), text)
        assert.equals(200 - fits_all, #text:match("^ *"))

        text = at(fits_all - 1)
        assert.is_nil(text:find("(", 1, true), text)
        assert.truthy(text:find("5h 24% · 7d 41%", 1, true), text)

        text = at(fits_short - 1)
        assert.truthy(text:find("5h 24%", 1, true), text)
        assert.is_nil(text:find("7d", 1, true), text)

        text = at(fits_one - 1)
        assert.is_nil(text:find("5h", 1, true), text)
        assert.truthy(text:find(left, 1, true), text)

        -- A new screen width moves the window, and the line moves with it.
        at(fits_all)
        child:exec("vim.o.columns = 180")
        text = line()
        assert.equals(180 - fits_all, #text:match("^ *"))
        assert.truthy(text:find("5h 24% (" .. five_time .. ")", 1, true), text)
      end)
      child:stop()
      assert(ok, err)
    end)
  end)

  describe("laststatus=0", function()
    it("keeps the subcommands working: mode-next and select-effort reach the TUI", function()
      start()
      local tab = new_tab()
      assert.is_true(wait_screen_mode(tab, "auto"))
      vim.o.laststatus = 0

      vim.cmd("Claudinho mode-next")
      assert.is_true(vim.wait(2000, function()
        return received(tab) == SHIFT_TAB
      end, 10))
      assert.is_true(wait_screen_mode(tab, "default"))

      vim.cmd("Claudinho select-effort")
      assert.is_true(vim.wait(2000, function()
        return received(tab) == SHIFT_TAB .. CLEAR .. "/effort\r"
      end, 10))
      assert.is_true(wait_screen(tab, function(screen)
        return screen.prompt == nil
      end))
      assert.same({}, replies)
    end)
  end)
end)
