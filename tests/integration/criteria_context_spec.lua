-- Success criteria of the context item of the status line (contexto-no-status plan): the real plugin, a TUI stub as the
-- Claude command (tests/bin/claude_tui.lua) and the status line POSTs of Claude, the fixtures of
-- tests/fixtures/claude/statusline_context_*.json sent through the tab's own server with the real JSON decoder.
--   * the right side is `ctx 84k/200k (42%) · 5h ... · 7d ...` and the left side does not change, within a second;
--   * the context is per tab, the usage is the account's: switching tabs changes `/200k` to `/1M` in the same redraw;
--   * a POST to a tab in the background changes nothing in the active one, and the value is there when it is activated;
--   * `compact` shows the size alone, `{}` takes the item out, `null` and a POST without `context_window` keep it;
--   * a new tab has no item; an ended tab keeps its last one, with its color; `tab-close` and `new` start with none;
--   * the item takes the warning and error groups from 80% and 95%, and the separator takes none;
--   * a narrow window cuts the right side in the six steps of the plan, and the left side is never cut, with
--     `laststatus=2` and with `laststatus=3` and the focus in the Claude window.
-- Under busted's mock vim it is pending; scripts/run_integration_tests_individually.sh runs it in Neovim.
if vim == nil or vim.fn.has("nvim") ~= 1 or (vim.uv or vim.loop) == nil or vim.wait == nil or vim.system == nil then
  describe("criteria: context in the status line", function()
    pending("needs a real Neovim")
  end)
  return
end

describe("criteria: context in the status line", function()
  local criteria = require("tests.helpers.criteria")
  local http_post = require("tests.helpers.http_post")
  local tui_stub = require("tests.helpers.tui_stub")

  local uv = vim.uv or vim.loop

  local OPUS = { id = "claude-opus-5-5", display_name = "Opus 5.5" }
  local WARN, ERROR = "ClaudinhoUsageWarn", "ClaudinhoUsageError"
  local FULL = "ctx 84k/200k (42%)"

  local saved = {}
  local ctx, dir, replies

  ---@param name string Fixture name without the `statusline_context_` prefix
  ---@return string raw The file as it is
  local function raw_fixture(name)
    local path = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h") .. "/fixtures/claude/"
    local file = assert(io.open(path .. "statusline_context_" .. name .. ".json", "r"))
    local text = file:read("*a")
    file:close()
    return text
  end

  ---The usage the account has: both windows in the future (the ones of the fixtures are long past).
  ---@return table limits, integer five_reset, integer seven_reset
  local function limits()
    local now = math.floor(os.time())
    local five, seven = now + 3600, now + 3 * 86400
    return {
      five_hour = { used_percentage = 23.5, resets_at = five },
      seven_day = { used_percentage = 41.2, resets_at = seven },
    },
      five,
      seven
  end

  ---A fixture decoded, with fields replaced (`vim.NIL` makes one `null`).
  ---@param name string
  ---@param extra table|nil
  ---@return table body
  local function fixture(name, extra)
    local body = vim.json.decode(raw_fixture(name))
    for key, value in pairs(extra or {}) do
      body[key] = value
    end
    return body
  end

  ---A context_window with the 200k size.
  ---@param tokens integer
  ---@param percent number
  ---@return table
  local function window_of(tokens, percent)
    return { total_input_tokens = tokens, context_window_size = 200000, used_percentage = percent }
  end

  ---Start the plugin with the TUI stub as the Claude command.
  local function start()
    dir = tui_stub.new_dir()
    ctx = criteria.start({
      terminal_cmd = tui_stub.cmd(),
      -- The stub draws 80 columns: a wider window keeps the rules in one line.
      window = { layout = "right", right = { width = 0.8 } },
      env = { CLAUDINHO_TUI_DIR = dir },
    })
  end

  ---@return ClaudinhoSession
  local function new_tab()
    return assert(ctx.sessions.new())
  end

  ---POST to the status line route of a tab, as its relay does.
  ---@param tab ClaudinhoSession
  ---@param data table|string
  local function post(tab, data)
    local text = type(data) == "string" and data or vim.json.encode(data)
    local result = http_post.post(tab.lock_port, "/claudinho/statusline", text, { ["X-Claudinho-Token"] = tab.token })
    assert.equals(204, result.status)
  end

  ---@param test fun(): boolean
  ---@return boolean
  local function wait_for(test)
    return vim.wait(1000, test, 5)
  end

  ---@return string text, table highlights The status line the active tab draws, with its highlight spans
  local function render()
    local win = require("claudinho.ui.window").win()
    vim.g.statusline_winid = win
    local out = vim.api.nvim_eval_statusline(
      require("claudinho.ui.status").render(),
      { winid = win, maxwidth = 500, highlights = true }
    )
    return out.str, out.highlights
  end

  ---@return string text
  local function status_text()
    return (render())
  end

  ---Group of the byte at a 1-based position of the rendered text.
  ---@param highlights table
  ---@param byte integer
  ---@return string|nil group
  local function group_at(highlights, byte)
    local group
    for _, hl in ipairs(highlights) do
      if hl.start <= byte - 1 then
        group = hl.group
      end
    end
    return group
  end

  ---Wait until the active tab shows a text.
  ---@param text string
  local function wait_text(text)
    assert.is_true(
      wait_for(function()
        return status_text():find(text, 1, true) ~= nil
      end),
      ("the status line never showed %q: %s"):format(text, status_text())
    )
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

  describe("the right side", function()
    it("shows the context before the usage within a second, and the left side does not change", function()
      start()
      local tab = new_tab()
      local usage, five_reset, seven_reset = limits()
      local status = require("claudinho.ui.status")
      post(tab, fixture("200k", { model = OPUS, rate_limits = usage, context_window = vim.NIL }))
      wait_text("5h 24%")
      local before = status_text()
      local left = status.text(tab.data)
      assert.equals("Opus 5.5 · high", left:sub(1, #"Opus 5.5 · high"))
      assert.equals(1, before:find(left, 1, true), before)
      assert.is_nil(before:find("ctx", 1, true), before)

      local started = uv.hrtime() / 1e6
      post(tab, fixture("200k", { model = OPUS, rate_limits = usage }))
      wait_text(FULL)
      assert.is_true(uv.hrtime() / 1e6 - started < 1000)

      local now = os.time()
      local right = ("%s · 5h 24%% (%s) · 7d 41%% (%s)"):format(
        FULL,
        status.format_reset(five_reset, now),
        status.format_reset(seven_reset, now)
      )
      local after = status_text()
      assert.truthy(after:find(right, 1, true), after)
      assert.equals(1, after:find(left, 1, true), after)
      assert.same({}, replies)
    end)

    it("is per tab, and the usage is the account's", function()
      start()
      local first, second = new_tab(), new_tab()
      local usage = limits()
      post(first, fixture("200k", { rate_limits = usage }))
      post(second, fixture("1m", { rate_limits = usage }))
      assert.is_true(wait_for(function()
        return first.data.context ~= nil and second.data.context ~= nil
      end))

      vim.cmd("Claudinho tab " .. second.number)
      local text = status_text()
      assert.truthy(text:find("ctx 612k/1M (61%)", 1, true), text)
      assert.truthy(text:find("5h 24%", 1, true), text)

      vim.cmd("Claudinho tab " .. first.number)
      text = status_text()
      assert.truthy(text:find(FULL, 1, true), text)
      assert.is_nil(text:find("1M", 1, true), text)
      assert.truthy(text:find("5h 24%", 1, true), text)
    end)

    it("is not changed by a POST to a tab in the background, and is there when the tab is activated", function()
      start()
      local first, second = new_tab(), new_tab()
      vim.cmd("Claudinho tab " .. second.number)
      assert.is_true(ctx.sessions.active() == second)
      local before = status_text()

      post(first, fixture("200k"))
      assert.is_true(wait_for(function()
        return first.data.context ~= nil
      end))

      assert.equals(before, status_text())
      assert.is_nil(status_text():find("ctx", 1, true))
      vim.cmd("Claudinho tab " .. first.number)
      assert.truthy(status_text():find(FULL, 1, true))
    end)

    it("shows the size alone after a compact, and nothing after an empty context_window", function()
      start()
      local tab = new_tab()
      post(tab, fixture("200k"))
      wait_text(FULL)

      post(tab, fixture("compact"))
      wait_text("ctx 200k")
      assert.is_nil(status_text():find("84k", 1, true))

      post(tab, fixture("200k"))
      wait_text(FULL)
      post(tab, raw_fixture("empty"))
      assert.is_true(
        wait_for(function()
          return status_text():find("ctx", 1, true) == nil
        end),
        status_text()
      )
    end)

    it("keeps the value after a null context_window and after a POST without one", function()
      start()
      local tab = new_tab()
      post(tab, fixture("200k"))
      wait_text(FULL)

      -- Each later POST changes the model, which tells when it has been applied.
      post(tab, fixture("null", { model = { id = "claude-sonnet-5-5", display_name = "Sonnet 5.5" } }))
      assert.is_true(wait_for(function()
        return tab.data.model == "Sonnet 5.5"
      end))
      assert.truthy(status_text():find(FULL, 1, true))

      post(tab, { session_id = "123e4567-e89b-12d3-a456-426614174000", model = OPUS })
      assert.is_true(wait_for(function()
        return tab.data.model == "Opus 5.5"
      end))
      assert.truthy(status_text():find(FULL, 1, true))
    end)

    it("has no item in a new tab, and the right side starts at the first usage item", function()
      start()
      local first = new_tab()
      post(first, fixture("200k", { rate_limits = limits() }))
      wait_text(FULL)

      local second = new_tab()
      vim.cmd("Claudinho tab " .. second.number)
      local text = status_text()
      assert.is_nil(text:find("ctx", 1, true), text)
      assert.truthy(text:match("%s%s5h 24%%"), text)
    end)

    it("keeps the last context and its color in an ended tab", function()
      start()
      local tab = new_tab()
      post(tab, fixture("200k", { context_window = window_of(168000, 84) }))
      wait_text("ctx 168k/200k (84%)")
      vim.fn.jobstop(tab.job)
      assert.is_true(vim.wait(3000, function()
        return tab.state == "exited"
      end, 10))

      local text, highlights = render()
      local from = text:find("ctx 168k/200k (84%)", 1, true)
      assert.is_not_nil(from, text)
      assert.equals(WARN, group_at(highlights, from))
    end)

    it("is gone after tab-close and a new tab", function()
      start()
      local tab = new_tab()
      post(tab, fixture("200k"))
      wait_text(FULL)

      vim.cmd("Claudinho tab-close " .. tab.number)
      vim.cmd("Claudinho new")

      local active = ctx.sessions.active()
      assert.is_not_nil(active)
      assert.is_nil(active.data.context)
      assert.is_nil(status_text():find("ctx", 1, true))
    end)
  end)

  describe("the colors", function()
    ---Post a context and read the item back with the groups around it.
    ---@param tokens integer
    ---@param percent integer
    ---@return integer from, integer to, table highlights The item and the first byte after it
    local function item_at(tokens, percent)
      start()
      local tab = new_tab()
      post(tab, fixture("200k", { rate_limits = limits(), context_window = window_of(tokens, percent) }))
      local item = ("ctx %dk/200k (%d%%)"):format(tokens / 1000, percent)
      wait_text(item)
      local text, highlights = render()
      local from = text:find(item, 1, true)
      return from, from + #item, highlights
    end

    ---@param highlights table
    ---@param from integer
    ---@param to integer First byte after the item
    ---@param group string
    local function assert_only_item(highlights, from, to, group)
      assert.equals(group, group_at(highlights, from))
      assert.equals(group, group_at(highlights, to - 1))
      -- The separator after the item and the padding before it take no usage group.
      local after, before = group_at(highlights, to), group_at(highlights, from - 1)
      assert.is_false(after == WARN or after == ERROR, tostring(after))
      assert.is_false(before == WARN or before == ERROR, tostring(before))
    end

    it("uses the warning group at 84%, over the item columns only", function()
      local from, to, highlights = item_at(168000, 84)
      assert_only_item(highlights, from, to, WARN)
    end)

    it("uses the error group at 96%, over the item columns only", function()
      local from, to, highlights = item_at(192000, 96)
      assert_only_item(highlights, from, to, ERROR)
    end)
  end)

  describe("a narrow window with laststatus=2", function()
    it("cuts the right side in six steps, and never the left side", function()
      start()
      local tab = new_tab()
      local usage, five_reset, seven_reset = limits()
      post(tab, fixture("200k", { model = OPUS, rate_limits = usage }))
      assert.is_true(wait_for(function()
        return tab.data.context ~= nil and tab.data.model ~= nil
      end))
      local status = require("claudinho.ui.status")
      local win = require("claudinho.ui.window").win()
      local now = os.time()
      local left = status.text(tab.data)
      local five_time, seven_time = status.format_reset(five_reset, now), status.format_reset(seven_reset, now)
      local steps = {
        ("%s · 5h 24%% (%s) · 7d 41%% (%s)"):format(FULL, five_time, seven_time),
        FULL .. " · 5h 24% · 7d 41%",
        "ctx 42% · 5h 24% · 7d 41%",
        "ctx 42% · 5h 24%",
        "ctx 42%",
      }

      ---@param step string
      ---@return integer
      local function fits(step)
        return vim.fn.strdisplaywidth(left) + status.MIN_GAP + vim.fn.strdisplaywidth(step)
      end

      ---@param width integer
      ---@return string
      local function at(width)
        vim.api.nvim_win_set_width(win, width)
        return status_text()
      end

      ---@param text string
      ---@param shown integer Index of the step that must show, 6 for none
      local function assert_step(text, shown)
        if shown <= #steps then
          assert.truthy(text:find(steps[shown], 1, true), ("step %d is missing: %s"):format(shown, text))
        end
        -- What each step has that the next one has not.
        -- Only the reset times have a colon.
        assert.equals(shown <= 1, text:find(":", 1, true) ~= nil, text)
        assert.equals(shown <= 2, text:find("84k", 1, true) ~= nil, text)
        assert.equals(shown <= 3, text:find("7d", 1, true) ~= nil, text)
        assert.equals(shown <= 4, text:find("5h", 1, true) ~= nil, text)
        assert.equals(shown <= 5, text:find("ctx", 1, true) ~= nil, text)
        assert.truthy(text:find(left, 1, true), "the left side was cut: " .. text)
      end

      for i, step in ipairs(steps) do
        assert_step(at(fits(step)), i)
        -- One column less takes the next step; the steps get shorter.
        assert_step(at(fits(step) - 1), i + 1)
      end
    end)
  end)

  describe("a narrow window with laststatus=3 and the focus in the Claude window", function()
    it("cuts by the width of the Claude window, and keeps the context inside its columns", function()
      local tui_child = require("tests.helpers.tui_child")
      local status = require("claudinho.ui.status")
      local now = os.time()
      local usage = {
        five_hour = { used_percentage = 23.5, resets_at = now + 3600 },
        seven_day = { used_percentage = 41.2, resets_at = now + 3 * 86400 },
      }
      local five_time, seven_time = status.format_reset(now + 3600, now), status.format_reset(now + 3 * 86400, now)
      local child = tui_child.start({
        layout = "right",
        laststatus = 3,
        columns = 220,
        lines = 40,
        screen = "2.1.328/start_no_suggestion",
      })
      local ok, err = pcall(function()
        assert(tui_child.wait_mode(child, 1, "auto"), "the stub did not draw the start screen")
        assert.equals(204, child:post(1, fixture("200k", { model = OPUS, rate_limits = usage })).status)
        assert(child:wait("return require('claudinho.sessions').active().data.context ~= nil", 2000))
        child:focus("claude", "n")

        local left = "Opus 5.5 · high · auto"
        local full = ("%s · 5h 24%% (%s) · 7d 41%% (%s)"):format(FULL, five_time, seven_time)
        local no_times = FULL .. " · 5h 24% · 7d 41%"

        ---@param step string
        ---@return integer
        local function fits(step)
          return vim.fn.strdisplaywidth(left) + status.MIN_GAP + vim.fn.strdisplaywidth(step)
        end

        ---The global line as the screen shows it, read after the child drew it.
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
          child:exec(("vim.cmd('vertical resize %d')"):format(width))
          return line()
        end

        local text = at(fits(full))
        local band = child:exec([[
          local band = require("claudinho.ui.status").band(require("claudinho.ui.window").win())
          return { pad = band.pad, width = band.width }
        ]])
        assert.truthy(text:find(full, 1, true), text)
        local from = text:find("ctx", 1, true)
        local col = vim.fn.strdisplaywidth(text:sub(1, from - 1))
        assert.is_true(col >= band.pad, "the context starts left of the window")
        assert.is_true(col + vim.fn.strdisplaywidth(full) <= band.pad + band.width, "the context ends right of it")
        assert.equals(band.pad, #text:match("^ *"))

        text = at(fits(full) - 1)
        assert.is_nil(text:find(":", 1, true), text)
        assert.truthy(text:find(no_times, 1, true), text)

        text = at(fits(no_times) - 1)
        assert.is_nil(text:find("84k", 1, true), text)
        assert.truthy(text:find("ctx 42% · 5h 24% · 7d 41%", 1, true), text)

        text = at(fits("ctx 42%") - 1)
        assert.is_nil(text:find("ctx", 1, true), text)
        assert.truthy(text:find(left, 1, true), text)
      end)
      child:stop()
      assert(ok, err)
    end)
  end)
end)
