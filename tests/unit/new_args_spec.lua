require("tests.busted_setup")

describe("new_args", function()
  local new_args = require("claudinho.new_args")
  local claude_help = require("claudinho.claude_help")
  local root = require("pl.path").abspath(debug.getinfo(1, "S").source:sub(2)):match("^(.*)/tests/unit/[^/]+$")

  local help

  setup(function()
    local file = assert(io.open(root .. "/tests/fixtures/claude_help/2.1.332.txt", "r"))
    local text = file:read("*a")
    file:close()
    help = assert(claude_help.parse(text))
  end)

  ---@param words string[]
  ---@return string[]|nil, string|nil
  local function validate(words)
    return new_args.validate(words, help)
  end

  ---@param words string[]
  ---@param message string
  local function refused(words, message)
    local args, err = new_args.validate(words, help)
    assert.is_nil(args)
    assert.equal(message, err)
  end

  describe("validate", function()
    it("accepts the empty list", function()
      assert.same({}, validate({}))
    end)

    it("accepts a required value in both forms", function()
      assert.same({ "--model", "sonnet" }, validate({ "--model", "sonnet" }))
      assert.same({ "--model=sonnet" }, validate({ "--model=sonnet" }))
    end)

    it("keeps the value as typed", function()
      assert.same({ "--model", "opus[1m]" }, validate({ "--model", "opus[1m]" }))
      assert.same({ "--append-system-prompt", "be brief" }, validate({ "--append-system-prompt", "be brief" }))
    end)

    it("accepts a short name and an alias", function()
      assert.same({ "-n", "nome" }, validate({ "-n", "nome" }))
      assert.same({ "--allowedTools", "Read" }, validate({ "--allowedTools", "Read" }))
    end)

    it("accepts a flag without value", function()
      assert.same({ "--verbose" }, validate({ "--verbose" }))
    end)

    it("accepts a list value up to the next option", function()
      assert.same({ "--add-dir", "a", "b", "--verbose" }, validate({ "--add-dir", "a", "b", "--verbose" }))
      assert.same({ "--add-dir=a", "b" }, validate({ "--add-dir=a", "b" }))
    end)

    it("accepts an optional value only when it does not start with a dash", function()
      assert.same({ "--debug", "api", "--verbose" }, validate({ "--debug", "api", "--verbose" }))
      assert.same({ "--debug", "--verbose" }, validate({ "--debug", "--verbose" }))
      assert.same({ "--debug=api" }, validate({ "--debug=api" }))
    end)

    it("accepts a value that starts with a dash after =", function()
      assert.same({ "--append-system-prompt=-x" }, validate({ "--append-system-prompt=-x" }))
    end)

    it("accepts a lone dash as a value", function()
      assert.same({ "--append-system-prompt", "-" }, validate({ "--append-system-prompt", "-" }))
    end)

    it("accepts the hidden-in-spec options the help lists", function()
      assert.same({ "--remote-control" }, validate({ "--remote-control" }))
    end)

    it("refuses an unknown option, as typed", function()
      refused({ "--foo" }, "unknown option '--foo'")
      refused({ "--foo=bar" }, "unknown option '--foo=bar'")
      refused({ "--enable-auto-mode" }, "unknown option '--enable-auto-mode'")
    end)

    it("refuses a short name that is not exactly -x", function()
      refused({ "-nnome" }, "unknown option '-nnome'")
      refused({ "-xy" }, "unknown option '-xy'")
      refused({ "-n=nome" }, "unknown option '-n=nome'")
    end)

    it("refuses a loose word", function()
      refused({ "hello" }, "'hello' is not an option")
      refused({ "--model", "sonnet", "hello" }, "'hello' is not an option")
      refused({ "-" }, "'-' is not an option")
      refused({ "--" }, "'--' is not an option")
    end)

    it("refuses the reserved options with the reason", function()
      local resume = "new always starts a new conversation; tab-restart resumes one"
      refused({ "--resume=x" }, "--resume can't be used with new (" .. resume .. ")")
      refused({ "-c" }, "-c can't be used with new (" .. resume .. ")")
      refused({ "--session-id", "x" }, "--session-id can't be used with new (" .. resume .. ")")
      refused({
        "--settings",
        '{"x":1}',
      }, "--settings can't be used with new (the plugin passes the session's own settings file)")
      refused({ "--ide" }, "--ide can't be used with new (the tab already connects to its own Neovim server)")
      refused({
        "-p",
      }, "-p can't be used with new (it answers and exits without opening the Claude TUI)")
      refused({ "--bg" }, "--bg can't be used with new (the session would run outside the tab's terminal)")
      refused({ "--tmux" }, "--tmux can't be used with new (the session would run outside the tab's terminal)")
      refused({ "--version" }, "--version can't be used with new (it prints and exits)")
      refused({
        "--bare",
      }, "--bare can't be used with new (Claude does not connect to Neovim in bare mode)")
    end)

    it("accepts --remote-control and --safe-mode-like options that are not reserved", function()
      assert.is_nil(new_args.RESERVED["--remote-control"])
      assert.is_nil(new_args.RESERVED["--safe-mode"])
    end)

    it("refuses an alias of a reserved option", function()
      local _, err = validate({ "--background" })
      assert.matches("^%-%-background can't be used with new", err)
    end)

    it("refuses a missing value", function()
      refused({ "--model" }, "option '--model <model>' argument missing")
      refused({ "--model=" }, "option '--model <model>' argument missing")
      refused({ "--model", "--effort", "high" }, "option '--model <model>' argument missing")
      refused({ "-n" }, "option '--name <name>' argument missing")
      refused({ "--add-dir" }, "option '--add-dir <directories...>' argument missing")
      refused({ "--add-dir", "--verbose" }, "option '--add-dir <directories...>' argument missing")
      refused({ "--debug=" }, "option '--debug [filter]' argument missing")
    end)

    it("refuses a value for a flag without value", function()
      refused({ "--verbose=1" }, "option '--verbose' takes no value")
    end)

    it("checks the choices byte by byte", function()
      local message = "option '--permission-mode <mode>' argument '%s' is invalid. "
        .. "Allowed choices are acceptEdits, auto, bypassPermissions, manual, dontAsk, plan."
      refused({ "--permission-mode", "foo" }, message:format("foo"))
      refused({ "--permission-mode", "Plan" }, message:format("Plan"))
      refused({ "--permission-mode=foo" }, message:format("foo"))
      assert.same({ "--permission-mode", "plan" }, validate({ "--permission-mode", "plan" }))
      assert.same({ "--permission-mode", "manual" }, validate({ "--permission-mode", "manual" }))
    end)

    it("accepts the extra values that are not in the help", function()
      assert.same({ "--permission-mode", "default" }, validate({ "--permission-mode", "default" }))
      assert.same({ "--effort", "ultracode" }, validate({ "--effort", "ultracode" }))
    end)

    it("checks --effort against the levels of the help", function()
      assert.same({ "--effort", "xhigh" }, validate({ "--effort", "xhigh" }))
      refused(
        { "--effort", "foo" },
        "option '--effort <level>' argument 'foo' is invalid. Allowed choices are low, medium, high, xhigh, max, ultracode."
      )
    end)

    it("does not check --effort without levels in the help", function()
      local bare = { options = {}, by_name = {} }
      local option = { long = "--effort", names = { "--effort" }, value = "required", placeholder = "<level>" }
      bare.by_name["--effort"] = option
      assert.same({ "--effort", "foo" }, new_args.validate({ "--effort", "foo" }, bare))
    end)

    it("does not check the value of --model", function()
      assert.same({ "--model", "anything-at-all" }, validate({ "--model", "anything-at-all" }))
    end)

    it("stops at the first failure", function()
      refused({ "--foo", "hello" }, "unknown option '--foo'")
    end)

    describe("deduplication", function()
      it("keeps the last --model, in its position", function()
        assert.same({ "--model", "b" }, validate({ "--model", "a", "--model", "b" }))
        assert.same({ "--verbose", "--model=b" }, validate({ "--model=a", "--verbose", "--model=b" }))
      end)

      it("keeps one of --permission-mode and --dangerously-skip-permissions", function()
        assert.same(
          { "--dangerously-skip-permissions" },
          validate({ "--permission-mode", "plan", "--dangerously-skip-permissions" })
        )
        assert.same(
          { "--permission-mode", "plan" },
          validate({ "--dangerously-skip-permissions", "--permission-mode", "plan" })
        )
      end)

      it("keeps every occurrence of a repeatable option", function()
        assert.same({ "--add-dir", "a", "--add-dir", "b" }, validate({ "--add-dir", "a", "--add-dir", "b" }))
        assert.same(
          { "--plugin-dir", "A", "--plugin-dir", "B" },
          validate({ "--plugin-dir", "A", "--plugin-dir", "B" })
        )
      end)

      it("keeps every occurrence of a flag", function()
        assert.same({ "--verbose", "--verbose" }, validate({ "--verbose", "--verbose" }))
      end)

      it("treats an alias as the same option", function()
        assert.same({ "--name", "b" }, validate({ "-n", "a", "--name", "b" }))
      end)
    end)

    describe("reduced (without help)", function()
      ---@param words string[]
      local function reduced(words)
        return new_args.validate(words, nil)
      end

      it("refuses the reserved options", function()
        local _, err = reduced({ "--resume" })
        assert.matches("^%-%-resume can't be used with new", err)
        _, err = reduced({ "-c" })
        assert.matches("^%-c can't be used with new", err)
        _, err = reduced({ "--bare" })
        assert.matches("^%-%-bare can't be used with new", err)
      end)

      it("refuses a loose word only in the first position", function()
        local args, err = reduced({ "hello" })
        assert.is_nil(args)
        assert.equal("'hello' is not an option", err)
        assert.same({ "--foo", "hello" }, reduced({ "--foo", "hello" }))
      end)

      it("requires the value of the three known options", function()
        local _, err = reduced({ "--model" })
        assert.equal("option '--model <model>' argument missing", err)
        _, err = reduced({ "--effort" })
        assert.equal("option '--effort <level>' argument missing", err)
        _, err = reduced({ "--permission-mode", "--verbose" })
        assert.equal("option '--permission-mode <mode>' argument missing", err)
      end)

      it("does not check the value of --permission-mode", function()
        assert.same({ "--permission-mode", "foo" }, reduced({ "--permission-mode", "foo" }))
        assert.same({ "--permission-mode=Plan" }, reduced({ "--permission-mode=Plan" }))
      end)

      it("does not check the value of --effort", function()
        assert.same({ "--effort", "foo" }, reduced({ "--effort", "foo" }))
      end)

      it("refuses a single-dash word longer than two characters, as when the help was read", function()
        for _, word in ipairs({ "-cp", "-r<id>", "-nname", "-cp=x" }) do
          local args, err = reduced({ word })
          assert.is_nil(args)
          assert.equals(("unknown option '%s'"):format(word), err)
        end
        assert.same({ "-n", "x" }, reduced({ "-n", "x" }))
        assert.same({ "--foo", "-" }, reduced({ "--foo", "-" }))
      end)

      it("passes an unknown option", function()
        assert.same({ "--foo", "--bar=1" }, reduced({ "--foo", "--bar=1" }))
      end)

      it("deduplicates only the four known options", function()
        assert.same({ "--model", "b" }, reduced({ "--model", "a", "--model", "b" }))
        assert.same(
          { "--dangerously-skip-permissions" },
          reduced({ "--permission-mode", "plan", "--dangerously-skip-permissions" })
        )
        assert.same({ "--foo", "a", "--foo", "b" }, reduced({ "--foo", "a", "--foo", "b" }))
      end)
    end)
  end)

  describe("strip", function()
    ---@param argv string[]
    ---@param args string[]
    local function strip(argv, args)
      return new_args.strip(argv, args, help)
    end

    it("replaces --model of the terminal_cmd", function()
      assert.same({ "claude" }, strip({ "claude", "--model", "opus" }, { "--model", "sonnet" }))
      assert.same({ "claude", "--verbose" }, strip({ "claude", "--model=opus", "--verbose" }, { "--model", "sonnet" }))
    end)

    it("removes both mode options when the mode is set again", function()
      assert.same({ "claude" }, strip({ "claude", "--dangerously-skip-permissions" }, { "--permission-mode", "plan" }))
      assert.same({ "claude" }, strip({ "claude", "--permission-mode", "plan" }, { "--dangerously-skip-permissions" }))
    end)

    it("removes a repeatable option of the terminal_cmd too", function()
      assert.same(
        { "claude", "--model", "opus" },
        strip({ "claude", "--add-dir", "../a", "--model", "opus" }, { "--add-dir", "../b" })
      )
    end)

    it("removes every name of the entry", function()
      assert.same({ "claude" }, strip({ "claude", "--allowedTools", "Read" }, { "--allowed-tools", "Edit" }))
      assert.same({ "claude" }, strip({ "claude", "--allowed-tools", "Read", "Write" }, { "--allowedTools", "Edit" }))
    end)

    it("removes a short name", function()
      assert.same({ "claude", "--verbose" }, strip({ "claude", "-n", "x", "--verbose" }, { "--name", "y" }))
      assert.same({ "claude" }, strip({ "claude", "--name", "x" }, { "-n", "y" }))
    end)

    it("takes the next word of a required option whatever it is", function()
      assert.same({ "claude", "--debug" }, strip({ "claude", "--model", "--verbose", "--debug" }, { "--model", "a" }))
    end)

    it("takes the next word of an optional option only when it is not an option", function()
      assert.same({ "claude", "--verbose" }, strip({ "claude", "--debug", "--verbose" }, { "--debug=api" }))
      assert.same({ "claude", "--verbose" }, strip({ "claude", "--debug", "api", "--verbose" }, { "--debug=x" }))
    end)

    it("takes a list up to the next option", function()
      assert.same(
        { "claude", "--verbose" },
        strip({ "claude", "--add-dir", "a", "b", "--verbose" }, { "--add-dir", "c" })
      )
      assert.same({ "claude" }, strip({ "claude", "--add-dir=a", "b" }, { "--add-dir", "c" }))
      assert.same(
        { "claude", "--model", "opus" },
        strip({ "claude", "--add-dir=../a", "../b", "--model", "opus" }, { "--add-dir", "../c" })
      )
    end)

    it("leaves the terminal_cmd as is when args set nothing it has", function()
      assert.same({ "claude", "--model", "opus" }, strip({ "claude", "--model", "opus" }, { "--verbose" }))
    end)

    it("never removes the program", function()
      assert.same({ "--model" }, strip({ "--model", "--model", "x" }, { "--model", "a" }))
    end)

    it("does not change the argument", function()
      local argv = { "claude", "--model", "opus" }
      strip(argv, { "--model", "sonnet" })
      assert.same({ "claude", "--model", "opus" }, argv)
    end)

    it("without help removes only the four known names", function()
      assert.same(
        { "claude", "--verbose" },
        new_args.strip({ "claude", "--model", "a", "--verbose" }, { "--model", "b" }, nil)
      )
      assert.same({ "claude", "--name", "x" }, new_args.strip({ "claude", "--name", "x" }, { "--name", "y" }, nil))
      assert.same(
        { "claude" },
        new_args.strip({ "claude", "--dangerously-skip-permissions" }, { "--permission-mode", "plan" }, nil)
      )
    end)
  end)

  describe("start_mode and mode_warning", function()
    it("reads --permission-mode in both forms", function()
      assert.equal("plan", new_args.start_mode({ "--permission-mode", "plan" }))
      assert.equal("dontAsk", new_args.start_mode({ "--permission-mode=dontAsk" }))
    end)

    it("reads the bypass flag", function()
      assert.equal("bypassPermissions", new_args.start_mode({ "--dangerously-skip-permissions" }))
    end)

    it("takes the last occurrence", function()
      assert.equal("plan", new_args.start_mode({ "--dangerously-skip-permissions", "--permission-mode", "plan" }))
      assert.equal(
        "bypassPermissions",
        new_args.start_mode({ "--permission-mode=plan", "--dangerously-skip-permissions" })
      )
    end)

    it("is nil without a mode", function()
      assert.is_nil(new_args.start_mode({ "--model", "sonnet" }))
      assert.is_nil(new_args.start_mode({}))
    end)

    it("ignores --allow-dangerously-skip-permissions", function()
      assert.is_nil(new_args.start_mode({ "--allow-dangerously-skip-permissions" }))
      assert.is_nil(new_args.mode_warning(2, { "--allow-dangerously-skip-permissions" }))
    end)

    it("warns for bypassPermissions", function()
      local text = "Claude 3 started in bypassPermissions mode: every tool runs without asking"
      assert.equal(text, new_args.mode_warning(3, { "--permission-mode", "bypassPermissions" }))
      assert.equal(text, new_args.mode_warning(3, { "--dangerously-skip-permissions" }))
    end)

    it("warns for dontAsk", function()
      assert.equal(
        "Claude 1 started in dontAsk mode: every tool that would ask is denied",
        new_args.mode_warning(1, { "--permission-mode=dontAsk" })
      )
    end)

    it("does not warn for the other modes", function()
      assert.is_nil(new_args.mode_warning(1, { "--permission-mode", "acceptEdits" }))
      assert.is_nil(new_args.mode_warning(1, { "--permission-mode", "plan" }))
      assert.is_nil(new_args.mode_warning(1, {}))
    end)
  end)

  describe("complete", function()
    local models = {
      { name = "Opus", value = "opus" },
      { name = "Opus 1M", value = "opus[1m]" },
      { name = "Again", value = "opus" },
      { name = "Spaced", value = "my model" },
      { name = "Sonnet", value = "sonnet" },
    }

    it("lists the three main options first, then the others in help order, without the reserved", function()
      local list = new_args.complete("", {}, help, models)
      assert.same({ "--model", "--effort", "--permission-mode" }, { list[1], list[2], list[3] })
      assert.equal("--add-dir", list[4])
      for _, name in ipairs(list) do
        assert.is_nil(new_args.RESERVED[name], name)
      end
    end)

    it("does not list aliases or short names", function()
      local list = new_args.complete("", {}, help, models)
      local seen = {}
      for _, name in ipairs(list) do
        seen[name] = true
      end
      assert.is_true(seen["--allowed-tools"])
      assert.is_nil(seen["--allowedTools"])
      assert.is_nil(seen["-n"])
      assert.is_true(seen["--name"])
    end)

    it("does not list the options already on the line, in any form", function()
      local list = new_args.complete("", { "--model", "sonnet", "--effort=low", "-n", "x" }, help, models)
      assert.equal("--permission-mode", list[1])
      for _, name in ipairs(list) do
        assert.not_equal("--model", name)
        assert.not_equal("--effort", name)
      end
    end)

    it("filters by the prefix", function()
      assert.same({ "--permission-mode", "--permission-prompts" }, new_args.complete("--perm", {}, help, models))
      assert.same({ "--model" }, new_args.complete("--mo", {}, help, models))
    end)

    it("lists the models after --model, without repeated and with space", function()
      assert.same({ "opus", "opus[1m]", "sonnet" }, new_args.complete("", { "--model" }, help, models))
      assert.same({ "opus", "opus[1m]" }, new_args.complete("op", { "--model" }, help, models))
    end)

    it("lists the models after an alias of --model", function()
      local alias = { options = {}, by_name = {} }
      local entry = { long = "--model", names = { "-m", "--model" }, value = "required", placeholder = "<model>" }
      alias.by_name["-m"], alias.by_name["--model"] = entry, entry
      assert.same({ "sonnet" }, new_args.complete("so", { "-m" }, alias, models))
    end)

    it("lists the levels and ultracode after --effort", function()
      assert.same(
        { "low", "medium", "high", "xhigh", "max", "ultracode" },
        new_args.complete("", { "--effort" }, help, models)
      )
    end)

    it("lists the choices after --permission-mode, with manual and without default", function()
      assert.same(
        { "acceptEdits", "auto", "bypassPermissions", "manual", "dontAsk", "plan" },
        new_args.complete("", { "--permission-mode" }, help, models)
      )
    end)

    it("completes the value after =, with the prefix of the word", function()
      assert.same({ "--model=opus", "--model=opus[1m]" }, new_args.complete("--model=op", {}, help, models))
      assert.same({ "--effort=max" }, new_args.complete("--effort=ma", {}, help, models))
      assert.same({ "--permission-mode=plan" }, new_args.complete("--permission-mode=p", {}, help, models))
    end)

    it("offers nothing as the value of another option", function()
      assert.same({}, new_args.complete("", { "--add-dir" }, help, models))
      assert.same({}, new_args.complete("", { "--name" }, help, models))
      assert.same({}, new_args.complete("x", { "--append-system-prompt" }, help, models))
    end)

    it("offers the options after an option value that starts with a dash", function()
      local list = new_args.complete("--ve", { "--add-dir" }, help, models)
      assert.same({ "--verbose" }, list)
    end)

    it("offers the options after a flag or a complete value", function()
      assert.equal("--model", new_args.complete("", { "--verbose" }, help, models)[1])
      assert.equal("--effort", new_args.complete("", { "--model", "sonnet" }, help, models)[1])
    end)

    describe("without help", function()
      it("lists only the three main options", function()
        assert.same({ "--model", "--effort", "--permission-mode" }, new_args.complete("", {}, nil, models))
        assert.same({ "--effort", "--permission-mode" }, new_args.complete("", { "--model", "x" }, nil, models))
      end)

      it("lists the values of the fallback", function()
        assert.same(
          { "low", "medium", "high", "xhigh", "max", "ultracode" },
          new_args.complete("", { "--effort" }, nil, models)
        )
        assert.same(
          { "acceptEdits", "auto", "bypassPermissions", "manual", "dontAsk", "plan" },
          new_args.complete("", { "--permission-mode" }, nil, models)
        )
        assert.same({ "opus", "opus[1m]", "sonnet" }, new_args.complete("", { "--model" }, nil, models))
        assert.same({ "--effort=low" }, new_args.complete("--effort=lo", {}, nil, models))
      end)
    end)

    it("handles no models", function()
      assert.same({}, new_args.complete("", { "--model" }, help, nil))
    end)
  end)
end)
