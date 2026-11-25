-- luacheck: globals expect
require("tests.busted_setup")

describe("Configuration", function()
  local config

  local function setup()
    package.loaded["claudinho.config"] = nil
    package.loaded["claudinho.terminal"] = nil

    config = require("claudinho.config")
  end

  local function teardown()
    -- Nothing to clean up for now
  end

  setup()

  it("should have default configuration", function()
    expect(config.defaults).to_be_table()
    expect(config.defaults).to_have_key("port_range")
    expect(config.defaults).to_have_key("log_level")
    expect(config.defaults).to_have_key("track_selection")
    expect(config.defaults).to_have_key("models")
    expect(config.defaults).to_have_key("diff_opts")
    expect(config.defaults.diff_opts).to_have_key("keep_terminal_focus")
    expect(config.defaults.diff_opts.keep_terminal_focus).to_be_false()
  end)

  it("should apply and validate user configuration", function()
    local user_config = {
      terminal_cmd = "toggleterm",
      log_level = "debug",
      track_selection = false,
      models = {
        { name = "Test Model", value = "test-model" },
      },
    }

    local final_config = config.apply(user_config)
    expect(final_config).to_be_table()
    expect(final_config.terminal_cmd).to_be("toggleterm")
    expect(final_config.log_level).to_be("debug")
    expect(final_config.track_selection).to_be_false()
    expect(final_config.env).to_be_table() -- Should inherit default empty table
  end)

  it("should not load terminal module while applying configuration", function()
    package.loaded["claudinho.terminal"] = nil

    local final_config = config.apply({ log_level = "info" })

    expect(final_config.terminal).to_be_table()
    expect(final_config.terminal.provider).to_be_nil()
    expect(final_config.terminal.provider_opts).to_be_nil()
    expect(final_config.auto_start).to_be_nil()
    expect(package.loaded["claudinho.terminal"]).to_be_nil()
  end)

  it("should reject invalid port range", function()
    local invalid_config = {
      port_range = { min = -1, max = 65536 },
      log_level = "debug",
      track_selection = false,
    }

    local success, _ = pcall(function() -- Use _ for unused error variable
      config.validate(invalid_config)
    end)

    expect(success).to_be_false()
  end)

  it("should reject invalid log level", function()
    local invalid_config = {
      port_range = { min = 10000, max = 65535 },
      log_level = "invalid_level",
      track_selection = false,
    }

    local success, _ = pcall(function() -- Use _ for unused error variable
      config.validate(invalid_config)
    end)

    expect(success).to_be_false()
  end)

  it("should reject invalid models configuration", function()
    local invalid_config = {
      port_range = { min = 10000, max = 65535 },
      log_level = "debug",
      track_selection = false,
      visual_demotion_delay_ms = 50,
      diff_opts = {
        layout = "vertical",
        open_in_new_tab = false,
        keep_terminal_focus = false,
      },
      models = {}, -- Empty models array should be rejected
    }

    local success, _ = pcall(function()
      config.validate(invalid_config)
    end)

    expect(success).to_be_false()
  end)

  it("should reject models with invalid structure", function()
    local invalid_config = {
      port_range = { min = 10000, max = 65535 },
      log_level = "debug",
      track_selection = false,
      visual_demotion_delay_ms = 50,
      diff_opts = {
        layout = "vertical",
        open_in_new_tab = false,
        keep_terminal_focus = false,
      },
      models = {
        { name = "Test Model" }, -- Missing value field
      },
    }

    local success, _ = pcall(function()
      config.validate(invalid_config)
    end)

    expect(success).to_be_false()
  end)

  it("should merge user config with defaults", function()
    local user_config = {
      log_level = "debug",
    }

    local merged_config = config.apply(user_config)

    expect(merged_config.log_level).to_be("debug")
    expect(merged_config.port_range.min).to_be(config.defaults.port_range.min)
    expect(merged_config.track_selection).to_be(config.defaults.track_selection)
    expect(merged_config.models).to_be_table()
  end)

  it("should accept valid keep_terminal_focus configuration", function()
    local user_config = {
      port_range = { min = 10000, max = 65535 },
      log_level = "info",
      track_selection = true,
      visual_demotion_delay_ms = 50,
      connection_wait_delay = 200,
      connection_timeout = 10000,
      diff_opts = {
        layout = "vertical",
        open_in_new_tab = false,
        keep_terminal_focus = true,
      },
      env = {},
      models = {
        { name = "Test Model", value = "test" },
      },
    }

    local final_config = config.apply(user_config)
    expect(final_config.diff_opts.keep_terminal_focus).to_be_true()
  end)

  it("should reject invalid keep_terminal_focus configuration", function()
    local invalid_config = {
      port_range = { min = 10000, max = 65535 },
      log_level = "info",
      track_selection = true,
      visual_demotion_delay_ms = 50,
      connection_wait_delay = 200,
      connection_timeout = 10000,
      diff_opts = {
        layout = "vertical",
        open_in_new_tab = false,
        keep_terminal_focus = "invalid", -- Should be boolean
      },
      env = {},
      models = {
        { name = "Test Model", value = "test" },
      },
    }

    local success, _ = pcall(function()
      config.validate(invalid_config)
    end)

    expect(success).to_be_false()
  end)

  it("should accept valid auto_resize_terminal configuration", function()
    local user_config = {
      port_range = { min = 10000, max = 65535 },
      log_level = "info",
      track_selection = true,
      visual_demotion_delay_ms = 50,
      connection_wait_delay = 200,
      connection_timeout = 10000,
      diff_opts = {
        layout = "vertical",
        open_in_new_tab = false,
        keep_terminal_focus = false,
        auto_resize_terminal = false,
      },
      env = {},
      models = {
        { name = "Test Model", value = "test" },
      },
    }

    local final_config = config.apply(user_config)
    expect(final_config.diff_opts.auto_resize_terminal).to_be_false()
  end)

  it("should default auto_resize_terminal to true", function()
    local final_config = config.apply({ log_level = "info" })
    expect(final_config.diff_opts.auto_resize_terminal).to_be_true()
  end)

  it("should reject invalid auto_resize_terminal configuration", function()
    local invalid_config = {
      port_range = { min = 10000, max = 65535 },
      log_level = "info",
      track_selection = true,
      visual_demotion_delay_ms = 50,
      connection_wait_delay = 200,
      connection_timeout = 10000,
      diff_opts = {
        layout = "vertical",
        open_in_new_tab = false,
        keep_terminal_focus = false,
        auto_resize_terminal = "yes", -- Should be boolean
      },
      env = {},
      models = {
        { name = "Test Model", value = "test" },
      },
    }

    local success, _ = pcall(function()
      config.validate(invalid_config)
    end)

    expect(success).to_be_false()
  end)

  describe("suggestions_off", function()
    it("is true only for terminal.prompt_suggestions = false", function()
      assert.is_true(config.suggestions_off({ terminal = { prompt_suggestions = false } }))
      assert.is_false(config.suggestions_off({ terminal = { prompt_suggestions = true } }))
      assert.is_false(config.suggestions_off({ terminal = {} }))
      assert.is_false(config.suggestions_off({ terminal = "x" }))
      assert.is_false(config.suggestions_off({}))
      assert.is_false(config.suggestions_off(nil))
    end)
  end)

  describe("new keys (window, keymaps, notify)", function()
    local original_notify
    local notes

    before_each(function()
      original_notify = vim.notify
      notes = {}
      vim.notify = function(msg, level, opts)
        table.insert(notes, { msg = msg, level = level, opts = opts })
      end
    end)

    after_each(function()
      vim.notify = original_notify
    end)

    it("has the defaults and raises no error", function()
      local c = config.apply({})
      expect(c.window.layout).to_be("right")
      expect(c.window.right.width).to_be(0.40)
      expect(c.window.right.diff_width).to_be_nil()
      expect(c.window.left.width).to_be(0.40)
      expect(c.window.left.diff_width).to_be_nil()
      expect(c.window.bottom.height).to_be(0.30)
      expect(c.window.float.width).to_be(0.80)
      expect(c.window.float.height).to_be(0.80)
      expect(c.window.tab_title_max).to_be(24)
      expect(c.window.keep_outermost).to_be_true()
      expect(c.keymaps.preset).to_be_false()
      expect(c.notify).to_be_false()
      expect(#notes).to_be(0)
    end)

    it("has terminal.prompt_suggestions = true by default", function()
      expect(config.defaults.terminal.prompt_suggestions).to_be_true()
      local c = config.apply({})
      expect(c.terminal.prompt_suggestions).to_be_true()
      expect(#notes).to_be(0)
    end)

    it("accepts terminal.prompt_suggestions = false and keeps the other terminal keys as they come", function()
      local c =
        config.apply({ terminal = { prompt_suggestions = false, auto_insert = false, fix_streamed_paste = true } })
      expect(c.terminal.prompt_suggestions).to_be_false()
      expect(c.terminal.auto_insert).to_be_false()
      expect(c.terminal.fix_streamed_paste).to_be_true()
      expect(#notes).to_be(0)
      expect(config.apply({ terminal = { auto_insert = true } }).terminal.auto_insert).to_be_true()
    end)

    for _, case in ipairs({
      { value = "no", shown = '"no"' },
      { value = 0, shown = "0" },
      { value = {}, shown = "a table" },
    }) do
      it("falls back to true on terminal.prompt_suggestions = " .. case.shown .. ", with the exact error", function()
        local c = config.apply({ terminal = { prompt_suggestions = case.value } })
        expect(#notes).to_be(1)
        -- A table is shown the way `tostring` shows it.
        local shown = type(case.value) == "table" and tostring(case.value) or case.shown
        expect(notes[1].msg).to_be(
          "[Claudinho] terminal.prompt_suggestions = " .. shown .. " is not valid; using true."
        )
        expect(notes[1].level).to_be(vim.log.levels.ERROR)
        expect(c.terminal.prompt_suggestions).to_be_true()
      end)
    end

    it("has statusline.chain_user = true by default", function()
      expect(config.defaults.statusline.chain_user).to_be_true()
      expect(config.apply({}).statusline.chain_user).to_be_true()
      expect(config.apply({ statusline = { chain_user = false } }).statusline.chain_user).to_be_false()
      expect(#notes).to_be(0)
    end)

    it("falls back to true on an invalid statusline.chain_user, with the exact error", function()
      local c = config.apply({ statusline = { chain_user = "no" } })
      expect(#notes).to_be(1)
      expect(notes[1].msg).to_be('[Claudinho] statusline.chain_user = "no" is not valid; using true.')
      expect(notes[1].level).to_be(vim.log.levels.ERROR)
      expect(c.statusline.chain_user).to_be_true()
    end)

    it("adds no new error for a terminal that is not a table", function()
      local ok, err = pcall(config.apply, { terminal = "x" })
      expect(ok).to_be_false()
      expect(tostring(err)).to_match("terminal must be a table")
      expect(#notes).to_be(0)
    end)

    it("keeps valid user values", function()
      local c = config.apply({
        window = { layout = "float", right = { width = 0.5, diff_width = 0.6 }, tab_title_max = 10 },
        keymaps = { preset = true },
        notify = true,
      })
      expect(c.window.layout).to_be("float")
      expect(c.window.right.width).to_be(0.5)
      expect(c.window.right.diff_width).to_be(0.6)
      expect(c.window.bottom.height).to_be(0.30)
      expect(c.window.tab_title_max).to_be(10)
      expect(c.keymaps.preset).to_be_true()
      expect(c.notify).to_be_true()
      expect(#notes).to_be(0)
    end)

    it("keeps a width of 0.30 set by the user", function()
      local c = config.apply({ window = { right = { width = 0.30 }, left = { width = 0.30 } } })
      expect(c.window.right.width).to_be(0.30)
      expect(c.window.left.width).to_be(0.30)
      expect(#notes).to_be(0)
    end)

    it("accepts the left layout with its own sizes and leaves window.right alone", function()
      local c = config.apply({ window = { layout = "left", left = { width = 0.4, diff_width = 0.2 } } })
      expect(c.window.layout).to_be("left")
      expect(c.window.left.width).to_be(0.4)
      expect(c.window.left.diff_width).to_be(0.2)
      expect(c.window.right.width).to_be(0.40)
      expect(c.window.right.diff_width).to_be_nil()
      expect(#notes).to_be(0)
    end)

    for _, layout in ipairs({ "right", "left" }) do
      for _, case in ipairs({
        { key = "width", value = 0, msg = "[Claudinho] window.left.width = 0 is not valid; using 0.4." },
        { key = "width", value = 1, msg = "[Claudinho] window.left.width = 1 is not valid; using 0.4." },
        { key = "width", value = -0.2, msg = "[Claudinho] window.left.width = -0.2 is not valid; using 0.4." },
        { key = "width", value = "x", msg = '[Claudinho] window.left.width = "x" is not valid; using 0.4.' },
        { key = "diff_width", value = 0, msg = "[Claudinho] window.left.diff_width = 0 is not valid; using nil." },
        { key = "diff_width", value = 1.5, msg = "[Claudinho] window.left.diff_width = 1.5 is not valid; using nil." },
        { key = "diff_width", value = "x", msg = '[Claudinho] window.left.diff_width = "x" is not valid; using nil.' },
      }) do
        local title = ("window.left.%s = %s falls back with the exact error under layout %s"):format(
          case.key,
          tostring(case.value),
          layout
        )
        it(title, function()
          local c = config.apply({ window = { layout = layout, left = { [case.key] = case.value } } })
          expect(#notes).to_be(1)
          expect(notes[1].msg).to_be(case.msg)
          expect(notes[1].level).to_be(vim.log.levels.ERROR)
          expect(c.window.left.width).to_be(0.40)
          expect(c.window.left.diff_width).to_be_nil()
          expect(c.window.right.width).to_be(0.40)
          expect(c.window.right.diff_width).to_be_nil()
        end)
      end
    end

    it("accepts window.keep_outermost = false", function()
      local c = config.apply({ window = { keep_outermost = false } })
      expect(c.window.keep_outermost).to_be_false()
      expect(#notes).to_be(0)
    end)

    for _, bad in ipairs({ "no", 1 }) do
      it("falls back to true on window.keep_outermost = " .. tostring(bad) .. ", with the exact error", function()
        local c = config.apply({ window = { keep_outermost = bad } })
        expect(c.window.keep_outermost).to_be_true()
        expect(#notes).to_be(1)
        local shown = type(bad) == "string" and '"' .. bad .. '"' or tostring(bad)
        expect(notes[1].msg).to_be("[Claudinho] window.keep_outermost = " .. shown .. " is not valid; using true.")
        expect(notes[1].level).to_be(vim.log.levels.ERROR)
      end)
    end

    it("falls back to true on a table window.keep_outermost, with the error", function()
      local bad = {}
      local c = config.apply({ window = { keep_outermost = bad } })
      expect(c.window.keep_outermost).to_be_true()
      expect(#notes).to_be(1)
      expect(notes[1].msg).to_be(
        "[Claudinho] window.keep_outermost = " .. tostring(bad) .. " is not valid; using true."
      )
    end)

    it("replaces a window.left that is not a table, with the exact error", function()
      local c = config.apply({ window = { left = "x" } })
      expect(#notes).to_be(1)
      expect(notes[1].msg).to_be('[Claudinho] window.left = "x" is not valid; using the default window.left.')
      expect(c.window.left.width).to_be(0.40)
    end)

    it("falls back to right on an invalid layout, with the exact error", function()
      local c = config.apply({ window = { layout = "sidebar" } })
      expect(c.window.layout).to_be("right")
      expect(#notes).to_be(1)
      expect(notes[1].msg).to_be(
        '[Claudinho] window.layout = "sidebar" is not valid; using "right". Valid layouts: right, left, bottom, float, tab.'
      )
      expect(notes[1].level).to_be(vim.log.levels.ERROR)
      expect(notes[1].opts.title).to_be("Claudinho")
    end)

    local invalid = {
      {
        user = { window = { right = { width = 1.5 } } },
        msg = "[Claudinho] window.right.width = 1.5 is not valid; using 0.4.",
      },
      {
        user = { window = { right = { width = "wide" } } },
        msg = '[Claudinho] window.right.width = "wide" is not valid; using 0.4.',
      },
      {
        user = { window = { right = { diff_width = 0 } } },
        msg = "[Claudinho] window.right.diff_width = 0 is not valid; using nil.",
      },
      {
        user = { window = { bottom = { height = 1 } } },
        msg = "[Claudinho] window.bottom.height = 1 is not valid; using 0.3.",
      },
      {
        user = { window = { float = { width = -0.1 } } },
        msg = "[Claudinho] window.float.width = -0.1 is not valid; using 0.8.",
      },
      {
        user = { window = { float = { height = true } } },
        msg = "[Claudinho] window.float.height = true is not valid; using 0.8.",
      },
      {
        user = { window = { tab_title_max = 0 } },
        msg = "[Claudinho] window.tab_title_max = 0 is not valid; using 24.",
      },
      {
        user = { window = { tab_title_max = 2.5 } },
        msg = "[Claudinho] window.tab_title_max = 2.5 is not valid; using 24.",
      },
      {
        user = { keymaps = { preset = "yes" } },
        msg = '[Claudinho] keymaps.preset = "yes" is not valid; using false.',
      },
      { user = { notify = 1 }, msg = "[Claudinho] notify = 1 is not valid; using false." },
    }

    for i, case in ipairs(invalid) do
      it("falls back to the default with the exact error: case " .. i, function()
        local c = config.apply(case.user)
        expect(#notes).to_be(1)
        expect(notes[1].msg).to_be(case.msg)
        expect(notes[1].level).to_be(vim.log.levels.ERROR)
        expect(c.notify).to_be_false()
        expect(c.window.right.width).to_be(0.40)
        expect(c.window.bottom.height).to_be(0.30)
        expect(c.window.float.width).to_be(0.80)
        expect(c.window.float.height).to_be(0.80)
        expect(c.window.tab_title_max).to_be(24)
        expect(c.window.right.diff_width).to_be_nil()
        expect(c.keymaps.preset).to_be_false()
      end)
    end

    it("replaces a non-table window and keeps the rest of the config", function()
      local c = config.apply({ window = "x", log_level = "debug" })
      expect(c.window.layout).to_be("right")
      expect(c.log_level).to_be("debug")
      expect(#notes).to_be(1)
    end)
  end)

  teardown()
end)
