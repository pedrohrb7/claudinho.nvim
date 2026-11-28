require("tests.busted_setup")

describe("claude_help", function()
  local claude_help = require("claudinho.claude_help")
  local root = require("pl.path").abspath(debug.getinfo(1, "S").source:sub(2)):match("^(.*)/tests/unit/[^/]+$")

  ---@param name string
  ---@return string
  local function fixture(name)
    local file = assert(io.open(root .. "/tests/fixtures/claude_help/" .. name, "r"))
    local text = file:read("*a")
    file:close()
    return text
  end

  local text = fixture("2.1.332.txt")

  describe("parse", function()
    local help

    setup(function()
      help = assert(claude_help.parse(text))
    end)

    it("reads the 66 entries of the fixture", function()
      assert.equal(66, #help.options)
    end)

    it("reads a required value", function()
      local option = help.by_name["--model"]
      assert.equal("--model", option.long)
      assert.equal("required", option.value)
      assert.equal("<model>", option.placeholder)
      assert.is_false(option.repeatable)
    end)

    it("reads a flag without value, with its short name", function()
      local option = help.by_name["-c"]
      assert.equal("none", option.value)
      assert.is_nil(option.placeholder)
      assert.equal(option, help.by_name["--continue"])
      assert.are.same({ "-c", "--continue" }, option.names)
      assert.equal("--continue", option.long)
    end)

    it("reads two long names as one entry and a description on the next line", function()
      local option = help.by_name["--allowedTools"]
      assert.equal(option, help.by_name["--allowed-tools"])
      assert.equal("--allowed-tools", option.long)
      assert.are.same({ "--allowedTools", "--allowed-tools" }, option.names)
      assert.equal("list", option.value)
      assert.is_true(option.repeatable)
      assert.is_not_nil(help.by_name["--exclude-dynamic-system-prompt-sections"])
    end)

    it("reads an optional value", function()
      local option = help.by_name["--resume"]
      assert.equal(option, help.by_name["-r"])
      assert.equal("optional", option.value)
      assert.equal("[value]", option.placeholder)
    end)

    it("marks as repeatable an option with a default of []", function()
      for _, name in ipairs({ "--plugin-dir", "--plugin-url" }) do
        assert.equal("required", help.by_name[name].value)
        assert.is_true(help.by_name[name].repeatable)
      end
    end)

    it("reads the choices in order, across lines", function()
      assert.are.same(
        { "acceptEdits", "auto", "bypassPermissions", "manual", "dontAsk", "plan" },
        help.by_name["--permission-mode"].choices
      )
      assert.are.same({ "text", "json", "stream-json" }, help.by_name["--output-format"].choices)
    end)

    it("stops the choices before default: and preset:", function()
      assert.are.same({ "host", "none" }, help.by_name["--permission-prompts"].choices)
      local suggestions = help.by_name["--prompt-suggestions"]
      assert.equal("optional", suggestions.value)
      assert.are.same({ "true", "false", "1", "0", "yes", "no", "on", "off" }, suggestions.choices)
    end)

    it("reads the effort levels from the description", function()
      local option = help.by_name["--effort"]
      assert.is_nil(option.choices)
      assert.are.same({ "low", "medium", "high", "xhigh", "max" }, option.levels)
    end)

    it("takes no levels for another option", function()
      assert.is_nil(help.by_name["--model"].levels)
    end)

    it("does not turn an indented continuation that starts with -- into an entry", function()
      assert.is_not_nil(help.by_name["--bare"])
      assert.is_nil(help.by_name["--system-prompt[-file],"])
      assert.are.same({ "--bare" }, { help.by_name["--bare"].long })
      assert.equal("--system-prompt", help.by_name["--system-prompt"].long)
    end)

    it("does not treat a command as an option and keeps --tmux without value", function()
      assert.is_nil(help.by_name["setup-token"])
      assert.equal("none", help.by_name["--tmux"].value)
    end)
  end)

  describe("parse of text that is not the Claude help", function()
    it("refuses the fixture of another program", function()
      local help, reason = claude_help.parse(fixture("not_claude.txt"))
      assert.is_nil(help)
      assert.equal("no Claude options in the output", reason)
    end)

    it("refuses an empty text", function()
      local help, reason = claude_help.parse("")
      assert.is_nil(help)
      assert.equal("no Claude options in the output", reason)
    end)

    it("refuses an Options section without --settings", function()
      local help, reason = claude_help.parse("Options:\n  --model <model>   The model\n")
      assert.is_nil(help)
      assert.equal("no Claude options in the output", reason)
    end)
  end)

  describe("reading", function()
    local original_system, calls, callbacks, outcome

    ---@param result table|nil
    local function respond(result)
      outcome = result
    end

    before_each(function()
      claude_help._reset()
      original_system = vim.system
      calls, callbacks = {}, {}
      outcome = { code = 0, stdout = text }
      vim.system = function(argv, opts, on_exit)
        calls[#calls + 1] = { argv = argv, opts = opts }
        callbacks[#callbacks + 1] = on_exit
        if outcome == "missing" then
          error("ENOENT: no such file or directory")
        end
        local result = outcome
        return {
          wait = function()
            return result
          end,
        }
      end
    end)

    after_each(function()
      vim.system = original_system
      claude_help._reset()
    end)

    it("runs the whole command with --help, without shell, and reads it once per key", function()
      local help = assert(claude_help.get("mise exec -- claude"))
      assert.equal(66, #help.options)
      assert.are.same({ "mise", "exec", "--", "claude", "--help" }, calls[1].argv)
      assert.equal(claude_help.TIMEOUT_MS, calls[1].opts.timeout)
      assert.is_true(calls[1].opts.text)

      assert.equal(help, claude_help.get("mise exec -- claude"))
      claude_help.prefetch("mise exec -- claude")
      assert.equal(1, #calls)
    end)

    it("uses claude for a missing terminal_cmd", function()
      claude_help.get(nil)
      claude_help.get("claude")
      assert.equal(1, #calls)
      assert.are.same({ "claude", "--help" }, calls[1].argv)
    end)

    it("reads again for another key", function()
      claude_help.get("claude")
      claude_help.get("claude --model opus")
      assert.equal(2, #calls)
    end)

    it("keeps a failure and does not read it again", function()
      respond({ code = 1, stdout = "" })
      local help, reason = claude_help.get("claude")
      assert.is_nil(help)
      assert.equal("exited with code 1", reason)
      respond({ code = 0, stdout = text })
      assert.is_nil((claude_help.get("claude")))
      assert.equal(1, #calls)
    end)

    it("reports a timeout", function()
      respond({ code = 124, stdout = "" })
      local _, reason = claude_help.get("claude")
      assert.equal("timed out after 2000 ms", reason)
    end)

    it("reports a program that is not executable", function()
      respond("missing")
      local help, reason = claude_help.get("nope --x")
      assert.is_nil(help)
      assert.equal("'nope' is not executable", reason)
      assert.are.same({ state = "failed", reason = "'nope' is not executable" }, claude_help.status("nope --x"))
    end)

    it("reports an output that is not the Claude help", function()
      respond({ code = 0, stdout = fixture("not_claude.txt") })
      local _, reason = claude_help.get("claude")
      assert.equal("no Claude options in the output", reason)
    end)

    it("waits for the reading in course after a prefetch", function()
      claude_help.prefetch("claude")
      assert.are.same({ state = "reading" }, claude_help.status("claude"))
      local help = claude_help.get("claude")
      assert.equal(66, #help.options)
      assert.equal(1, #calls)
      assert.are.same({ state = "ok", count = 66 }, claude_help.status("claude"))
    end)

    it("stores the result of a prefetch from its callback", function()
      claude_help.prefetch("claude")
      assert.are.same({ state = "reading" }, claude_help.status("claude"))
      callbacks[1]({ code = 0, stdout = text })
      assert.are.same({ state = "ok", count = 66 }, claude_help.status("claude"))
      assert.is_nil(select(2, claude_help.get("claude")))
      assert.equal(1, #calls)
    end)

    it("has the state unread before any reading and after _reset", function()
      assert.are.same({ state = "unread" }, claude_help.status("claude"))
      claude_help.get("claude")
      claude_help._reset()
      assert.are.same({ state = "unread" }, claude_help.status("claude"))
    end)
  end)
end)
