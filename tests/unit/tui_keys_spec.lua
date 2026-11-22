--- The guard and the key sending of `tui_keys`. The screens come from the measured fixtures through the real
--- `tui_screen.parse`; the tab registry, notify, terminal facade and window are fakes that record what is asked.
--- A prompt of one row (typed or gray) is cleared with Ctrl-E, Ctrl-U in the same send; no case sends that over a
-- screen that is not recognized, vim NORMAL, two or more rows, an image marker, or Shift+Tab.
require("tests.busted_setup")

describe("claudinho.tui_keys", function()
  local tui_keys, tui_screen
  local log, state, replies
  local restore_list
  local loaded_names = {
    "claudinho.tui_keys",
    "claudinho.sessions",
    "claudinho.notify",
    "claudinho.terminal",
    "claudinho.ui.window",
  }
  local saved_loaded

  local function stub(tbl, key, value)
    table.insert(restore_list, { tbl, key, tbl[key] })
    tbl[key] = value
  end

  ---@param name string Fixture file, without the folder
  ---@return string[]
  local function fixture(name)
    for _, version in ipairs({ "2.1.330", "2.1.329", "2.1.328" }) do
      local file = io.open("tests/fixtures/tui/" .. version .. "/" .. name .. ".txt", "r")
      if file then
        local lines = {}
        for line in file:lines() do
          table.insert(lines, line)
        end
        file:close()
        return lines
      end
    end
    error("no fixture " .. name)
  end

  ---Show a fixture on the screen of the fake tab.
  local function show(name)
    state.screen = tui_screen.parse(fixture(name))
  end

  local function new_tab(opts)
    opts = opts or {}
    return {
      number = opts.number or 1,
      state = opts.state or "running",
      buf = 7,
      vim_mode = opts.vim_mode,
      config = opts.config or { terminal = { prompt_suggestions = true } },
    }
  end

  before_each(function()
    saved_loaded, restore_list = {}, {}
    for _, name in ipairs(loaded_names) do
      saved_loaded[name] = package.loaded[name]
      package.loaded[name] = nil
    end
    log = {}
    replies = {}
    state = { active = new_tab(), send_result = true, mode = "t" }

    package.loaded["claudinho.notify"] = {
      reply = function(msg)
        table.insert(replies, msg)
      end,
    }
    package.loaded["claudinho.sessions"] = {
      NO_TABS = "No Claude tabs open",
      active = function()
        return state.active
      end,
      exited_message = function(s)
        return ("Claude %d has exited; run :Claudinho tab-restart %d"):format(s.number, s.number)
      end,
    }
    package.loaded["claudinho.terminal"] = {
      send_to_terminal = function(text, opts)
        table.insert(log, { "send", text, opts })
        return state.send_result
      end,
    }
    package.loaded["claudinho.ui.window"] = {
      show = function(opts)
        table.insert(log, { "show", opts })
      end,
    }

    tui_screen = require("claudinho.sources.tui_screen")
    stub(tui_screen, "read", function(buf)
      table.insert(log, { "read", buf })
      return state.screen
    end)
    stub(vim.api, "nvim_get_mode", function()
      return { mode = state.mode }
    end)
    stub(
      vim,
      "cmd",
      setmetatable({
        startinsert = function()
          table.insert(log, { "startinsert" })
        end,
      }, {
        __call = function() end,
      })
    )

    tui_keys = require("claudinho.tui_keys")
    show("empty_after_esc")
  end)

  after_each(function()
    for i = #restore_list, 1, -1 do
      local entry = restore_list[i]
      entry[1][entry[2]] = entry[3]
    end
    for _, name in ipairs(loaded_names) do
      package.loaded[name] = saved_loaded[name]
    end
  end)

  ---@return string[] The kinds of the logged events, in order
  local function kinds()
    local out = {}
    for _, entry in ipairs(log) do
      table.insert(out, entry[1])
    end
    return out
  end

  local function sent()
    local out = {}
    for _, entry in ipairs(log) do
      if entry[1] == "send" then
        table.insert(out, entry)
      end
    end
    return out
  end

  local actions = {
    mode_next = function()
      return tui_keys.mode_next()
    end,
    select_effort = function()
      return tui_keys.select_effort()
    end,
    send_model = function()
      return tui_keys.send_model("opus")
    end,
  }
  local action_names = { "mode_next", "select_effort", "send_model" }

  describe("the common steps", function()
    for _, name in ipairs(action_names) do
      local action = actions[name]
      it(name .. " replies and sends nothing without tabs", function()
        state.active = nil

        assert.is_false(action())

        assert.are.same({ "No Claude tabs open" }, replies)
        assert.are.same({}, log)
      end)

      it(name .. " replies with the exit message when the tab has exited", function()
        state.active = new_tab({ number = 3, state = "exited" })

        assert.is_false(action())

        assert.are.same({ "Claude 3 has exited; run :Claudinho tab-restart 3" }, replies)
        assert.are.same({}, log)
      end)

      it(name .. " answers the vim reply in vim NORMAL mode, before reading the screen", function()
        state.active = new_tab({ number = 2, vim_mode = "NORMAL" })

        assert.is_false(action())

        assert.are.same({ "Claude 2: switch the Claude prompt to insert mode first" }, replies)
        assert.are.same({}, log)
      end)

      it(name .. " goes on in vim INSERT mode with the INSERT marker on the screen", function()
        state.active = new_tab({ vim_mode = "INSERT" })
        show("vim_insert_line")

        assert.is_true(action())

        assert.are.equal(1, #sent())
      end)

      for _, dialog in ipairs({ "permission_edit", "trust_folder", "plan_approval", "effort_picker" }) do
        it(name .. " answers busy on the " .. dialog .. " screen", function()
          show(dialog)

          assert.is_false(action())

          assert.are.same({ "Claude 1: finish the open prompt in Claude first" }, replies)
          assert.are.same({}, sent())
        end)
      end

      it(name .. " answers busy when the screen cannot be read", function()
        state.screen = nil

        assert.is_false(action())

        assert.are.same({ "Claude 1: finish the open prompt in Claude first" }, replies)
        assert.are.same({}, sent())
      end)
    end
  end)

  describe("mode_next", function()
    it("sends Shift+Tab without a carriage return, even with text on the prompt", function()
      show("typed_text")

      assert.is_true(tui_keys.mode_next())

      assert.are.same({ { "send", "\27[Z", { submit = false } } }, sent())
      assert.are.same({}, replies)
    end)

    it("shows no window and does not change the mode", function()
      tui_keys.mode_next()

      assert.are.same({ "read", "send" }, kinds())
    end)

    it("returns false when the channel is closed", function()
      state.send_result = false

      assert.is_false(tui_keys.mode_next())
    end)
  end)

  describe("select_effort", function()
    it("sends /effort, shows the window with focus and enters terminal mode", function()
      state.mode = "n"

      assert.is_true(tui_keys.select_effort())

      assert.are.same({ { "send", "\5\21/effort", nil } }, sent())
      assert.are.same({ "read", "send", "show", "startinsert" }, kinds())
      assert.are.same({ { "show", { focus = true } } }, { log[3] })
    end)

    it("does not start insert when it is in terminal mode already", function()
      state.mode = "t"

      tui_keys.select_effort()

      assert.are.same({ "read", "send", "show" }, kinds())
    end)

    it("shows nothing when the send fails", function()
      state.send_result = false

      assert.is_false(tui_keys.select_effort())

      assert.are.same({ "read", "send" }, kinds())
    end)
  end)

  describe("send_model", function()
    it("clears the empty row and sends /model <value>", function()
      assert.is_true(tui_keys.send_model("opus[1m]"))

      assert.are.same({ { "send", "\5\21/model opus[1m]", nil } }, sent())
      assert.are.same({ "read", "send" }, kinds())
    end)
  end)

  local CLEAR = "\5\21"
  local RULE = string.rep("\226\148\128", 80)
  local MARK = "\226\157\175\194\160"

  ---A screen built by hand: rule, entry rows, rule, footer.
  local function show_entry(entry)
    local lines = { "  transcript", RULE }
    for _, line in ipairs(entry) do
      table.insert(lines, line)
    end
    table.insert(lines, RULE)
    table.insert(lines, "")
    table.insert(lines, "  auto mode on (shift+tab to cycle)")
    state.screen = tui_screen.parse(lines)
  end

  describe("one row on the prompt", function()
    local one_row = {
      { "typed_text", "typed text" },
      { "start_auto", "the gray Try example" },
      { "suggestion_after_reply", "a gray suggestion" },
      { "suggestion_after_delete", "a gray suggestion that came back" },
      { "working_text", "text typed while Claude works" },
      { "hint_suggestion", "the suggestion with the Ctrl-Y hint" },
      { "pasted_text", "the pasted text marker" },
      { "at_menu", "an open @ menu" },
      { "vim_insert_line", "a line in vim INSERT" },
    }

    for _, case in ipairs(one_row) do
      local fixture_name, what = case[1], case[2]
      it("select_effort clears " .. what .. " (" .. fixture_name .. ") in one send", function()
        show(fixture_name)

        assert.is_true(tui_keys.select_effort())

        assert.are.same({ { "send", CLEAR .. "/effort", nil } }, sent())
        assert.are.same({}, replies)
      end)

      it("send_model clears " .. what .. " (" .. fixture_name .. ") in one send", function()
        show(fixture_name)

        assert.is_true(tui_keys.send_model("x"))

        assert.are.same({ { "send", CLEAR .. "/model x", nil } }, sent())
      end)
    end

    it("clears in vim INSERT and with vim_mode nil", function()
      show("vim_insert_line")
      state.active = new_tab({ vim_mode = "INSERT" })
      assert.is_true(tui_keys.select_effort())
      show("typed_text")
      state.active = new_tab({ vim_mode = nil })
      assert.is_true(tui_keys.select_effort())

      assert.are.same({ CLEAR .. "/effort", CLEAR .. "/effort" }, { sent()[1][2], sent()[2][2] })
    end)

    it("select_effort shows the window with focus and enters terminal mode after clearing", function()
      state.mode = "n"
      show("typed_text")

      assert.is_true(tui_keys.select_effort())

      assert.are.same({ "read", "send", "show", "startinsert" }, kinds())
      assert.are.same({ "show", { focus = true } }, log[3])
    end)

    it("logs guard: clear line and never the text", function()
      local logger = require("claudinho.logger")
      local lines = {}
      stub(logger, "debug", function(component, ...)
        local parts = {}
        for _, v in ipairs({ ... }) do
          table.insert(parts, tostring(v))
        end
        table.insert(lines, component .. " " .. table.concat(parts, " "))
      end)
      show("typed_text")

      tui_keys.select_effort()

      assert.same({ "status guard: clear line" }, lines)
    end)

    it("ready gives true, nil, true", function()
      show("typed_text")

      assert.are.same({ true, nil, true }, { tui_keys.ready(new_tab(), true) })
    end)

    it("never reads prompt_suggestions: the same send with true, false and no terminal table", function()
      local suggestions_off = require("claudinho.config").suggestions_off
      local calls = 0
      stub(require("claudinho.config"), "suggestions_off", function(...)
        calls = calls + 1
        return suggestions_off(...)
      end)
      show("start_auto")
      for _, config in ipairs({
        { terminal = { prompt_suggestions = true } },
        { terminal = { prompt_suggestions = false } },
        {},
      }) do
        state.active = new_tab({ config = config })
        assert.is_true(tui_keys.select_effort())
      end

      assert.are.same({ CLEAR .. "/effort", CLEAR .. "/effort", CLEAR .. "/effort" }, {
        sent()[1][2],
        sent()[2][2],
        sent()[3][2],
      })
      assert.are.equal(0, calls)
    end)
  end)

  describe("vim editor mode", function()
    local VIM = "Claude 1: switch the Claude prompt to insert mode first"

    for _, name in ipairs({ "select_effort", "send_model" }) do
      it(name .. " refuses when vim_mode lags: INSERT in the POST, no INSERT marker on the screen", function()
        state.active = new_tab({ vim_mode = "INSERT" })
        show("typed_text")

        assert.is_false(actions[name]())

        assert.are.same({ VIM }, replies)
        assert.are.same({}, sent())
      end)

      it(name .. " refuses the NORMAL screen even when the POST says INSERT", function()
        state.active = new_tab({ vim_mode = "INSERT" })
        show("vim_normal")

        assert.is_false(actions[name]())

        assert.are.same({ VIM }, replies)
        assert.are.same({}, sent())
      end)

      it(name .. " clears and sends with vim INSERT in the POST and on the screen", function()
        state.active = new_tab({ vim_mode = "INSERT" })
        show("vim_insert_line")

        assert.is_true(actions[name]())

        assert.are.equal(CLEAR, sent()[1][2]:sub(1, 2))
      end)

      it(name .. " does not need the marker when vim editor mode is off (vim_mode nil)", function()
        state.active = new_tab({ vim_mode = nil })
        show("vim_normal")

        assert.is_true(actions[name]())
      end)

      it(name .. " answers busy, not vim, over a dialog in vim INSERT", function()
        state.active = new_tab({ vim_mode = "INSERT" })
        show("permission_edit")

        assert.is_false(actions[name]())

        assert.are.same({ "Claude 1: finish the open prompt in Claude first" }, replies)
      end)
    end

    it("mode_next needs no INSERT marker", function()
      state.active = new_tab({ vim_mode = "INSERT" })
      show("typed_text")

      assert.is_true(tui_keys.mode_next())

      assert.are.same({ { "send", "\27[Z", { submit = false } } }, sent())
    end)
  end)

  describe("text that is not cleared", function()
    local refused = {
      { "multiline", "two rows" },
      { "wrapped_line", "a long line that wraps" },
      { "wrapped_after_ctrl_u", "a wrapped line after Ctrl-U (an empty row)" },
    }
    local TEXT = "Claude 1: clear the prompt first (only a single line is cleared for you)"

    for _, name in ipairs({ "select_effort", "send_model" }) do
      for _, case in ipairs(refused) do
        for _, suggestions in ipairs({ true, false }) do
          it(
            ("%s refuses %s (%s) with prompt_suggestions = %s"):format(name, case[2], case[1], tostring(suggestions)),
            function()
              state.active = new_tab({ config = { terminal = { prompt_suggestions = suggestions } } })
              show(case[1])

              assert.is_false(actions[name]())

              assert.are.same({ TEXT }, replies)
              assert.are.same({}, sent())
            end
          )
        end
      end

      it(name .. " refuses a line with an image marker and sends nothing", function()
        show_entry({ MARK .. "look [Image #1]" })

        assert.is_false(actions[name]())

        assert.are.same({ TEXT }, replies)
        assert.are.same({}, sent())
      end)

      it(name .. " refuses a prompt of only blank rows", function()
        show_entry({ MARK, "  ", "  " })

        assert.is_false(actions[name]())

        assert.are.same({ TEXT }, replies)
        assert.are.same({}, sent())
      end)

      it(name .. " refuses one row in vim NORMAL with the vim reply and sends nothing", function()
        state.active = new_tab({ vim_mode = "NORMAL" })
        show("typed_text")

        assert.is_false(actions[name]())

        assert.are.same({ "Claude 1: switch the Claude prompt to insert mode first" }, replies)
        assert.are.same({}, sent())
      end)

      it(name .. " logs the refusal reason, never the screen", function()
        local logger = require("claudinho.logger")
        local lines = {}
        stub(logger, "debug", function(component, ...)
          local parts = {}
          for _, v in ipairs({ ... }) do
            table.insert(parts, tostring(v))
          end
          table.insert(lines, component .. " " .. table.concat(parts, " "))
        end)
        show("multiline")
        actions[name]()
        assert.same({ "status guard refused: text" }, lines)
        state.active = new_tab({ vim_mode = "NORMAL" })
        lines = {}
        actions[name]()
        assert.same({ "status guard refused: vim" }, lines)
        state.active = new_tab({ state = "exited" })
        lines = {}
        actions[name]()
        assert.same({ "status guard refused: exited" }, lines)
        state.active = nil
        lines = {}
        actions[name]()
        assert.same({ "status guard refused: no tab" }, lines)
      end)

      for _, empty in ipairs({ "empty_after_esc", "start_no_suggestion", "working_empty" }) do
        it(name .. " clears the one empty row of " .. empty .. " in the same send", function()
          show(empty)

          assert.is_true(actions[name]())

          assert.are.equal(1, #sent())
          assert.are.equal(CLEAR, sent()[1][2]:sub(1, 2))
          assert.are.same({}, replies)
        end)
      end
    end

    it("mode_next sends only Shift+Tab over one row, two rows and a wrapped line", function()
      for _, name in ipairs({ "typed_text", "multiline", "wrapped_line", "start_auto" }) do
        log = {}
        show(name)

        assert.is_true(tui_keys.mode_next())

        assert.are.same({ { "send", "\27[Z", { submit = false } } }, sent())
      end
    end)
  end)

  describe("the replies", function()
    it("are exactly the ones of M.REPLIES", function()
      assert.are.same({
        busy = "Claude %d: finish the open prompt in Claude first",
        text = "Claude %d: clear the prompt first (only a single line is cleared for you)",
        vim = "Claude %d: switch the Claude prompt to insert mode first",
      }, tui_keys.REPLIES)
    end)

    it("CLEAR_LINE is Ctrl-E then Ctrl-U", function()
      assert.are.equal("\5\21", tui_keys.CLEAR_LINE)
    end)

    it("ready gives the formatted reply with the number of the tab", function()
      show("multiline")

      local ok, reply, clear = tui_keys.ready(new_tab({ number = 5 }), true)

      assert.is_false(ok)
      assert.are.equal("Claude 5: clear the prompt first (only a single line is cleared for you)", reply)
      assert.is_false(clear)
    end)

    it("ready needs no empty prompt when asked not to", function()
      show("typed_text")

      assert.are.same({ true, nil, false }, { tui_keys.ready(new_tab(), false) })
    end)
  end)

  describe("the read and the send", function()
    it("happen in one call with nothing scheduled between them", function()
      for _, name in ipairs({ "schedule", "defer_fn", "wait" }) do
        stub(vim, name, function()
          error("vim." .. name .. " called between the read and the send")
        end)
      end

      assert.is_true(tui_keys.send_model("opus"))

      assert.are.same({ "read", "send" }, kinds())
    end)

    it("report the closed channel through the terminal facade, once", function()
      state.send_result = false

      assert.is_false(tui_keys.send_model("opus"))

      assert.are.same({}, replies)
      assert.are.equal(1, #sent())
    end)
  end)
end)
