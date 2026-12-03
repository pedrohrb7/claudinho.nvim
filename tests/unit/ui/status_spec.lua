require("tests.busted_setup")

describe("ui.status", function()
  local status, model_result, effort_result, terminal_window

  before_each(function()
    package.loaded["claudinho.ui.status"] = nil
    status = require("claudinho.ui.status")
  end)

  it("joins model, effort and mode in this order", function()
    assert.equals(
      "Opus 5.5 \xC2\xB7 high \xC2\xB7 plan",
      status.text({ mode = "plan", effort = "high", model = "Opus 5.5" })
    )
  end)

  it("skips a missing item without a stray separator", function()
    assert.equals("Opus 5.5 \xC2\xB7 plan", status.text({ model = "Opus 5.5", mode = "plan" }))
    assert.equals("high \xC2\xB7 plan", status.text({ effort = "high", mode = "plan" }))
    assert.equals("Opus 5.5", status.text({ model = "Opus 5.5" }))
    assert.equals("high", status.text({ effort = "high" }))
  end)

  it("is empty without data", function()
    assert.equals("", status.text({}))
    assert.equals("", status.text(nil))
  end)

  describe("modes", function()
    local cases = {
      { "default", "manual" },
      { "manual", "manual" },
      { "plan", "plan" },
      { "auto", "auto" },
      { "acceptEdits", "accept edits" },
      { "dontAsk", "don't ask" },
      { "bypassPermissions", "bypass permissions" },
    }
    for _, case in ipairs(cases) do
      local mode, shown = case[1], case[2]
      it(mode .. " shows " .. shown, function()
        assert.equals(shown, status.text({ mode = mode }))
      end)
    end

    it("shows an unknown mode as it came", function()
      assert.equals("futureMode", status.text({ mode = "futureMode" }))
    end)
  end)

  it("doubles % for the statusline", function()
    assert.equals("100%% model", status.text({ model = "100% model" }))
  end)

  describe("items", function()
    it("gives ids 1, 2 and 3 only to the present items", function()
      assert.same(
        { { id = 1, text = "Opus" }, { id = 2, text = "high" }, { id = 3, text = "plan" } },
        status.items({ model = "Opus", effort = "high", mode = "plan" })
      )
      assert.same(
        { { id = 1, text = "Opus" }, { id = 3, text = "plan" } },
        status.items({ model = "Opus", mode = "plan" })
      )
      assert.same({ { id = 2, text = "high" } }, status.items({ effort = "high" }))
      assert.same({}, status.items(nil))
    end)
  end)

  describe("percent and level", function()
    it("rounds half up", function()
      local cases = { { 23.5, 24 }, { 79.4, 79 }, { 79.5, 80 }, { 94.4, 94 }, { 94.5, 95 }, { 0, 0 }, { 103, 103 } }
      for _, c in ipairs(cases) do
        assert.equals(c[2], status.percent(c[1]), tostring(c[1]))
      end
    end)

    it("picks the group at the limits", function()
      assert.is_nil(status.level(79))
      assert.equals("ClaudinhoUsageWarn", status.level(80))
      assert.equals("ClaudinhoUsageWarn", status.level(94))
      assert.equals("ClaudinhoUsageError", status.level(95))
      assert.equals("ClaudinhoUsageError", status.level(100))
    end)
  end)

  describe("format_reset", function()
    it("shows no time for a date os.date cannot make, and nothing raises", function()
      assert.equals("", status.format_reset(1e17, 1790000000))
      assert.equals("", status.format_reset(-1e17, 1790000000))
      local out = status.build({ model = "Opus" }, { five_hour = { used = 5, resets_at = 1e17 } }, 80, 1790000000)
      assert.is_truthy(out:find("5h 5%%%%", 1))
      assert.is_nil(out:find("()", 1, true))
    end)

    local ok_ffi, ffi = pcall(require, "ffi")
    local old_tz = os.getenv("TZ")
    local old_locale

    local function set_tz(tz)
      ffi.cdef("int setenv(const char *, const char *, int); int unsetenv(const char *); void tzset(void);")
      if tz then
        ffi.C.setenv("TZ", tz, 1)
      else
        ffi.C.unsetenv("TZ")
      end
      ffi.C.tzset()
    end

    local function at(tz, y, mo, d, h, mi, sec)
      set_tz(tz)
      return os.time({ year = y, month = mo, day = d, hour = h, min = mi, sec = sec or 0 })
    end

    before_each(function()
      old_locale = os.setlocale(nil, "time")
    end)

    after_each(function()
      if ok_ffi then
        set_tz(old_tz)
      end
      os.setlocale(old_locale, "time")
    end)

    if not ok_ffi then
      pending("needs LuaJIT ffi to change TZ")
      return
    end

    it("shows only the time for today", function()
      local now = at("America/Sao_Paulo", 2026, 11, 20, 9, 0)
      assert.equals("14:30", status.format_reset(at("America/Sao_Paulo", 2026, 11, 20, 14, 30), now))
    end)

    it("drops the seconds", function()
      local now = at("America/Sao_Paulo", 2026, 11, 20, 9, 0)
      assert.equals("09:05", status.format_reset(at("America/Sao_Paulo", 2026, 11, 20, 9, 5, 59), now))
    end)

    it("adds the day name for tomorrow after midnight and up to 6 days", function()
      local now = at("America/Sao_Paulo", 2026, 11, 20, 23, 0)
      assert.equals("Sat 01:30", status.format_reset(at("America/Sao_Paulo", 2026, 11, 21, 1, 30), now))
      assert.equals("Thu 09:00", status.format_reset(at("America/Sao_Paulo", 2026, 11, 26, 9, 0), now))
    end)

    it("adds the month and day from 7 days on", function()
      local now = at("America/Sao_Paulo", 2026, 11, 20, 9, 0)
      assert.equals("Nov 27 09:00", status.format_reset(at("America/Sao_Paulo", 2026, 11, 27, 9, 0), now))
      assert.equals("Dec 2 18:00", status.format_reset(at("America/Sao_Paulo", 2026, 12, 2, 18, 0), now))
    end)

    it("counts calendar days across the daylight saving change", function()
      local now = at("America/New_York", 2026, 11, 1, 0, 30)
      -- 2026-11-01 is the end of daylight saving: the day has 25 hours.
      assert.equals("Mon 00:10", status.format_reset(at("America/New_York", 2026, 11, 2, 0, 10), now))
      assert.equals("Nov 8 00:10", status.format_reset(at("America/New_York", 2026, 11, 8, 0, 10), now))
    end)

    it("uses English names whatever the locale", function()
      local now = at("America/Sao_Paulo", 2026, 11, 20, 9, 0)
      local reset = at("America/Sao_Paulo", 2026, 11, 23, 9, 0)
      for _, locale in ipairs({ "pt_BR.UTF-8", "de_DE.UTF-8", "en_US.utf8" }) do
        os.setlocale(locale, "time")
        assert.equals("Mon 09:00", status.format_reset(reset, now))
      end
    end)
  end)

  describe("format_tokens", function()
    it("abbreviates with k and M, rounding half up", function()
      local cases = {
        [0] = "0",
        [532] = "532",
        [999] = "999",
        [1000] = "1k",
        [84499] = "84k",
        [84500] = "85k",
        [200000] = "200k",
        [999499] = "999k",
        [999500] = "1M",
        [1000000] = "1M",
        [1049999] = "1M",
        [1050000] = "1.1M",
        [1200000] = "1.2M",
        [12345678] = "12.3M",
        [1e9] = "1000M",
      }
      for n, text in pairs(cases) do
        assert.equals(text, status.format_tokens(n), tostring(n))
      end
    end)

    it("rounds a decimal to the nearest integer first", function()
      assert.equals("999", status.format_tokens(999.4))
      assert.equals("1k", status.format_tokens(999.5))
    end)

    it("never uses a comma, whatever the locale", function()
      for _, locale in ipairs({ "pt_BR.UTF-8", "de_DE.UTF-8", "en_US.utf8" }) do
        os.setlocale(locale, "numeric")
        assert.is_nil(status.format_tokens(1050000):find(",", 1, true))
        assert.is_nil(status.format_tokens(12345678):find(",", 1, true))
      end
      os.setlocale("C", "numeric")
    end)
  end)

  describe("context_item", function()
    local full = { tokens = 84000, size = 200000, percent = 42 }

    it("shows tokens, size and percentage, or only the percentage when compact", function()
      assert.same({ text = "ctx 84k/200k (42%)" }, status.context_item(full, false))
      assert.same({ text = "ctx 42%" }, status.context_item(full, true))
    end)

    it("shows only the size without a percentage, also when compact", function()
      for _, ctx in ipairs({ { size = 200000 }, { tokens = 0, size = 200000 }, { tokens = 5, size = 1000000 } }) do
        local want = ctx.size == 200000 and "ctx 200k" or "ctx 1M"
        assert.same({ text = want }, status.context_item(ctx, false))
        assert.same({ text = want }, status.context_item(ctx, true))
        assert.is_nil(status.context_item(ctx, false).level)
      end
    end)

    it("shows only the percentage without a token count or without a size", function()
      assert.same({ text = "ctx 42%" }, status.context_item({ size = 200000, percent = 42 }, false))
      assert.same({ text = "ctx 42%" }, status.context_item({ tokens = 84000, percent = 42 }, false))
      assert.same({ text = "ctx 42%" }, status.context_item({ percent = 42 }, true))
    end)

    it("is nil without a size and a percentage", function()
      assert.is_nil(status.context_item(nil, false))
      assert.is_nil(status.context_item({}, false))
      assert.is_nil(status.context_item({ tokens = 84000 }, true))
    end)

    it("rounds the percentage half up and colors it by level", function()
      local function item(percent)
        return status.context_item({ tokens = 1, size = 2, percent = percent }, true)
      end
      assert.same({ text = "ctx 42%" }, item(41.5))
      assert.same({ text = "ctx 79%" }, item(79.4))
      assert.equals("ClaudinhoUsageWarn", item(79.5).level)
      assert.equals("ClaudinhoUsageWarn", item(80).level)
      assert.equals("ClaudinhoUsageWarn", item(94).level)
      assert.equals("ClaudinhoUsageError", item(94.5).level)
      assert.equals("ClaudinhoUsageError", item(95).level)
      assert.equals("ClaudinhoUsageError", item(100).level)
    end)

    it("shows a value above 100 as it came", function()
      local item = status.context_item({ tokens = 210000, size = 200000, percent = 105 }, false)
      assert.same({ text = "ctx 210k/200k (105%)", level = "ClaudinhoUsageError" }, item)
    end)
  end)

  describe("layout", function()
    local usage = {
      five_hour = { used = 23, resets_at = 1000 },
      seven_day = { used = 41, resets_at = 1000 },
    }
    local function texts(items)
      local out = {}
      for i, item in ipairs(items) do
        out[i] = item.text
      end
      return out
    end

    -- With resets_at 1000 and now 0 the times are "00:16" or similar in some zone: compare by shape.
    local now = 1000 - 60

    it("keeps both items with the times when they fit", function()
      local out = texts(status.layout(0, nil, usage, 200, now))
      assert.equals(2, #out)
      assert.truthy(out[1]:match("^5h 23%% %(%d%d:%d%d%)$"))
      assert.truthy(out[2]:match("^7d 41%% %(%d%d:%d%d%)$"))
    end)

    it("drops the times, then the 7d, then everything", function()
      assert.same({ "5h 23%", "7d 41%" }, texts(status.layout(0, nil, usage, 14 + 3 + 6, now)))
      assert.same({ "5h 23%" }, texts(status.layout(0, nil, usage, 12, now)))
      assert.same({ "5h 23%" }, texts(status.layout(0, nil, usage, 6, now)))
      assert.same({}, texts(status.layout(0, nil, usage, 5, now)))
    end)

    it("fits exactly at the border with the minimum gap", function()
      -- "5h 23%" is 6 cells; left 10 + gap 2 + 6 = 18
      assert.same({ "5h 23%" }, texts(status.layout(10, nil, usage, 18, now)))
      assert.same({}, texts(status.layout(10, nil, usage, 17, now)))
    end)

    it("never gives the left side up for the usage", function()
      assert.same({}, texts(status.layout(50, nil, usage, 40, now)))
    end)

    it("keeps the single present item when only the 7d came", function()
      local only = { seven_day = { used = 41 } }
      assert.same({ "7d 41%" }, texts(status.layout(0, nil, only, 10, now)))
    end)

    it("is empty without usage", function()
      assert.same({}, status.layout(0, nil, nil, 200, now))
      assert.same({}, status.layout(0, nil, {}, 200, now))
    end)

    describe("with a context", function()
      local ctx = { tokens = 84000, size = 200000, percent = 42 }
      local base = os.time({ year = 2026, month = 11, day = 20, hour = 9, min = 0 })
      local timed = {
        five_hour = { used = 23, resets_at = os.time({ year = 2026, month = 11, day = 20, hour = 14, min = 30 }) },
        seven_day = { used = 41, resets_at = os.time({ year = 2026, month = 11, day = 23, hour = 9, min = 0 }) },
      }
      local function step(width, context, u)
        return texts(status.layout(24, context, u or timed, width, base))
      end

      it("cuts in six steps at the measured widths", function()
        local steps = {
          [82] = 1,
          [81] = 2,
          [62] = 2,
          [61] = 3,
          [51] = 3,
          [50] = 4,
          [42] = 4,
          [41] = 5,
          [33] = 5,
          [32] = 6,
        }
        local shapes = {
          function(out)
            assert.equals(3, #out)
            assert.truthy(out[1] == "ctx 84k/200k (42%)")
            assert.truthy(out[2]:match("^5h 23%% %(14:30%)$"))
            assert.truthy(out[3]:match("^7d 41%% %(%a%a%a 09:00%)$"))
          end,
          function(out)
            assert.same({ "ctx 84k/200k (42%)", "5h 23%", "7d 41%" }, out)
          end,
          function(out)
            assert.same({ "ctx 42%", "5h 23%", "7d 41%" }, out)
          end,
          function(out)
            assert.same({ "ctx 42%", "5h 23%" }, out)
          end,
          function(out)
            assert.same({ "ctx 42%" }, out)
          end,
          function(out)
            assert.same({}, out)
          end,
        }
        for width, n in pairs(steps) do
          shapes[n](step(width, ctx))
        end
      end)

      it("starts at the usage steps of today without a context", function()
        assert.equals(2, #step(61, nil))
        assert.same({ "5h 23%", "7d 41%" }, step(60, nil))
        assert.same({ "5h 23%" }, step(40, nil))
        assert.same({}, step(31, nil))
      end)

      it("shows the full context, the compact one, then nothing without usage", function()
        assert.same({ "ctx 84k/200k (42%)" }, step(24 + 2 + 18, ctx, {}))
        assert.same({ "ctx 42%" }, step(24 + 2 + 17, ctx, {}))
        assert.same({ "ctx 42%" }, step(24 + 2 + 7, ctx, {}))
        assert.same({}, step(24 + 2 + 6, ctx, {}))
      end)

      it("keeps ctx 200k in steps 3 to 5 and drops it in step 6", function()
        local only_size = { tokens = 0, size = 200000 }
        assert.same({ "ctx 200k", "5h 23%", "7d 41%" }, step(52, only_size))
        assert.same({ "ctx 200k", "5h 23%" }, step(43, only_size))
        assert.same({ "ctx 200k" }, step(34, only_size))
        assert.same({}, step(33, only_size))
      end)

      it("keeps the first present usage item in step 4", function()
        local only_7d = { seven_day = timed.seven_day }
        assert.same({ "ctx 42%", "7d 41%" }, step(24 + 2 + 16, ctx, only_7d))
      end)

      it("is empty without a context and without usage", function()
        assert.same({}, step(200, nil, {}))
      end)
    end)
  end)

  describe("build", function()
    local now = 1000
    local data = { model = "Opus 5.5", effort = "high", mode = "plan" }

    it("wraps each left item in a click region, the separator outside", function()
      local c = "v:lua." .. status.CLICK_FUNC
      assert.equals(
        "%1@" .. c .. "@Opus 5.5%X \xC2\xB7 %2@" .. c .. "@high%X \xC2\xB7 %3@" .. c .. "@plan%X",
        status.build(data, nil, 200, now)
      )
    end)

    it("omits the region of a missing item and the stray separator", function()
      local c = "v:lua." .. status.CLICK_FUNC
      assert.equals(
        "%1@" .. c .. "@Opus%X \xC2\xB7 %3@" .. c .. "@plan%X",
        status.build({ model = "Opus", mode = "plan" }, nil, 200, now)
      )
    end)

    it("doubles % in the regions", function()
      assert.truthy(status.build({ model = "100% model" }, nil, 200, now):find("@100%% model%X", 1, true))
    end)

    it("puts the usage after %= without regions and colors only the item", function()
      local out = status.build({ model = "Opus" }, { five_hour = { used = 23 }, seven_day = { used = 82 } }, 200, now)
      assert.truthy(out:find("%=5h 23%% \xC2\xB7 %$ClaudinhoUsageWarn$7d 82%%%*", 1, true))
      assert.is_nil(out:match("%%=.*%%%d@"))
    end)

    it("colors each item by its own level", function()
      local out = status.build(nil, { five_hour = { used = 96 }, seven_day = { used = 10 } }, 200, now)
      assert.equals("%=%$ClaudinhoUsageError$5h 96%%%* \xC2\xB7 7d 10%%", out)
    end)

    it("shows an item without the time when resets_at is missing", function()
      assert.equals("%=5h 23%%", status.build(nil, { five_hour = { used = 23 } }, 200, now))
    end)

    it("shows only the right side without a left side", function()
      assert.equals("%=7d 41%%", status.build(nil, { seven_day = { used = 41 } }, 200, now))
    end)

    it("is empty without a left side and without usage", function()
      assert.equals("", status.build(nil, nil, 200, now))
      assert.equals("", status.build({}, {}, 200, now))
    end)

    it("drops the usage in a narrow window and keeps the left side", function()
      local c = "v:lua." .. status.CLICK_FUNC
      local out = status.build({ model = "Opus 5.5" }, { five_hour = { used = 23 } }, 10, now)
      assert.equals("%1@" .. c .. "@Opus 5.5%X", out)
    end)

    describe("with a context", function()
      local ctx = { tokens = 84000, size = 200000, percent = 42 }
      local usage = { five_hour = { used = 23 }, seven_day = { used = 41 } }

      it("puts ctx before 5h with the separator", function()
        assert.equals(
          "%=ctx 84k/200k (42%%) \xC2\xB7 5h 23%% \xC2\xB7 7d 41%%",
          status.build({ context = ctx }, usage, 200, now)
        )
      end)

      it("starts the right side at 5h without a context", function()
        assert.equals("%=5h 23%% \xC2\xB7 7d 41%%", status.build({}, usage, 200, now))
      end)

      it("shows only the context", function()
        assert.equals("%=ctx 84k/200k (42%%)", status.build({ context = ctx }, nil, 200, now))
      end)

      it("colors the whole item, the separator outside the group", function()
        local hot = { tokens = 168000, size = 200000, percent = 84 }
        assert.equals(
          "%=%$ClaudinhoUsageWarn$ctx 168k/200k (84%%)%* \xC2\xB7 5h 23%%",
          status.build({ context = hot }, { five_hour = { used = 23 } }, 200, now)
        )
      end)

      it("has no click region on the right side", function()
        local out = status.build({ model = "Opus", context = ctx }, usage, 200, now)
        assert.is_nil(out:match("%%=.*%%%d@"))
      end)

      it("chooses the step by the width of the band and ends at its right edge", function()
        local out = status.build({ context = ctx }, usage, nil, now, { pad = 10, width = 40, columns = 100 })
        assert.truthy(out:find("ctx 84k/200k (42%%) \xC2\xB7 5h 23%% \xC2\xB7 7d 41%%", 1, true))
        assert.truthy(out:find("7d 41%%%% +$"))
        local narrow = status.build({ context = ctx }, usage, nil, now, { pad = 0, width = 25, columns = 100 })
        assert.truthy(narrow:find("ctx 42%% \xC2\xB7 5h 23%% \xC2\xB7 7d 41%%", 1, true))
      end)

      it("is empty without a left side, a context and usage", function()
        assert.equals("", status.build({ context = nil }, nil, 200, now))
      end)
    end)

    describe("with a band", function()
      local usage = { five_hour = { used = 23 }, seven_day = { used = 41 } }
      local both = "5h 23% . 7d 41%"

      -- The visible cells of a statusline text, one character per cell (the separator dot becomes "."): regions,
      -- groups and `%<` dropped, `%%` is one `%`. A line wider than `columns` is cut at `%<`, as Neovim does: the
      -- indent stays and `<` takes the first cell after it.
      local function cells(text, columns)
        assert.truthy(text:find("%<", 1, true))
        local plain = text:gsub("%%%d+@[^@]*@", ""):gsub("%%X", ""):gsub("%%%$[^$]*%$", ""):gsub("%%%*", "")
        plain = plain:gsub("%%<", ""):gsub("%%%%", "%%"):gsub("\xC2\xB7", ".")
        if #plain > columns then
          local pad = #plain:match("^ *")
          plain = plain:sub(1, pad) .. "<" .. plain:sub(#plain - (columns - pad - 1) + 1)
        end
        return plain
      end

      it("indents to the band and ends the usage at its last column (right split)", function()
        local plain = cells(status.build(data, usage, nil, now, { pad = 70, width = 30, columns = 100 }), 100)
        assert.equals(100, #plain)
        assert.equals(string.rep(" ", 70), plain:sub(1, 70))
        assert.equals("Opus 5.5", plain:sub(71, 78))
        assert.equals("5h 23%", plain:sub(95))
      end)

      it("starts at the first cell and ends the usage at the band edge (left split)", function()
        local plain =
          cells(status.build({ model = "Opus" }, usage, nil, now, { pad = 0, width = 40, columns = 100 }), 100)
        assert.equals(100, #plain)
        assert.equals("Opus", plain:sub(1, 4))
        assert.equals(both, plain:sub(26, 40))
        assert.equals(string.rep(" ", 60), plain:sub(41))
      end)

      it("shows the same visible text as the %= text when the band is the whole line", function()
        local banded = cells(status.build(data, usage, nil, now, { pad = 0, width = 100, columns = 100 }), 100)
        assert.equals(100, #banded)
        assert.equals("Opus 5.5 . high . plan", banded:sub(1, 22))
        assert.equals(both, banded:sub(86))
      end)

      it("chooses the variant by the width of the band, not of the line", function()
        local timed = {
          five_hour = { used = 23, resets_at = now + 60 },
          seven_day = { used = 41, resets_at = now + 60 },
        }
        local wide = status.build(nil, timed, nil, now, { pad = 0, width = 200, columns = 200 })
        local narrow = status.build(nil, timed, nil, now, { pad = 150, width = 25, columns = 200 })
        assert.truthy(wide:find("(", 1, true))
        assert.is_nil(narrow:find("(", 1, true))
        assert.truthy(narrow:find("7d 41%%"))
      end)

      it("ignores the width argument", function()
        local band = { pad = 10, width = 30, columns = 100 }
        assert.equals(status.build(data, usage, 5, now, band), status.build(data, usage, 500, now, band))
      end)

      it("cuts the start of a left side wider than the band, after the indent", function()
        local out = status.build(data, nil, nil, now, { pad = 10, width = 12, columns = 100 })
        assert.truthy(out:find("^" .. string.rep(" ", 10) .. "%%<%%1@"))
        local plain = cells(out, 100)
        local left = "Opus 5.5 . high . plan"
        assert.equals(100, #plain)
        assert.equals(string.rep(" ", 10) .. "<" .. left:sub(-11), plain:sub(1, 22))
        assert.equals(string.rep(" ", 78), plain:sub(23))
      end)

      it("never drops the left side for the usage", function()
        local out = status.build(data, usage, nil, now, { pad = 0, width = 25, columns = 100 })
        assert.truthy(out:find("@plan%X", 1, true))
        assert.is_nil(out:find("7d", 1, true))
      end)

      it("shows only the usage at the right edge of the band without a left side", function()
        local plain = cells(
          status.build(nil, { seven_day = { used = 41 } }, nil, now, { pad = 60, width = 30, columns = 100 }),
          100
        )
        assert.equals(100, #plain)
        assert.equals("7d 41%", plain:sub(85, 90))
        assert.equals(string.rep(" ", 10), plain:sub(91))
      end)

      it("is empty without a left side and without usage", function()
        assert.equals("", status.build(nil, nil, nil, now, { pad = 60, width = 40, columns = 100 }))
      end)

      it("keeps the indent and the fill outside the click regions", function()
        local out = status.build(data, usage, nil, now, { pad = 70, width = 40, columns = 100 })
        local c = "v:lua." .. status.CLICK_FUNC
        assert.truthy(out:find("^ +%%<%%1@" .. c:gsub("%p", "%%%0") .. "@Opus 5.5%%X"))
        assert.is_nil(out:find("%%X +%%[%d@]"))
        assert.truthy(out:find("%%3@[^@]*@plan%%X +5h"))
      end)

      it("doubles % and colors only the usage item", function()
        local out = status.build({ model = "100% model" }, { five_hour = { used = 96 } }, nil, now, {
          pad = 0,
          width = 60,
          columns = 100,
        })
        assert.truthy(out:find("@100%% model%X", 1, true))
        assert.truthy(out:find("%$ClaudinhoUsageError$5h 96%%%*", 1, true))
      end)
    end)
  end)

  describe("left_border", function()
    it("is 1 only for a non-empty 8th item", function()
      local single = {
        "\xE2\x94\x8C",
        "\xE2\x94\x80",
        "\xE2\x94\x90",
        "\xE2\x94\x82",
        "\xE2\x94\x98",
        "\xE2\x94\x80",
        "\xE2\x94\x94",
        "\xE2\x94\x82",
      }
      assert.equals(1, status.left_border(single))
      assert.equals(1, status.left_border({ "", "", "", "", "", "", "", { " ", "FloatShadow" } }))
    end)

    it("is 0 for anything else", function()
      assert.equals(0, status.left_border(nil))
      assert.equals(0, status.left_border("none"))
      assert.equals(0, status.left_border("single"))
      assert.equals(0, status.left_border({ "a", "b", "c", "d" }))
      assert.equals(0, status.left_border({ "", "", "", "", "", "", "", "" }))
      assert.equals(0, status.left_border({ "", "", "", "", "", "", "", { "", "X" } }))
    end)
  end)

  describe("band", function()
    local saved, saved_columns, windows

    before_each(function()
      saved = {
        pos = vim.api.nvim_win_get_position,
        cfg = vim.api.nvim_win_get_config,
        width = vim.api.nvim_win_get_width,
      }
      saved_columns = vim.o.columns
      vim.o.columns = 100
      windows = {}
      vim.api.nvim_win_get_position = function(win)
        return { 0, assert(windows[win]).col }
      end
      vim.api.nvim_win_get_config = function(win)
        local w = assert(windows[win])
        return { relative = w.relative or "", border = w.border }
      end
      vim.api.nvim_win_get_width = function(win)
        return assert(windows[win]).width
      end
    end)

    after_each(function()
      vim.api.nvim_win_get_position = saved.pos
      vim.api.nvim_win_get_config = saved.cfg
      vim.api.nvim_win_get_width = saved.width
      vim.o.columns = saved_columns
    end)

    local single = { "a", "b", "c", "d", "e", "f", "g", "h" }

    it("starts at the column of a right split", function()
      windows[1] = { col = 70, width = 30 }
      assert.same({ pad = 70, width = 30, columns = 100 }, status.band(1))
    end)

    it("starts at column 0 for a left split", function()
      windows[1] = { col = 0, width = 40 }
      assert.same({ pad = 0, width = 40, columns = 100 }, status.band(1))
    end)

    it("starts at the column of a float without border", function()
      windows[1] = { col = 20, width = 50, relative = "editor", border = "none" }
      assert.same({ pad = 20, width = 50, columns = 100 }, status.band(1))
    end)

    it("skips the left border of a float", function()
      windows[1] = { col = 20, width = 50, relative = "editor", border = single }
      assert.same({ pad = 21, width = 50, columns = 100 }, status.band(1))
    end)

    it("does not skip an empty left border (shadow)", function()
      windows[1] = { col = 20, width = 50, relative = "editor", border = { "", "", "", "", "", "", "", "" } }
      assert.equals(20, status.band(1).pad)
    end)

    it("limits a float that goes past the screen", function()
      windows[1] = { col = 80, width = 60, relative = "editor", border = "none" }
      assert.same({ pad = 80, width = 20, columns = 100 }, status.band(1))
    end)

    it("keeps one cell when the window starts at or past the last column", function()
      windows[1] = { col = 100, width = 30, relative = "editor", border = single }
      assert.same({ pad = 99, width = 1, columns = 100 }, status.band(1))
    end)

    it("gives the whole line when a call fails", function()
      assert.same({ pad = 0, width = 100, columns = 100 }, status.band(99))
    end)
  end)

  describe("after_release", function()
    local keys, removed, timer, saved, fired

    before_each(function()
      keys, removed, fired = nil, {}, 0
      timer = { stopped = false, closed = false }
      function timer:start(ms, repeat_ms, cb)
        self.ms, self.repeat_ms, self.cb = ms, repeat_ms, cb
      end
      function timer:stop()
        self.stopped = true
      end
      function timer:close()
        self.closed = true
      end
      saved = {
        on_key = vim.on_key,
        keytrans = vim.fn.keytrans,
        schedule = vim.schedule,
        new_timer = status.new_timer,
      }
      vim.on_key = function(fn, ns)
        if fn then
          keys = fn
          return 77
        end
        table.insert(removed, ns)
      end
      vim.fn.keytrans = function(k)
        return k
      end
      vim.schedule = function(fn)
        fn()
      end
      status.new_timer = function()
        return timer
      end
    end)

    after_each(function()
      vim.on_key = saved.on_key
      vim.fn.keytrans = saved.keytrans
      vim.schedule = saved.schedule
      status.new_timer = saved.new_timer
    end)

    local function arm()
      status.after_release(function()
        fired = fired + 1
      end)
    end

    it("waits for the release and does not act on other keys", function()
      arm()
      assert.equals(0, fired)
      assert.equals(status.RELEASE_TIMEOUT_MS, timer.ms)
      keys("<LeftMouse>", "<LeftMouse>")
      keys("x", "x")
      assert.equals(0, fired)
    end)

    it("acts once the release arrives, and removes the listener and the timer", function()
      arm()
      keys("<LeftRelease>", "<LeftRelease>")
      assert.equals(1, fired)
      assert.same({ 77 }, removed)
      assert.is_true(timer.stopped)
      assert.is_true(timer.closed)
    end)

    it("acts when the timeout runs out without a release, and cleans up", function()
      arm()
      timer.cb()
      assert.equals(1, fired)
      assert.same({ 77 }, removed)
      assert.is_true(timer.closed)
    end)

    describe("a slow click, held past the timeout", function()
      local late

      local function arm_late()
        late = 0
        status.after_release(function()
          fired = fired + 1
        end, function()
          late = late + 1
        end)
      end

      it("acts on the timeout, keeps the listener, and runs only on_late on the release", function()
        arm_late()
        timer.cb()
        assert.equals(1, fired)
        assert.same({}, removed)
        assert.equals(status.LATE_RELEASE_MS, timer.ms)
        keys("<LeftRelease>", "<LeftRelease>")
        assert.equals(1, fired)
        assert.equals(1, late)
        assert.same({ 77 }, removed)
        keys("<LeftRelease>", "<LeftRelease>")
        assert.equals(1, late)
      end)

      it("drops the listener on any other key, not on a drag, and after the late wait", function()
        arm_late()
        timer.cb()
        keys("<LeftDrag>", "<LeftDrag>")
        assert.same({}, removed)
        keys("x", "x")
        assert.same({ 77 }, removed)
        keys("<LeftRelease>", "<LeftRelease>")
        assert.equals(0, late)

        removed = {}
        arm_late()
        timer.cb()
        timer.cb()
        assert.same({ 77 }, removed)
        assert.equals(0, late)
      end)
    end)

    it("never acts twice, whichever of the release and the timeout comes second", function()
      arm()
      keys("<LeftRelease>", "<LeftRelease>")
      timer.cb()
      keys("<LeftRelease>", "<LeftRelease>")
      assert.equals(1, fired)

      fired = 0
      arm()
      timer.cb()
      keys("<LeftRelease>", "<LeftRelease>")
      assert.equals(1, fired)
    end)
  end)

  describe("click", function()
    local calls, saved

    local function flush_modules()
      package.loaded["claudinho"] = {
        open_with_model = function()
          calls[#calls + 1] = "model"
          return model_result
        end,
      }
      package.loaded["claudinho.tui_keys"] = {
        select_effort = function()
          calls[#calls + 1] = "effort"
          return effort_result
        end,
        mode_next = function()
          calls[#calls + 1] = "mode"
          return true
        end,
      }
    end

    before_each(function()
      calls = {}
      model_result, effort_result = nil, true
      saved = {
        claudinho = package.loaded["claudinho"],
        keys = package.loaded["claudinho.tui_keys"],
        feedkeys = vim.api.nvim_feedkeys,
        buf = vim.api.nvim_win_get_buf,
        opt = vim.api.nvim_get_option_value,
        cmd = vim.cmd,
        after_release = status.after_release,
      }
      -- The release wait has its own cases below: here the action runs at once.
      status.after_release = function(fire)
        fire()
      end
      vim.api.nvim_feedkeys = function(keys, mode, escape)
        calls[#calls + 1] = "feedkeys:" .. keys .. ":" .. mode .. ":" .. tostring(escape)
      end
      vim.api.nvim_win_get_buf = function()
        return 1
      end
      terminal_window = true
      vim.api.nvim_get_option_value = function()
        return terminal_window and "terminal" or ""
      end
      vim.cmd = setmetatable({
        startinsert = function()
          calls[#calls + 1] = "startinsert"
        end,
      }, { __call = function() end })
      flush_modules()
    end)

    after_each(function()
      package.loaded["claudinho"] = saved.claudinho
      package.loaded["claudinho.tui_keys"] = saved.keys
      vim.api.nvim_feedkeys = saved.feedkeys
      vim.api.nvim_win_get_buf = saved.buf
      vim.api.nvim_get_option_value = saved.opt
      vim.cmd = saved.cmd
      status.after_release = saved.after_release
      status.left_mode = nil
    end)

    it("installs the handler as the global the regions call", function()
      _G[status.CLICK_FUNC] = nil
      status.install_click_handler()
      assert.equals(status.click, _G[status.CLICK_FUNC])
      _G[status.CLICK_FUNC] = nil
    end)

    it("ignores the right and middle buttons and the wheel", function()
      for _, button in ipairs({ "r", "m", "x" }) do
        status.click(3, 1, button, "")
      end
      assert.same({}, calls)
    end)

    it("calls the action of the region, once per click, double click included", function()
      status.click(1, 1, "l", "")
      status.click(2, 1, "l", "")
      status.click(3, 1, "l", "")
      status.click(3, 2, "l", "")
      assert.same({ "model", "effort", "mode", "mode" }, calls)
    end)

    it("does nothing for an unknown region", function()
      status.click(0, 1, "l", "")
      status.click(9, 1, "l", "")
      assert.same({}, calls)
    end)

    it("gives the terminal mode back after the mode click, only when the click took it away", function()
      status.left_mode = "t"
      status.click(3, 1, "l", "")
      assert.same({ "mode", "startinsert" }, calls)

      calls = {}
      status.left_mode = nil
      status.click(3, 1, "l", "")
      assert.same({ "mode" }, calls)
    end)

    it("does not enter terminal mode when the window no longer shows a terminal", function()
      terminal_window = false
      status.left_mode = "t"
      status.click(3, 1, "l", "")
      assert.same({ "mode" }, calls)
    end)

    it("gives insert mode back with gi", function()
      status.left_mode = "i"
      status.click(3, 1, "l", "")
      assert.same({ "mode", "feedkeys:gi:n:false" }, calls)
    end)

    it("restores the mode when the effort action did not send", function()
      effort_result = false
      status.left_mode = "t"
      status.click(2, 1, "l", "")
      assert.same({ "effort", "startinsert" }, calls)
    end)

    it("leaves the mode alone when the effort window took the input", function()
      status.left_mode = "t"
      status.click(2, 1, "l", "")
      assert.same({ "effort" }, calls)
    end)

    it("leaves the mode alone after the model choice opens, restores it when the choice refused with false", function()
      status.left_mode = "t"
      status.click(1, 1, "l", "")
      assert.same({ "model" }, calls)

      calls = {}
      model_result = false
      status.click(1, 1, "l", "")
      assert.same({ "model", "startinsert" }, calls)
    end)

    it("gives the terminal mode back again on the late release, never repeating the action", function()
      local fire, late
      local saved_mode = vim.api.nvim_get_mode
      status.after_release = function(f, on_late)
        fire, late = f, on_late
      end
      status.left_mode = "t"
      status.click(3, 1, "l", "")
      fire()
      assert.same({ "mode", "startinsert" }, calls)

      calls = {}
      vim.api.nvim_get_mode = function()
        return { mode = "nt" }
      end
      late()
      assert.same({ "startinsert" }, calls)

      calls = {}
      vim.api.nvim_get_mode = function()
        return { mode = "t" }
      end
      late()
      assert.same({}, calls)
      vim.api.nvim_get_mode = saved_mode
    end)

    it("does nothing on the late release when the action took the input over", function()
      local fire, late
      status.after_release = function(f, on_late)
        fire, late = f, on_late
      end
      status.left_mode = "t"
      status.click(2, 1, "l", "")
      fire()
      calls = {}
      late()
      assert.same({}, calls)
    end)

    it("reads the mode when the click arrives, not when the action runs", function()
      local waiting
      status.after_release = function(fire)
        waiting = fire
      end
      status.left_mode = "t"
      status.click(3, 1, "l", "")
      status.left_mode = nil
      assert.same({}, calls)
      waiting()
      assert.same({ "mode", "startinsert" }, calls)
    end)
  end)

  describe("setup_highlights", function()
    it("links the groups to the theme groups with default", function()
      vim._highlights = nil
      status.setup_highlights()
      assert.same({ link = "DiagnosticWarn", default = true }, vim._highlights.ClaudinhoUsageWarn.opts)
      assert.same({ link = "DiagnosticError", default = true }, vim._highlights.ClaudinhoUsageError.opts)
    end)
  end)

  describe("render", function()
    before_each(function()
      package.loaded["claudinho.usage"] = {
        now = function()
          return 0
        end,
        windows = function()
          return {}
        end,
      }
    end)

    after_each(function()
      package.loaded["claudinho.sessions"] = nil
      package.loaded["claudinho.usage"] = nil
    end)

    it("shows the data of the active tab", function()
      package.loaded["claudinho.sessions"] = {
        active = function()
          return { data = { model = "Opus 5.5", mode = "plan" } }
        end,
      }
      local out = status.render()
      assert.truthy(out:find("@Opus 5.5%X", 1, true))
      assert.truthy(out:find("@plan%X", 1, true))
    end)

    it("adds the usage and shows it for an ended or empty tab too", function()
      package.loaded["claudinho.sessions"] = {
        active = function()
          return nil
        end,
      }
      package.loaded["claudinho.usage"] = {
        now = function()
          return 0
        end,
        windows = function()
          return { five_hour = { used = 23 } }
        end,
      }
      assert.equals("%=5h 23%%", status.render())
    end)

    it("is empty without an active tab", function()
      package.loaded["claudinho.sessions"] = {
        active = function()
          return nil
        end,
      }
      assert.equals("", status.render())
    end)
    describe("with laststatus", function()
      local saved, saved_laststatus, saved_columns, winid

      before_each(function()
        saved = {
          pos = vim.api.nvim_win_get_position,
          width = vim.api.nvim_win_get_width,
          cfg = vim.api.nvim_win_get_config,
        }
        saved_laststatus, saved_columns, winid = vim.o.laststatus, vim.o.columns, vim.g.statusline_winid
        vim.o.columns = 100
        vim.g.statusline_winid = 1000
        vim.api.nvim_win_get_position = function()
          return { 0, 70 }
        end
        vim.api.nvim_win_get_width = function()
          return 30
        end
        vim.api.nvim_win_get_config = function()
          return { relative = "" }
        end
        package.loaded["claudinho.sessions"] = {
          active = function()
            return { data = { model = "Opus", mode = "plan" } }
          end,
        }
        package.loaded["claudinho.usage"] = {
          now = function()
            return 0
          end,
          windows = function()
            return { five_hour = { used = 23 } }
          end,
        }
      end)

      after_each(function()
        vim.api.nvim_win_get_position = saved.pos
        vim.api.nvim_win_get_width = saved.width
        vim.api.nvim_win_get_config = saved.cfg
        vim.o.laststatus, vim.o.columns, vim.g.statusline_winid = saved_laststatus, saved_columns, winid
      end)

      it("draws in the band of the window being drawn with laststatus=3", function()
        vim.o.laststatus = 3
        local out = status.render()
        assert.truthy(out:find("^" .. string.rep(" ", 70) .. "%%<%%1@"))
        assert.is_nil(out:find("%=", 1, true))
      end)

      for _, value in ipairs({ 0, 1, 2 }) do
        it("keeps the %= text with laststatus=" .. value, function()
          vim.o.laststatus = value
          local out = status.render()
          assert.equals(status.build({ model = "Opus", mode = "plan" }, { five_hour = { used = 23 } }, 30, 0), out)
          assert.truthy(out:find("%=", 1, true))
        end)
      end
    end)
  end)
end)
