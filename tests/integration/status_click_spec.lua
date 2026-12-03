-- Clicks on the status line of the Claude window (interactive-status rules 2 to 8, 14 to 16): a child Neovim
-- (`nvim --embed --headless --clean`, driven over RPC) runs the real plugin with a tab that runs the TUI stub
-- (tests/bin/claude_tui.lua, which draws the screens measured in Claude Code). The spec sends real mouse events to the
-- child and reads the bytes the stub received, the window and the mode of the child.
--
-- Findings kept here as tests:
--   * A left click on the status line of another window takes terminal mode away (`t` becomes `nt`) and the plugin gives
--     it back; the window and the mode are the same after the mode region is clicked.
--   * A left click in insert mode takes nothing away: the mode stays `i` and no `i:*` ModeChanged fires, so the
--     `left_mode == "i"` branch of the click handler never runs from a real click (it is covered by the unit spec only).
--   * `nvim_input_mouse` ignores 'mouse' (the Neovim TUI is what stops mouse reporting when it is empty), so a click with
--     `mouse=` cannot be tested here; the spec's "mouse=: nothing" case is left out.
-- Under busted's mock vim it is pending; scripts/run_integration_tests_individually.sh runs it in Neovim.
if vim == nil or vim.fn.has("nvim") ~= 1 or (vim.uv or vim.loop) == nil or vim.wait == nil or vim.system == nil then
  describe("status line clicks", function()
    pending("needs a real Neovim")
  end)
  return
end

describe("status line clicks", function()
  local tui_child = require("tests.helpers.tui_child")

  local SHIFT_TAB = "\27[Z"
  local CLEAR = "\5\21"
  local START_SCREEN = "2.1.328/start_no_suggestion"

  -- Time between the press and the release of a click, as a hand makes it.
  local HOLD_MS = 80

  -- With `laststatus=3` and the focus in the Claude window, the release of a click on the global status line takes
  -- terminal mode away again, after the click handler has given it back (`t:nt` at the `<LeftRelease>`, measured in
  -- Neovim 0.12.3 with 80 ms between press and release). A click whose release comes at once (no gap) is not hurt, which
  -- is why this was not seen earlier. The cases marked `defect` below fail until `ui/status.lua` gives the mode back
  -- after the release (scope request in the implementation log); they are pending, not deleted. Set this to false when
  -- the code is fixed, and every case runs.
  local KNOWN_DEFECT = false

  local STATUS = {
    session_id = "123e4567-e89b-12d3-a456-426614174000",
    model = { id = "claude-opus-5-5", display_name = "Opus 5.5" },
    effort = { level = "high" },
    rate_limits = {
      five_hour = { used_percentage = 23.5, resets_at = os.time() + 3600 },
      seven_day = { used_percentage = 41.2, resets_at = os.time() + 3 * 86400 },
    },
  }

  ---@type TuiChild|nil
  local child
  local stop_group = vim.api.nvim_create_augroup("StatusClickSpec", { clear = true })

  ---Wait until the stub has received at least the bytes, then a little longer, and compare: nothing extra may arrive.
  ---@param expected string
  local function assert_received(expected)
    assert(child)
    local reached = vim.wait(3000, function()
      return #child:received(1) >= #expected
    end, 10)
    child:settle(200)
    assert.equals(expected, child:received(1))
    assert.is_true(reached or expected == "")
  end

  local function assert_nothing_sent()
    assert(child)
    child:settle(300)
    assert.equals("", child:received(1))
  end

  ---The child, started once for the whole file (a Neovim and a tab take about a second to start).
  ---@return TuiChild
  local function ensure_child()
    if child then
      return child
    end
    child = tui_child.start({ layout = "right", laststatus = 2, screen = START_SCREEN })
    -- A hand takes a moment between the press and the release; both events matter for the mode (see KNOWN_DEFECT).
    child.hold_ms = HOLD_MS
    vim.api.nvim_create_autocmd("VimLeavePre", {
      group = stop_group,
      callback = function()
        if child then
          child:stop()
          child = nil
        end
      end,
    })
    child:exec([[
      -- vim.ui.select would wait for a key in a headless Neovim: keep the call for the spec.
      vim.ui.select = function(items, opts, on_choice)
        _G.picked = { items = items, opts = opts, on_choice = on_choice }
      end
      _G.transitions = {}
      vim.api.nvim_create_autocmd("ModeChanged", {
        callback = function()
          table.insert(_G.transitions, vim.v.event.old_mode .. ":" .. vim.v.event.new_mode)
        end,
      })
    ]])
    return child
  end

  ---A known state before every test: the start screen, the status data, the editor in normal mode, nothing recorded.
  ---@param laststatus integer
  local function reset(laststatus)
    local c = ensure_child()
    c:exec(
      [[
      local laststatus = ...
      vim.o.mouse = "nvi"
      vim.o.laststatus = laststatus
      _G.replies = {}
      _G.picked = nil
      require("claudinho.ui.window").show()
    ]],
      laststatus
    )
    c:screen(1, START_SCREEN)
    assert(tui_child.wait_mode(c, 1, "auto"), "the stub did not draw the start screen")
    assert.equals(204, c:post(1, STATUS).status)
    assert(
      c:wait("return require('claudinho.sessions').active().data.mode == 'auto'", 2000),
      "the mode of the tab is not auto"
    )
    c:clear_received(1)
  end

  ---Focus, then forget the mode changes that getting there caused.
  ---@param where "editor"|"claude"
  ---@param mode "n"|"i"|"t"
  local function focus(where, mode)
    assert(child)
    child:focus(where, mode)
    child:settle(150)
    child:exec("_G.transitions = {}; _G.picked = nil")
  end

  ---@return boolean
  local function choice_open()
    assert(child)
    return child:exec("return _G.picked ~= nil")
  end

  ---@return string[]
  local function transitions()
    assert(child)
    return child:exec("return _G.transitions")
  end

  local function stub_shows_effort_picker()
    assert(child)
    return child:wait(
      [[
      local s = require("claudinho.sessions").active()
      local screen = require("claudinho.sources.tui_screen").read(s.buf)
      return screen ~= nil and screen.prompt == nil
    ]],
      3000
    )
  end

  ---`it`, or `pending` for a case that fails because of KNOWN_DEFECT.
  ---@param skip boolean|nil
  ---@return function
  local function test_unless(skip)
    return skip and pending or it
  end

  for _, case in ipairs({
    { laststatus = 2, where = "editor", mode = "n" },
    { laststatus = 2, where = "editor", mode = "i" },
    { laststatus = 2, where = "claude", mode = "t" },
    { laststatus = 2, where = "claude", mode = "n" },
    { laststatus = 3, where = "claude", mode = "t", defect = { mode = true, effort = true } },
    { laststatus = 3, where = "claude", mode = "n", defect = { effort = true } },
  }) do
    local label = ("laststatus=%d, focus in the %s window, mode %s"):format(case.laststatus, case.where, case.mode)
    local is_terminal = case.where == "claude" and case.mode == "t"
    local defect = KNOWN_DEFECT and case.defect or {}

    describe(label, function()
      before_each(function()
        reset(case.laststatus)
        focus(case.where, case.mode)
      end)

      test_unless(defect.mode)(
        "sends Shift+Tab for a click on the mode and leaves the window and the mode as they were",
        function()
          local before = child:state()

          child:click_region("mode")

          assert_received(SHIFT_TAB)
          assert.same(before, child:state())
          -- The focus never moved, and the mode went back where it was.
          assert.is_true(
            child:wait(
              "return require('claudinho.sources.tui_screen').read(require('claudinho.sessions').active().buf).mode == 'default'",
              2000
            )
          )
        end
      )

      test_unless(defect.effort)(
        "sends /effort for a click on the effort and puts the user in the picker in terminal mode",
        function()
          child:click_region("effort")

          assert_received(CLEAR .. "/effort\r")
          assert.is_true(stub_shows_effort_picker())
          assert.same({ mode = "t", in_claude = true }, child:state())
        end
      )

      it("opens the model choice for a click on the model and sends the chosen model", function()
        local before = child:state()

        child:click_region("model")

        assert.is_true(child:wait("return _G.picked ~= nil", 3000), "the model choice did not open")
        assert_nothing_sent()
        -- The choice takes the input over: terminal mode is not given back, everything else is untouched.
        local expected = vim.deepcopy(before)
        if is_terminal then
          expected.mode = "nt"
        end
        assert.same(expected, child:state())

        local value = child:exec([[
          local picked = _G.picked
          local choice = picked.items[1]
          picked.on_choice(choice)
          return choice.value
        ]])
        assert_received(CLEAR .. "/model " .. value .. "\r")
      end)
    end)
  end

  describe("clicks that do nothing", function()
    before_each(function()
      reset(2)
      focus("editor", "n")
    end)

    it("ignores the right button and the middle button on every region", function()
      local before = child:state()
      for _, region in ipairs({ "model", "effort", "mode" }) do
        child:click_region(region, "right")
        child:click_region(region, "middle")
      end

      assert_nothing_sent()
      assert.same(before, child:state())
      assert.is_false(choice_open())
      assert.same({}, child:exec("return _G.replies"))
    end)

    it("ignores a click on the usage on the right", function()
      local before = child:state()

      child:click_region("usage")

      assert_nothing_sent()
      assert.same(before, child:state())
      assert.is_false(choice_open())
    end)

    it("ignores a click on the context item on the right, with every button", function()
      assert(child)
      local context = { total_input_tokens = 84000, context_window_size = 200000, used_percentage = 42 }
      assert.equals(204, child:post(1, vim.tbl_extend("force", STATUS, { context_window = context })).status)
      assert(child:wait("return require('claudinho.sessions').active().data.context ~= nil", 2000))
      local ok, err = pcall(function()
        -- A cell inside the item, as the mouse sees it: the status line of the window, at its bottom row.
        local cell = child:exec([[
          local win = require("claudinho.ui.window").win()
          local width = vim.api.nvim_win_get_width(win)
          vim.g.statusline_winid = win
          local text = vim.api.nvim_eval_statusline(
            require("claudinho.ui.status").render(),
            { winid = win, maxwidth = width }
          ).str
          local from = assert(text:find("ctx 84k/200k (42%)", 1, true), text)
          local pos = vim.api.nvim_win_get_position(win)
          local row = pos[1] + vim.api.nvim_win_get_height(win)
          local col = pos[2] + vim.fn.strdisplaywidth(text:sub(1, from - 1)) + 2
          return { row = row, col = col, char = vim.fn.screenstring(row + 1, col + 1) }
        ]])
        assert.is_true(("ctx 84k/200k (42%)"):find(cell.char, 1, true) ~= nil and cell.char ~= " ", vim.inspect(cell))
        local before = child:state()

        for _, button in ipairs({ "left", "right", "middle" }) do
          child:click(button, cell.row, cell.col)
        end

        assert_nothing_sent()
        assert.same(before, child:state())
        assert.is_false(choice_open())
        assert.same({}, child:exec("return _G.replies"))
      end)
      -- The tab is shared with the other cases: take the context out again.
      child:post(1, vim.tbl_extend("force", STATUS, { context_window = vim.empty_dict() }))
      child:wait(
        [[
        local win = require("claudinho.ui.window").win()
        vim.g.statusline_winid = win
        local text = vim.api.nvim_eval_statusline(
          require("claudinho.ui.status").render(),
          { winid = win, maxwidth = vim.api.nvim_win_get_width(win) }
        ).str
        return text:find("ctx", 1, true) == nil
      ]],
        2000
      )
      assert(ok, err)
    end)

    it("ignores a click on the global status line when the focus is outside the Claude window", function()
      reset(3)
      focus("editor", "n")
      local before = child:state()

      -- The global status line shows the window that has the focus, which is the editor: it has no regions.
      child:click_region("mode")
      child:click_region("effort")
      child:click_region("model")

      assert_nothing_sent()
      assert.same(before, child:state())
      assert.is_false(choice_open())
    end)
  end)

  describe("the mode a click takes away", function()
    it("is not taken from insert mode: no ModeChanged fires and the mode stays insert", function()
      reset(2)
      focus("editor", "i")

      child:click_region("mode")

      assert_received(SHIFT_TAB)
      assert.same({ mode = "i", in_claude = false }, child:state())
      assert.same({}, transitions())
      assert.is_true(child:exec("return require('claudinho.ui.status').left_mode == nil"))
    end)

    it("is taken from terminal mode (t to nt) and given back (nt to t) by a click on the mode", function()
      reset(2)
      focus("claude", "t")

      child:click_region("mode")

      assert_received(SHIFT_TAB)
      assert.is_true(child:wait("return vim.api.nvim_get_mode().mode == 't'", 2000))
      assert.same({ "t:nt", "nt:t" }, transitions())
    end)

    it("is given back after a slow click held past the release timeout, at laststatus=3", function()
      reset(3)
      focus("claude", "t")
      local hold = child.hold_ms
      child.hold_ms = 700
      child:click_region("mode")
      child.hold_ms = hold

      assert_received(SHIFT_TAB)
      assert.is_true(child:wait("return vim.api.nvim_get_mode().mode == 't'", 2000))
      child:settle(300)
      assert.same({ mode = "t", in_claude = true }, child:state())
      -- The late release gave the mode back, and the action ran once.
      assert.equals(SHIFT_TAB, child:received(1))
    end)

    it("is given back after a click on the effort or the model that the guard refuses", function()
      reset(2)
      focus("claude", "t")
      child:screen(1, "2.1.329/permission_edit")
      assert.is_true(
        child:wait(
          "return require('claudinho.sources.tui_screen').read(require('claudinho.sessions').active().buf).prompt == nil",
          3000
        )
      )
      child:exec("_G.transitions = {}")

      child:click_region("effort")
      child:click_region("model")

      assert_nothing_sent()
      assert.is_true(child:wait("return vim.api.nvim_get_mode().mode == 't'", 2000))
      assert.is_false(choice_open())
      assert.equals(2, #child:exec("return _G.replies"))
    end)
  end)

  describe("a row of text on the prompt", function()
    ---@param name string Screen of the stub
    ---@param prompt "text"|"empty"
    local function draw_prompt(name, prompt)
      assert(child)
      child:screen(1, name)
      assert.is_true(
        child:wait(
          ("return require('claudinho.sources.tui_screen').read(require('claudinho.sessions').active().buf).prompt == %q"):format(
            prompt
          ),
          3000
        ),
        "the stub did not draw " .. name
      )
    end

    for _, laststatus in ipairs({ 2, 3 }) do
      describe("laststatus=" .. laststatus, function()
        before_each(function()
          reset(laststatus)
          focus("claude", "t")
        end)

        it("is cleared by a click on the effort, in one write, and the user ends in the picker", function()
          draw_prompt("2.1.328/typed_text", "text")
          child:clear_received(1)

          child:click_region("effort")

          assert_received(CLEAR .. "/effort\r")
          assert.is_true(stub_shows_effort_picker())
          assert.same({ mode = "t", in_claude = true }, child:state())
        end)

        it("opens the model choice with nothing sent, and the choice clears the row in one write", function()
          draw_prompt("2.1.328/typed_text", "text")
          child:clear_received(1)

          child:click_region("model")

          assert.is_true(child:wait("return _G.picked ~= nil", 3000), "the model choice did not open")
          assert_nothing_sent()
          local value = child:exec([[
            local picked = _G.picked
            local choice = picked.items[1]
            picked.on_choice(choice)
            return choice.value
          ]])
          assert_received(CLEAR .. "/model " .. value .. "\r")
        end)

        it("refuses two rows on the effort and the model, sends nothing and gives terminal mode back", function()
          draw_prompt("2.1.328/multiline", "text")
          child:clear_received(1)
          child:exec("_G.transitions = {}")

          child:click_region("effort")
          child:click_region("model")

          assert_nothing_sent()
          assert.is_true(child:wait("return vim.api.nvim_get_mode().mode == 't'", 2000))
          assert.is_false(choice_open())
          assert.same({
            "Claude 1: clear the prompt first (only a single line is cleared for you)",
            "Claude 1: clear the prompt first (only a single line is cleared for you)",
          }, child:exec("return _G.replies"))
        end)
      end)
    end
  end)

  describe("a double click", function()
    it("on the mode sends Shift+Tab twice", function()
      reset(2)
      focus("editor", "n")
      local cell = child:cell("mode")

      child:click("left", cell.row, cell.col)
      child:click("left", cell.row, cell.col)

      assert_received(SHIFT_TAB .. SHIFT_TAB)
    end)
  end)

  -- With `laststatus=3` the global line shows the status of the Claude window in that window's columns only.
  describe("the status in the band of the window at laststatus=3", function()
    local LAYOUTS = {
      { name = "right" },
      { name = "left" },
      { name = "float" },
      { name = "float", border = "single" },
      { name = "bottom" },
    }

    ---The cells of the last screen row of the child, one string per column.
    ---@param c TuiChild
    ---@return string[]
    local function last_row(c)
      return c:exec([[
        local row = vim.o.lines - vim.o.cmdheight - 1
        local cells = {}
        for col = 0, vim.o.columns - 1 do
          cells[#cells + 1] = vim.fn.screenstring(row + 1, col + 1)
        end
        return cells
      ]])
    end

    for _, case in ipairs(LAYOUTS) do
      local label = case.name .. (case.border and (" with 'winborder' " .. case.border) or "")
      it("fills only the columns of the window: " .. label, function()
        local c = tui_child.start({
          layout = case.name,
          laststatus = 3,
          screen = START_SCREEN,
          columns = 120,
          lines = 40,
        })
        c.hold_ms = HOLD_MS
        -- The helpers above act on `child`: hand it this layout's child for the case.
        local shared = child
        child = c
        local ok, err = pcall(function()
          c:exec(
            [[
            vim.ui.select = function(items, opts, on_choice)
              _G.picked = { items = items, opts = opts, on_choice = on_choice }
            end
            local border = ...
            if border then
              vim.o.winborder = border
              local window = require("claudinho.ui.window")
              window.hide()
              window.show()
            end
          ]],
            case.border
          )
          assert(tui_child.wait_mode(c, 1, "auto"), "the stub did not draw the start screen")
          assert.equals(204, c:post(1, STATUS).status)
          assert(c:wait("return require('claudinho.sessions').active().data.mode == 'auto'", 2000))
          c:focus("claude", "t")
          c:settle(150)
          c:clear_received(1)

          local geometry = c:exec([[
            local win = require("claudinho.ui.window").win()
            return {
              col = vim.api.nvim_win_get_position(win)[2],
              width = vim.api.nvim_win_get_width(win),
              columns = vim.o.columns,
            }
          ]])
          local pad = geometry.col + (case.border and 1 or 0)
          local width = math.min(geometry.width, geometry.columns - pad)
          local cells = last_row(c)
          assert.equals(geometry.columns, #cells)

          for col = 1, #cells do
            local inside = col > pad and col <= pad + width
            if not inside then
              assert.truthy(cells[col]:match("^%s*$"), ("column %d outside the band is %q"):format(col - 1, cells[col]))
            end
          end
          assert.equals("Opus 5.5", table.concat(cells, "", pad + 1, pad + 8))
          assert.is_nil(cells[pad + width]:match("^%s*$"), "the usage ends at the last column of the band")

          -- The three clicks act on the cells of their regions; the indent and the rest of the line do nothing.
          if pad > 0 then
            c:click("left", 38, pad - 1)
          end
          if pad + width < geometry.columns then
            c:click("left", 38, pad + width)
          end
          c:click("left", 38, geometry.columns - 1)
          assert_nothing_sent()
          c:click_region("mode")
          assert_received(SHIFT_TAB)
          c:click_region("effort")
          assert_received(SHIFT_TAB .. CLEAR .. "/effort\r")
          -- The effort picker is open on the stub's screen: the guard would refuse the model.
          c:screen(1, START_SCREEN)
          assert(tui_child.wait_mode(c, 1, "auto"), "the stub did not draw the start screen")
          c:click_region("model")
          assert.is_true(c:wait("return _G.picked ~= nil", 3000), "the model choice did not open")
        end)
        c:stop()
        child = shared
        assert(ok, err)
      end)
    end
  end)

  it("stops the child", function()
    if child then
      child:stop()
      child = nil
    end
    vim.api.nvim_clear_autocmds({ group = stop_group })
  end)
end)
