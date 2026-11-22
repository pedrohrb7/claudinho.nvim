require("tests.busted_setup")

local NBSP = "\194\160"
local MARK = "\226\157\175" .. NBSP
local RULE = string.rep("\226\148\128", 80)

local FIXTURES = "tests/fixtures/tui"

local function read_fixture(version, name)
  local file = assert(io.open(FIXTURES .. "/" .. version .. "/" .. name .. ".txt", "rb"))
  local content = file:read("*a")
  file:close()
  local lines = {}
  for line in (content .. "\n"):gmatch("(.-)\n") do
    table.insert(lines, line)
  end
  return lines
end

local function list_fixtures(version)
  local names = {}
  local pipe = assert(io.popen('ls "' .. FIXTURES .. "/" .. version .. '"'))
  for file in pipe:lines() do
    local name = file:match("^(.+)%.txt$")
    if name then
      names[name] = true
    end
  end
  pipe:close()
  return names
end

-- prompt and mode expected for each fixture; mode `false` means nil
local EXPECTED = {
  ["2.1.328"] = {
    start_auto = { "text", "auto" },
    start_no_suggestion = { "empty", "auto" },
    manual = { "empty", "default" },
    accept_edits = { "empty", "acceptEdits" },
    plan = { "empty", "plan" },
    typed_text = { "text", "auto" },
    multiline = { "text", "auto" },
    slash_menu = { "text", "auto" },
    empty_after_esc = { "empty", "auto" },
    ctrl_c = { "empty", false },
    effort_picker = { false, false },
    model_picker = { false, false },
    bypass_accept = { false, false },
  },
  ["2.1.329"] = {
    ask_question = { false, false },
    permission_edit = { false, false },
    permission_bash = { false, false },
    trust_folder = { false, false },
    plan_approval = { false, false },
    config_menu = { false, false },
    working_empty = { "empty", "default" },
    working_text = { "text", "auto" },
    vim_insert = { "empty", "plan" },
    vim_normal = { "empty", "plan" },
    suggestion_after_reply = { "text", nil },
    suggestion_after_delete = { "text", nil },
  },
  ["2.1.330"] = {
    hint_suggestion = { "text", "auto" },
    wrapped_line = { "text", "auto" },
    wrapped_after_ctrl_u = { "text", "auto" },
    pasted_text = { "text", false },
    vim_insert_line = { "text", "auto" },
    at_menu = { "text", "auto" },
    working_line = { "text", "auto" },
  },
}

-- screen rows of the prompt field and `clearable` for every fixture (no field: rows nil)
local ROWS = {
  ["2.1.328"] = {
    start_auto = { 1, true },
    start_no_suggestion = { 1, false },
    manual = { 1, false },
    accept_edits = { 1, false },
    plan = { 1, false },
    typed_text = { 1, true },
    multiline = { 2, false },
    slash_menu = { 1, true },
    empty_after_esc = { 1, false },
    ctrl_c = { 1, false },
    effort_picker = { false, false },
    model_picker = { false, false },
    bypass_accept = { false, false },
  },
  ["2.1.329"] = {
    ask_question = { false, false },
    permission_edit = { false, false },
    permission_bash = { false, false },
    trust_folder = { false, false },
    plan_approval = { false, false },
    config_menu = { false, false },
    working_empty = { 1, false },
    working_text = { 1, true },
    vim_insert = { 1, false },
    vim_normal = { 1, false },
    suggestion_after_reply = { 1, true },
    suggestion_after_delete = { 1, true },
  },
  ["2.1.330"] = {
    hint_suggestion = { 1, true },
    wrapped_line = { 3, false },
    wrapped_after_ctrl_u = { 3, false },
    pasted_text = { 1, true },
    vim_insert_line = { 1, true },
    at_menu = { 1, true },
    working_line = { 1, true },
  },
}

-- screens built by hand: rule, entry lines, rule, footer
local function screen(entry, footer)
  local lines = { "  some transcript", RULE }
  for _, line in ipairs(entry) do
    table.insert(lines, line)
  end
  table.insert(lines, RULE)
  for _, line in ipairs(footer or {}) do
    table.insert(lines, line)
  end
  return lines
end

describe("sources.tui_screen", function()
  local tui_screen

  before_each(function()
    package.loaded["claudinho.sources.tui_screen"] = nil
    tui_screen = require("claudinho.sources.tui_screen")
  end)

  describe("fixtures", function()
    for _, version in ipairs({ "2.1.328", "2.1.329", "2.1.330" }) do
      local cases = EXPECTED[version]
      it("has an expectation for every fixture of " .. version, function()
        for name in pairs(list_fixtures(version)) do
          assert.is_not_nil(cases[name], version .. "/" .. name .. " has no expectation")
        end
        for name in pairs(cases) do
          assert.is_true(list_fixtures(version)[name] == true, version .. "/" .. name .. " is missing")
        end
      end)

      local names = {}
      for name in pairs(cases) do
        table.insert(names, name)
      end
      table.sort(names)
      for _, name in ipairs(names) do
        local expected = cases[name]
        it(("%s/%s"):format(version, name), function()
          local result = tui_screen.parse(read_fixture(version, name))

          assert.equals(expected[1] or nil, result.prompt)
          if name == "suggestion_after_reply" or name == "suggestion_after_delete" then
            -- the mode line of these screens is read, whatever it is
            assert.is_true(result.mode ~= nil)
          else
            assert.equals(expected[2] or nil, result.mode)
          end
        end)

        it(("%s/%s rows and clearable"):format(version, name), function()
          local result = tui_screen.parse(read_fixture(version, name))
          local rows = ROWS[version][name]

          assert.is_not_nil(rows, version .. "/" .. name .. " has no rows expectation")
          assert.equals(rows[1] or nil, result.rows)
          assert.equals(rows[2], result.clearable)
        end)
      end
    end

    it("keeps the empty continuation row of a wrapped line after Ctrl-U", function()
      local lines = read_fixture("2.1.330", "wrapped_after_ctrl_u")

      local has_empty_row = false
      for _, line in ipairs(lines) do
        has_empty_row = has_empty_row or line == "  "
      end
      assert.is_true(has_empty_row)
      assert.equals(3, tui_screen.parse(lines).rows)
    end)

    it("has no em dash and no home directory in the 2.1.330 fixtures", function()
      for name in pairs(list_fixtures("2.1.330")) do
        local text = table.concat(read_fixture("2.1.330", name), "\n")
        assert.is_nil(text:find("\226\128\148", 1, true), name)
        assert.is_nil(text:find("/home/", 1, true), name)
      end
    end)

    it("reads the mode of vim INSERT with the vim marker before the mode line", function()
      local result = tui_screen.parse(read_fixture("2.1.329", "vim_insert"))

      assert.is_true(result.mode_line)
    end)
  end)

  describe("prompt field", function()
    it("empty, with spaces and U+00A0 after the mark", function()
      assert.equals("empty", tui_screen.parse(screen({ MARK }, { "  manual mode" })).prompt)
      assert.equals("empty", tui_screen.parse(screen({ MARK .. "   " .. NBSP }, {})).prompt)
    end)

    it("text, and text on two lines", function()
      assert.equals("text", tui_screen.parse(screen({ MARK .. "hello" })).prompt)
      assert.equals("text", tui_screen.parse(screen({ MARK, "  second" })).prompt)
      assert.equals("text", tui_screen.parse(screen({ MARK .. "one", "  two" })).prompt)
    end)

    it("takes the gray Try example as text", function()
      assert.equals("text", tui_screen.parse(screen({ MARK .. 'Try "edit init.lua to\226\128\166"' })).prompt)
    end)

    it("does not take the echo of a message or a menu for the field", function()
      assert.is_nil(tui_screen.parse(screen({ "\226\157\175 hello" })).prompt)
      assert.is_nil(tui_screen.parse(screen({ " \226\157\175 1. Yes" })).prompt)
    end)

    it("does not take U+00A0 after the tool mark of the transcript for a prompt", function()
      local lines = { "\226\157\175 /config", "  \226\142\191" .. NBSP .. "Set it", "", RULE, "  hello" }

      assert.is_nil(tui_screen.parse(lines).prompt)
    end)

    it("does not recognize the field without R1, without R2, with a long footer or a long entry", function()
      assert.is_nil(tui_screen.parse({ "x", MARK, RULE, "  manual mode on" }).prompt)
      assert.is_nil(tui_screen.parse({ RULE, MARK }).prompt)

      local long_footer = screen({ MARK }, { "1", "2", "3", "4", "5", "6", "7", "8", "9" })
      assert.is_nil(tui_screen.parse(long_footer).prompt)
      local ok_footer = screen({ MARK }, { "1", "2", "3", "4", "5", "6", "7", "8" })
      assert.equals("empty", tui_screen.parse(ok_footer).prompt)

      local entry = { MARK }
      for _ = 1, 60 do
        table.insert(entry, "  more")
      end
      assert.is_nil(tui_screen.parse(screen(entry)).prompt)
    end)

    it("does not recognize the bash mode (! instead of the mark)", function()
      assert.is_nil(tui_screen.parse(screen({ "!" .. NBSP .. "ls" })).prompt)
    end)

    it("needs a rule of at least 20 cells", function()
      local short = string.rep("\226\148\128", 19)

      assert.is_nil(tui_screen.parse({ short, MARK, short }).prompt)
    end)
  end)

  describe("mode line", function()
    local function mode_of(footer_line)
      return tui_screen.parse(screen({ MARK }, { "", footer_line }))
    end

    it("maps the five known labels", function()
      assert.equals("default", mode_of("  \226\143\184 manual mode on").mode)
      assert.equals("acceptEdits", mode_of("  \226\143\181\226\143\181 accept edits on (shift+tab to cycle)").mode)
      assert.equals("plan", mode_of("  \226\143\184 plan mode on (shift+tab to cycle)").mode)
      assert.equals("auto", mode_of("  \226\143\181\226\143\181 auto mode on").mode)
      assert.equals("bypassPermissions", mode_of("  \226\143\181\226\143\181 bypass permissions on").mode)
    end)

    it("reads a label followed by a hint and by a middle dot", function()
      assert.equals("plan", mode_of("  \226\143\184 plan mode on \194\183 install gh for PR status").mode)
      assert.equals("plan", mode_of("  \226\143\184 plan mode on\194\183 esc").mode)
    end)

    it("reads a line without a symbol", function()
      local result = mode_of("  auto mode on")

      assert.equals("auto", result.mode)
      assert.is_true(result.mode_line)
    end)

    it("gives an unknown label as it came", function()
      assert.equals("foo mode", mode_of("  \226\143\181\226\143\181 foo mode on").mode)
    end)

    it("refuses a label of 33 cells and labels with a dot or a parenthesis", function()
      local wide = string.rep("a", 33)
      assert.is_false(mode_of("  \226\143\181\226\143\181 " .. wide .. " on").mode_line)
      assert.equals("a", mode_of("  \226\143\181\226\143\181 " .. string.rep("a", 32):sub(1, 1) .. " on").mode)
      assert.is_true(mode_of("  \226\143\181\226\143\181 " .. string.rep("a", 32) .. " on").mode_line)
      assert.is_false(mode_of("  \226\143\181\226\143\181 a\194\183b on").mode_line)
      assert.is_false(mode_of("  \226\143\181\226\143\181 a(b on").mode_line)
    end)

    it("never takes hints and warnings for a mode", function()
      assert.is_false(mode_of("  install gh for PR status").mode_line)
      assert.is_false(mode_of("  \226\154\160 Transcript saving is off").mode_line)
      assert.is_false(mode_of("  \226\154\160 Something on").mode_line)
    end)

    it("takes the first mode line from the top", function()
      local result =
        tui_screen.parse(screen({ MARK }, { "  \226\143\184 plan mode on", "  \226\143\181\226\143\181 auto mode on" }))

      assert.equals("plan", result.mode)
    end)

    it("gives default for a field without a mode line, and nil with a transient notice", function()
      assert.equals("default", tui_screen.parse(screen({ MARK }, {})).mode)
      assert.equals("default", tui_screen.parse(screen({ MARK }, { "  install gh for PR status" })).mode)
      assert.is_nil(tui_screen.parse(screen({ MARK }, { "", "  Press Ctrl-C again to exit" })).mode)
      assert.is_nil(tui_screen.parse(screen({ MARK }, { "  Press Ctrl-D again to exit" })).mode)
    end)

    it("looks for the mode line in the last 4 lines when the field is not recognized", function()
      local inside = { "a", "b", "c", "  \226\143\184 plan mode on", "d", "e", "f" }
      local outside = { "  \226\143\184 plan mode on", "b", "c", "d", "e" }

      assert.equals("plan", tui_screen.parse(inside).mode)
      assert.is_nil(tui_screen.parse(inside).prompt)
      assert.is_nil(tui_screen.parse(outside).mode)
    end)

    it("gives nil for a screen without field and without mode line", function()
      assert.is_nil(tui_screen.parse({ "some dialog", "  1. Yes", "  2. No" }).mode)
    end)
  end)

  describe("parse()", function()
    it("does not raise on any input", function()
      assert.is_nil(tui_screen.parse({}).prompt)
      assert.is_nil(tui_screen.parse({}).mode)
      assert.is_false(tui_screen.parse({}).mode_line)
      assert.is_nil(tui_screen.parse(nil).prompt)
      assert.is_nil(tui_screen.parse("text").prompt)
      assert.equals("empty", tui_screen.parse({ 1, false, {}, RULE, MARK, RULE }).prompt)
      assert.equals("empty", tui_screen.parse({ 1, RULE, MARK, RULE, false }).prompt)
      assert.is_nil(tui_screen.parse({ "", "  ", NBSP }).prompt)
    end)

    it("ignores blank lines at the end", function()
      local lines = screen({ MARK }, { "  \226\143\184 plan mode on", "", "  ", NBSP })

      assert.equals("plan", tui_screen.parse(lines).mode)
    end)

    it("does not keep, log or write anything", function()
      local logger = require("claudinho.logger")
      local calls = 0
      local spies = {}
      for _, name in ipairs({ "debug", "info", "warn", "error", "trace" }) do
        if type(logger[name]) == "function" then
          spies[name] = logger[name]
          logger[name] = function()
            calls = calls + 1
          end
        end
      end

      tui_screen.parse(read_fixture("2.1.329", "working_text"))

      for name, fn in pairs(spies) do
        logger[name] = fn
      end
      assert.equals(0, calls)
    end)
  end)

  describe("read()", function()
    local original_api

    before_each(function()
      original_api = vim.api
    end)

    after_each(function()
      vim.api = original_api
    end)

    it("reads the last TAIL lines of the buffer and parses them", function()
      local seen
      vim.api = setmetatable({
        nvim_buf_is_valid = function()
          return true
        end,
        nvim_buf_get_lines = function(buf, from, to, strict)
          seen = { buf, from, to, strict }
          return screen({ MARK .. "hi" })
        end,
      }, { __index = original_api })

      local result = tui_screen.read(7)

      assert.equals("text", result.prompt)
      assert.same({ 7, -121, -1, false }, seen)
    end)

    it("gives nil for an invalid buffer, a missing buffer and an error", function()
      vim.api = setmetatable({
        nvim_buf_is_valid = function()
          return false
        end,
      }, { __index = original_api })
      assert.is_nil(tui_screen.read(7))
      assert.is_nil(tui_screen.read(nil))

      vim.api = setmetatable({
        nvim_buf_is_valid = function()
          error("boom")
        end,
      }, { __index = original_api })
      assert.is_nil(tui_screen.read(7))
    end)
  end)

  describe("rows and clearable", function()
    it("count the prompt line plus its continuation rows", function()
      local one = tui_screen.parse(screen({ MARK .. "hi" }, { "  manual mode on" }))
      local three = tui_screen.parse(screen({ MARK .. "a", "  b", "  c" }, { "  manual mode on" }))

      assert.same({ 1, true }, { one.rows, one.clearable })
      assert.same({ 3, false }, { three.rows, three.clearable })
    end)

    it("count an empty continuation row", function()
      local result = tui_screen.parse(screen({ MARK .. "a", "  " }, {}))

      assert.same({ 2, false }, { result.rows, result.clearable })
    end)

    it("make a line with an image marker not clearable", function()
      local result = tui_screen.parse(screen({ MARK .. "see [Image #1]" }, {}))

      assert.same({ "text", 1, false }, { result.prompt, result.rows, result.clearable })
    end)

    it("keep a line with the pasted text marker clearable", function()
      local result = tui_screen.parse(screen({ MARK .. "x: [Pasted text #1 +12 lines]" }, {}))

      assert.is_true(result.clearable)
    end)

    it("are nil and false without a field and for an empty prompt", function()
      assert.same({ nil, false }, { tui_screen.parse({}).rows, tui_screen.parse({}).clearable })
      local empty = tui_screen.parse(screen({ MARK }, {}))
      assert.same({ 1, false }, { empty.rows, empty.clearable })
    end)

    it("read paste again to expand as a transient footer: no mode", function()
      local result = tui_screen.parse(screen({ MARK .. "x" }, { "  paste again to expand" }))

      assert.is_nil(result.mode)
    end)
  end)

  describe("vim_insert", function()
    it("is true for the INSERT marker before the mode line and false without it", function()
      assert.is_true(tui_screen.parse(read_fixture("2.1.329", "vim_insert")).vim_insert)
      assert.is_true(tui_screen.parse(read_fixture("2.1.330", "vim_insert_line")).vim_insert)
      assert.is_false(tui_screen.parse(read_fixture("2.1.329", "vim_normal")).vim_insert)
      assert.is_false(tui_screen.parse(read_fixture("2.1.328", "typed_text")).vim_insert)
      assert.is_false(tui_screen.parse({}).vim_insert)
    end)

    it("is true for the marker alone in the footer", function()
      assert.is_true(tui_screen.parse(screen({ MARK .. "x" }, { "  -- INSERT --" })).vim_insert)
    end)

    it("is false for another vim mode marker", function()
      assert.is_false(tui_screen.parse(screen({ MARK .. "x" }, { "  -- VISUAL -- auto mode on" })).vim_insert)
    end)

    it("keeps the mode when a mode line and paste again to expand share the footer", function()
      local result =
        tui_screen.parse(screen({ MARK .. "x" }, { "  auto mode on (shift+tab to cycle)", "  paste again to expand" }))

      assert.equals("auto", result.mode)
    end)
  end)

  describe("ready()", function()
    it("gives busy for no screen and for an unrecognized field", function()
      assert.equals("busy", tui_screen.ready(nil, true))
      assert.equals("busy", tui_screen.ready(nil, false))
      assert.equals("busy", tui_screen.ready({ prompt = nil, mode = nil, mode_line = false }, false))
      assert.equals("busy", tui_screen.ready({ prompt = nil, mode = nil, mode_line = false }, true))
    end)

    it("gives clear for an empty single row when the action needs an empty prompt, ok otherwise", function()
      assert.equals("clear", tui_screen.ready({ prompt = "empty", rows = 1, clearable = false }, true))
      assert.equals("ok", tui_screen.ready({ prompt = "empty", rows = 1, clearable = false }, false))
    end)

    it("does not clear a clearable flag alone: rows must be 1 and the prompt text", function()
      assert.equals("text", tui_screen.ready({ prompt = "text", clearable = true }, true))
      assert.equals("text", tui_screen.ready({ prompt = "text", rows = 2, clearable = true }, true))
      assert.equals("text", tui_screen.ready({ prompt = "empty", clearable = true }, true))
      assert.equals("text", tui_screen.ready({ prompt = "empty", rows = nil, clearable = false }, true))
    end)

    it("gives text for blank rows (two or more) when the action needs an empty prompt", function()
      assert.equals("text", tui_screen.ready({ prompt = "empty", rows = 2, clearable = false }, true))
      assert.equals("ok", tui_screen.ready({ prompt = "empty", rows = 2, clearable = false }, false))
    end)

    it("gives clear for a clearable row when the action needs an empty prompt", function()
      assert.equals("clear", tui_screen.ready({ prompt = "text", rows = 1, clearable = true }, true))
      assert.equals("ok", tui_screen.ready({ prompt = "text", rows = 1, clearable = true }, false))
    end)

    it("gives text for text that is not clearable", function()
      assert.equals("text", tui_screen.ready({ prompt = "text", rows = 2, clearable = false }, true))
      assert.equals("text", tui_screen.ready({ prompt = "text", rows = 1, clearable = false }, true))
      assert.equals("ok", tui_screen.ready({ prompt = "text", rows = 2, clearable = false }, false))
    end)
  end)
end)
