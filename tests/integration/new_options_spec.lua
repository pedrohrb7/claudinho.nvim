-- Success criteria of `:Claudinho new [options]` (aba-com-opcoes): the real plugin, a TUI stub as the Claude command
-- (tests/bin/claude_tui.lua answers `--help` with the measured output of Claude Code 2.1.332, records its own argv and
-- can end at start or on a key):
--   * the options reach the command of the tab, in order, and replace the ones of `terminal_cmd`;
--   * an invalid line opens nothing: no tab, buffer, lock file or settings file, and an error says why;
--   * a Claude that ends before it is ready makes the tab go away (`new`) or stay `[exited]` (`tab-restart`), with the
--     text it printed in the error;
--   * a tab restarted keeps its options and resumes its session; the mode warnings come out at both starts.
-- Under busted's mock vim it is pending; scripts/run_integration_tests_individually.sh runs it in Neovim.
if vim == nil or vim.fn.has("nvim") ~= 1 or (vim.uv or vim.loop) == nil or vim.wait == nil or vim.system == nil then
  describe("criteria: new with options", function()
    pending("needs a real Neovim")
  end)
  return
end

describe("criteria: new with options", function()
  local criteria = require("tests.helpers.criteria")
  local http_post = require("tests.helpers.http_post")
  local tui_stub = require("tests.helpers.tui_stub")

  -- M9 of the spec: the text of a `claude` that refuses an option, as the stub prints it.
  local M9 = "error: option '--autocompact <auto|tokens>' argument '5' is invalid. "
    .. "It must be 'auto', or at least 100k (e.g. 500k, 200000, or 200 as shorthand)"
  -- A stub that ends when it receives `bye`, as a Claude that the user quits, so `tab-restart` accepts its tab.
  local QUIT_SCRIPT = { screen = "2.1.328/start_no_suggestion", on = { ["bye\r"] = { exit = 0 } } }
  local SESSION_ID = "123e4567-e89b-12d3-a456-426614174000"

  local saved = {}
  local ctx, dir, notices

  ---Start the plugin with the TUI stub as the Claude command.
  ---@param opts { cmd_suffix: string|nil, env: table|nil, script: table|nil, config: table|nil }|nil
  local function start(opts)
    opts = opts or {}
    dir = tui_stub.new_dir()
    local env = vim.tbl_extend("force", { CLAUDINHO_TUI_DIR = dir }, opts.env or {})
    if opts.script then
      local path = dir .. "/script.json"
      local file = assert(io.open(path, "wb"))
      file:write(vim.json.encode(opts.script))
      file:close()
      env.CLAUDINHO_TUI_SCRIPT = path
    end
    ctx = criteria.start(vim.tbl_deep_extend("force", {
      terminal_cmd = tui_stub.cmd() .. (opts.cmd_suffix or ""),
      window = { layout = "right", right = { width = 0.8 } },
      env = env,
    }, opts.config or {}))
  end

  ---Run `:Claudinho <line>` through the command module.
  ---@param line string
  local function run(line)
    require("claudinho.commands").run({
      args = line,
      fargs = vim.split(line, "%s+", { trimempty = true }),
      bang = false,
    })
  end

  ---@param test fun(): any
  ---@param timeout_ms integer|nil
  ---@return boolean
  local function wait_for(test, timeout_ms)
    return vim.wait(timeout_ms or 5000, test, 10)
  end

  ---@param tab ClaudinhoSession
  ---@return string[] argv What the stub of the tab was started with
  local function argv_of(tab)
    assert.is_true(
      wait_for(function()
        return tui_stub.argv(dir, tab.lock_port) ~= nil
      end),
      "the stub of the tab recorded no argv"
    )
    return tui_stub.argv(dir, tab.lock_port)
  end

  ---@param tab ClaudinhoSession
  ---@return string[] words The argv without `--settings <file>`
  local function without_settings(tab)
    local words = argv_of(tab)
    local index = vim.fn.index(words, "--settings")
    assert.is_true(index >= 0, "no --settings in " .. vim.inspect(words))
    assert.matches("%.claudinho%-%d+%.json$", words[index + 2])
    table.remove(words, index + 1)
    table.remove(words, index + 1)
    return words
  end

  ---@return integer[]
  local function tab_numbers()
    return ctx.sessions.numbers()
  end

  ---@return integer count Buffers that belong to a tab
  local function tab_buffers()
    local count = 0
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.b[buf].claudinho_session ~= nil then
        count = count + 1
      end
    end
    return count
  end

  ---@return integer count Settings files of the tabs in the temporary folder
  local function settings_files()
    local folder = vim.fn.fnamemodify(vim.fn.tempname(), ":h")
    return #vim.fn.glob(folder .. "/*.claudinho-*.json", false, true)
  end

  ---@param pattern string
  ---@param level integer|nil
  ---@return string|nil msg The first notice that holds the plain text
  local function notice(pattern, level)
    for _, n in ipairs(notices) do
      if n.msg:find(pattern, 1, true) and (level == nil or n.level == level) then
        return n.msg
      end
    end
    return nil
  end

  ---Make the next starts of the stub end at once with a code and a text.
  ---@param code integer
  ---@param text string|nil
  local function make_stub_exit(code, text)
    local env = require("claudinho.config").current().env
    env.CLAUDINHO_TUI_EXIT = tostring(code)
    env.CLAUDINHO_TUI_EXIT_TEXT = text
  end

  ---Make the stub of a tab quit and wait until the tab is `[exited]`.
  ---@param tab ClaudinhoSession
  local function quit(tab)
    -- Until the stub has drawn its prompt its terminal may not be raw yet, and the line discipline would turn the Enter
    -- into a newline.
    assert.is_true(
      wait_for(function()
        local screen = require("claudinho.sources.tui_screen").read(tab.buf)
        return tab.watch == nil and screen ~= nil and screen.prompt ~= nil
      end),
      "the stub never drew its prompt"
    )
    vim.api.nvim_chan_send(tab.job, "bye\r")
    assert.is_true(
      wait_for(function()
        return tab.state == "exited"
      end),
      "the stub did not quit"
    )
  end

  ---POST a statusline body to a tab, as its relay does, and wait until the tab holds its session id.
  ---@param tab ClaudinhoSession
  local function give_session_id(tab)
    local body = vim.json.encode({ session_id = SESSION_ID, model = { id = "m", display_name = "M" } })
    local result = http_post.post(tab.lock_port, "/claudinho/statusline", body, { ["X-Claudinho-Token"] = tab.token })
    assert.equals(204, result.status)
    assert.is_true(wait_for(function()
      return tab.data.session_id == SESSION_ID
    end))
  end

  before_each(function()
    saved.columns, saved.lines, saved.notify = vim.o.columns, vim.o.lines, vim.notify
    vim.o.columns, vim.o.lines = 120, 40
    notices = {}
    vim.notify = function(msg, level)
      table.insert(notices, { msg = msg, level = level })
    end
  end)

  after_each(function()
    vim.notify = saved.notify
    criteria.stop(ctx)
    ctx = nil
    tui_stub.remove_dir(dir)
    dir = nil
    vim.o.columns, vim.o.lines = saved.columns, saved.lines
  end)

  describe("the command of the tab", function()
    it("holds the options of the line and none of the terminal_cmd ones they replace", function()
      start({ cmd_suffix = " --model opus" })
      run("new --model sonnet --effort medium --permission-mode plan")

      local tab = ctx.sessions.state.tabs[1]
      assert.is_not_nil(tab)
      assert.are.same({ "--model", "sonnet", "--effort", "medium", "--permission-mode", "plan" }, without_settings(tab))
      assert.are.same(
        {},
        vim.tbl_filter(function(n)
          return n.level == vim.log.levels.ERROR
        end, notices)
      )
    end)

    it("replaces the `--model=opus` form of the terminal_cmd as well", function()
      start({ cmd_suffix = " --model=opus" })
      run("new --model sonnet")

      assert.are.same({ "--model", "sonnet" }, without_settings(ctx.sessions.state.tabs[1]))
    end)

    it("keeps the whole terminal_cmd for a tab opened without options", function()
      start({ cmd_suffix = " --model opus" })
      run("new")

      assert.are.same({ "--model", "opus" }, without_settings(ctx.sessions.state.tabs[1]))
    end)

    it("gives each of two tabs its own options", function()
      start()
      run("new --model sonnet")
      run("new --effort high --permission-mode plan")

      local first, second = ctx.sessions.state.tabs[1], ctx.sessions.state.tabs[2]
      assert.are.same({ "--model", "sonnet" }, without_settings(first))
      assert.are.same({ "--effort", "high", "--permission-mode", "plan" }, without_settings(second))
    end)
  end)

  describe("an invalid line", function()
    local cases = {
      "new --permission-mode foo",
      "new --effort foo",
      "new --foo",
      "new --model",
      "new hello",
      "new --resume x",
      "new --bare",
    }

    for _, line in ipairs(cases) do
      it("opens nothing for `" .. line .. "`", function()
        start()
        local settings_before = settings_files()
        local buffers_before = tab_buffers()

        run(line)

        assert.are.same({}, tab_numbers())
        assert.equals(buffers_before, tab_buffers())
        assert.are.same({}, criteria.lock_files(ctx.env.lock_dir))
        assert.equals(settings_before, settings_files())
        assert.are.same({}, tui_stub.ports(dir))
        assert.is_not_nil(notice("[Claudinho] new: ", vim.log.levels.ERROR), vim.inspect(notices))
      end)
    end
  end)

  describe("a Claude that ends before it is ready", function()
    it("takes its tab away when it exits 1 at start, with the text it printed", function()
      start({ env = { CLAUDINHO_TUI_EXIT = "1", CLAUDINHO_TUI_EXIT_TEXT = M9 } })
      local settings_before = settings_files()

      run("new --autocompact 5")

      assert.is_true(wait_for(function()
        return notice("claude did not start", vim.log.levels.ERROR) ~= nil
      end))
      assert.is_true(
        notice("claude did not start", vim.log.levels.ERROR):find(M9, 1, true) ~= nil,
        vim.inspect(notices)
      )
      assert.is_true(notice("[Claudinho] new: claude did not start: ", vim.log.levels.ERROR) ~= nil)
      assert.are.same({}, tab_numbers())
      assert.equals(0, tab_buffers())
      assert.are.same({}, criteria.lock_files(ctx.env.lock_dir))
      assert.equals(settings_before, settings_files())
    end)

    it("gives the number back and returns to the tab that was active", function()
      start()
      run("new")
      local first = ctx.sessions.state.tabs[1]
      make_stub_exit(1, M9)

      run("new --autocompact 5")

      assert.is_true(wait_for(function()
        return ctx.sessions.state.tabs[2] == nil and notice("claude did not start") ~= nil
      end))
      assert.are.same({ 1 }, tab_numbers())
      assert.equals(1, ctx.sessions.state.active)
      assert.equals("running", first.state)
      assert.equals(1, #criteria.lock_files(ctx.env.lock_dir))
    end)

    it("takes its tab away when it exits from the trust dialog, and receives no byte before", function()
      start({ script = { screen = "2.1.329/trust_folder", on = { ["\r"] = { exit = 1 } } } })

      run("new --model sonnet")
      local tab = ctx.sessions.state.tabs[1]
      assert.is_not_nil(tab)
      local port = tab.lock_port
      assert.is_true(wait_for(function()
        return tui_stub.argv(dir, port) ~= nil
      end))
      -- Until the stub drew the dialog its terminal may not be raw yet, and the line discipline would turn the Enter
      -- into a newline.
      assert.is_true(
        wait_for(function()
          for _, line in ipairs(vim.api.nvim_buf_get_lines(tab.buf, 0, -1, false)) do
            if line:find("Yes, I trust this folder", 1, true) then
              return true
            end
          end
          return false
        end),
        "the stub never drew the trust dialog"
      )

      -- The dialog stays open as long as the user wants: no sign of readiness, so nothing is sent and the tab stays.
      vim.wait(600, function()
        return false
      end, 10)
      assert.equals("", tui_stub.received(dir, port))
      assert.are.same({ 1 }, tab_numbers())

      vim.api.nvim_chan_send(tab.job, "\r")

      assert.is_true(wait_for(function()
        return #tab_numbers() == 0
      end))
      assert.is_not_nil(notice("claude did not start", vim.log.levels.ERROR), vim.inspect(notices))
      assert.equals(0, tab_buffers())
      assert.are.same({}, criteria.lock_files(ctx.env.lock_dir))
    end)

    it("leaves the tab [exited] when it ends after it drew its prompt", function()
      start({ script = { screen = "2.1.328/start_no_suggestion", on = { ["bye\r"] = { exit = 1 } } } })

      run("new --model sonnet")
      local tab = ctx.sessions.state.tabs[1]
      quit(tab)
      assert.are.same({ 1 }, tab_numbers())
      assert.is_nil(notice("claude did not start"), vim.inspect(notices))
    end)
  end)

  describe("tab-restart", function()
    it("starts the command again with the session to resume and the options", function()
      start({ cmd_suffix = " --model opus", script = QUIT_SCRIPT })
      run("new --model sonnet --effort medium")
      local tab = ctx.sessions.state.tabs[1]
      give_session_id(tab)
      -- A model chosen in the TUI later changes nothing the restart uses.
      vim.api.nvim_chan_send(tab.job, "/model opus\r")
      local old_port = tab.lock_port
      quit(tab)

      run("tab-restart 1")

      assert.is_true(wait_for(function()
        return tab.state == "running" and tab.lock_port ~= old_port
      end))
      assert.are.same({ "--resume=" .. SESSION_ID, "--model", "sonnet", "--effort", "medium" }, without_settings(tab))
    end)

    it("shows the mode warning at the start and at the restart, with notify = false", function()
      start({ script = QUIT_SCRIPT })
      run("new --permission-mode bypassPermissions")
      local warning = "Claude 1 started in bypassPermissions mode: every tool runs without asking"
      assert.is_not_nil(notice(warning, vim.log.levels.WARN), vim.inspect(notices))
      quit(ctx.sessions.state.tabs[1])

      notices = {}
      run("tab-restart 1")

      assert.is_not_nil(notice(warning, vim.log.levels.WARN), vim.inspect(notices))
    end)

    it("leaves the tab [exited] with the error when the restart ends before it is ready", function()
      start({ script = QUIT_SCRIPT })
      run("new --model sonnet")
      local tab = ctx.sessions.state.tabs[1]
      assert.is_true(wait_for(function()
        return tab.watch == nil
      end))
      quit(tab)
      make_stub_exit(1, M9)

      run("tab-restart 1")

      assert.is_true(wait_for(function()
        return notice("[Claudinho] tab-restart: claude did not start: ", vim.log.levels.ERROR) ~= nil
      end))
      assert.is_true(notice("claude did not start", vim.log.levels.ERROR):find(M9, 1, true) ~= nil)
      assert.equals("exited", tab.state)
      assert.are.same({ 1 }, tab_numbers())
      assert.are.same({ "--model", "sonnet" }, tab.open_args)
    end)
  end)
end)
