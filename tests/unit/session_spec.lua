--- One session: the order in which it starts its server, lock file, settings file, buffer and job, how it undoes them
--- when a step fails, what its process gets in its environment, how the status POSTs merge into its data, what it does
--- when the process ends, and restart and close. The server, the lock file, the settings file, the mention queue and
--- the Neovim API are fakes that record what the session asks of them; tests/integration/session_spec.lua runs the real
--- ones.
require("tests.busted_setup")

describe("session", function()
  local SID = "123e4567-e89b-12d3-a456-426614174000"
  local session_module
  local loaded_names = {
    "claudinho.session",
    "claudinho.server.init",
    "claudinho.lockfile",
    "claudinho.session_settings",
    "claudinho.mention_queue",
    "claudinho.sessions",
    "claudinho.diff",
    "claudinho.usage",
    "claudinho.sources.tui_screen",
    "claudinho.user_statusline",
    "claudinho.sources.relay",
  }
  local saved_loaded, restore_list
  local log, state, config, sessions_calls, server_opts

  ---Replace tbl[key] until after_each.
  local function stub(tbl, key, value)
    table.insert(restore_list, { tbl, key, tbl[key] })
    tbl[key] = value
  end

  local function index_of(name)
    for i, entry in ipairs(log) do
      if entry == name then
        return i
      end
    end
    return nil
  end

  before_each(function()
    saved_loaded, restore_list = {}, {}
    for _, name in ipairs(loaded_names) do
      saved_loaded[name] = package.loaded[name]
      package.loaded[name] = nil
    end
    log = {}
    sessions_calls = {}
    server_opts = nil
    state = {
      executable = 1,
      job = 77,
      jobstart_raises = nil,
      server_start = { true, 41234 },
      lock_create = { true, "/tmp/ide/41234.lock" },
      settings_write = "/tmp/nvim.x/0.claudinho-1.json",
      next_buf = 10,
      valid_bufs = {},
      jobstart_calls = {},
      chain_locks_removed = {},
      deleted_bufs = {},
      windows = {},
      autocmds = {},
      stopinsert = 0,
      read_bufs = {},
      usage_updates = {},
      deferred = {},
    }
    config = { port_range = { min = 20000, max = 40000 }, env = {} }

    -- The screen reader and the usage value are fakes too; `state.screen` is what the next reading returns.
    package.loaded["claudinho.sources.tui_screen"] = {
      read = function(buf)
        table.insert(log, "screen.read")
        state.read_bufs[#state.read_bufs + 1] = buf
        if state.read_raises then
          error("boom")
        end
        return state.screen
      end,
    }
    package.loaded["claudinho.usage"] = {
      update = function(value)
        state.usage_updates[#state.usage_updates + 1] = value
        return state.usage_changed
      end,
    }

    -- The fake server instance, lock file, settings file and queue.
    local Server = {}
    Server.__index = Server
    function Server:start(cfg, token)
      table.insert(log, "server.start")
      self.config, self.token = cfg, token
      state.server_start_token = token
      if state.server_start[1] then
        self.port = state.server_start[2]
      end
      return state.server_start[1], state.server_start[2]
    end
    function Server:stop()
      table.insert(log, "server.stop")
      return true
    end
    function Server:drain(ms)
      table.insert(log, "server.drain")
      state.drain_ms = ms
      return true
    end
    function Server:get_status()
      return { clients = state.clients or {} }
    end
    package.loaded["claudinho.server.init"] = {
      new = function(opts)
        server_opts = opts
        state.server = setmetatable({}, Server)
        return state.server
      end,
    }
    package.loaded["claudinho.lockfile"] = {
      generate_auth_token = function()
        return "0123456789abcdef0123456789abcdef"
      end,
      get_workspace_folders = function(cwd)
        return { cwd, "/lsp/folder" }
      end,
      create = function(port, token, opts)
        table.insert(log, "lock.create")
        state.lock_args = { port = port, token = token, opts = opts }
        return state.lock_create[1], state.lock_create[2]
      end,
      remove = function(port)
        table.insert(log, "lock.remove")
        state.lock_removed = port
        return true
      end,
    }
    package.loaded["claudinho.sources.relay"] = {
      remove_lock = function(port)
        table.insert(state.chain_locks_removed, port)
      end,
    }
    package.loaded["claudinho.session_settings"] = {
      write = function(session)
        table.insert(log, "settings.write")
        if state.settings_write then
          session.settings_path = state.settings_write
          return state.settings_write
        end
        return nil, "disk full"
      end,
      remove = function(session)
        table.insert(log, "settings.remove")
        session.settings_path = nil
        return true
      end,
    }
    package.loaded["claudinho.mention_queue"] = {
      new = function(opts)
        local queue = { opts = opts, opened = 0, cleared = 0 }
        function queue:on_open()
          self.opened = self.opened + 1
        end
        function queue:clear()
          self.cleared = self.cleared + 1
        end
        state.queues = state.queues or {}
        table.insert(state.queues, queue)
        return queue
      end,
    }
    package.loaded["claudinho.sessions"] = {
      on_change = function(session)
        table.insert(sessions_calls, { "on_change", session })
      end,
      on_exit = function(session)
        table.insert(sessions_calls, { "on_exit", session })
      end,
      on_connect = function(session, client)
        table.insert(sessions_calls, { "on_connect", session, client })
      end,
      on_start_failed = function(session, info)
        table.insert(sessions_calls, { "on_start_failed", session, info })
      end,
      reject_waiting = function(session)
        table.insert(sessions_calls, { "reject_waiting", session })
        session.pending_diffs = {}
        return 0
      end,
    }

    -- The fake Neovim API.
    stub(vim.fn, "executable", function()
      return state.executable
    end)
    stub(vim.fn, "getcwd", function()
      return "/work/project"
    end)
    stub(vim.fn, "shellescape", function(text)
      return "'" .. text .. "'"
    end)
    stub(vim.fn, "jobstart", function(cmd, opts)
      table.insert(log, "jobstart")
      table.insert(state.jobstart_calls, { cmd = cmd, opts = opts })
      if state.jobstart_raises then
        error(state.jobstart_raises, 0)
      end
      return state.job
    end)
    stub(vim.fn, "jobstop", function(job)
      table.insert(log, "jobstop")
      state.jobstopped = job
      return 1
    end)
    stub(vim.fn, "jobpid", function()
      return 4242
    end)
    stub(vim.api, "nvim_create_buf", function()
      state.next_buf = state.next_buf + 1
      state.valid_bufs[state.next_buf] = true
      table.insert(log, "buf.create")
      return state.next_buf
    end)
    stub(vim.api, "nvim_buf_is_valid", function(buf)
      return state.valid_bufs[buf] == true
    end)
    stub(vim.api, "nvim_buf_call", function(_, callback)
      return callback()
    end)
    stub(vim.api, "nvim_buf_delete", function(buf)
      table.insert(log, "buf.delete")
      table.insert(state.deleted_bufs, buf)
      state.valid_bufs[buf] = nil
    end)
    stub(vim.api, "nvim_create_augroup", function(name)
      return name
    end)
    stub(vim.api, "nvim_create_autocmd", function(event, opts)
      table.insert(state.autocmds, { event = event, opts = opts })
      return #state.autocmds
    end)
    stub(vim.api, "nvim_list_wins", function()
      local wins = {}
      for win in pairs(state.windows) do
        table.insert(wins, win)
      end
      table.sort(wins)
      return wins
    end)
    stub(vim.api, "nvim_win_get_buf", function(win)
      return state.windows[win]
    end)
    stub(vim.api, "nvim_win_set_buf", function(win, buf)
      table.insert(log, "win.set_buf")
      state.windows[win] = buf
    end)
    stub(vim.api, "nvim_get_current_buf", function()
      return state.current_buf
    end)
    stub(
      vim,
      "bo",
      setmetatable({}, {
        __index = function(tbl, buf)
          local options = {}
          rawset(tbl, buf, options)
          return options
        end,
      })
    )
    stub(
      vim,
      "b",
      setmetatable({}, {
        __index = function(tbl, buf)
          local vars = {}
          rawset(tbl, buf, vars)
          return vars
        end,
      })
    )
    stub(
      vim,
      "cmd",
      setmetatable({
        stopinsert = function()
          state.stopinsert = state.stopinsert + 1
        end,
      }, {
        __call = function() end,
      })
    )
    stub(vim, "env", {})
    stub(vim, "defer_fn", function(fn, ms)
      table.insert(state.deferred, { fn = fn, ms = ms })
    end)

    session_module = require("claudinho.session")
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

  ---A started session, with the log cleared.
  local function started(extra_config)
    for key, value in pairs(extra_config or {}) do
      config[key] = value
    end
    local session = session_module.new(1, config)
    assert.is_true((session_module.start(session)))
    log = {}
    return session
  end

  describe("new", function()
    it("takes the folder of the window and the command from the config", function()
      local session = session_module.new(3, { terminal_cmd = "claude --model opus" })
      assert.equals(3, session.number)
      assert.equals("/work/project", session.cwd)
      assert.equals("claude --model opus", session.base_cmd)
      assert.equals("exited", session.state)
      assert.same({}, session.data)
      assert.same({}, session.pending_diffs)
      assert.is_false(session.closing)
    end)

    it("falls back to claude for a missing or empty command", function()
      assert.equals("claude", session_module.new(1, {}).base_cmd)
      assert.equals("claude", session_module.new(1, { terminal_cmd = "" }).base_cmd)
    end)
  end)

  describe("start", function()
    it("makes the server, the lock file, the settings file, the buffer and the job, in that order", function()
      local session = session_module.new(1, config)
      local ok, err = session_module.start(session)

      assert.is_true(ok)
      assert.is_nil(err)
      assert.same({ "server.start", "lock.create", "settings.write", "buf.create", "jobstart" }, log)
      assert.equals("running", session.state)
      assert.equals(state.server, session.server)
      assert.equals("0123456789abcdef0123456789abcdef", session.token)
      assert.equals(41234, session.lock_port)
      assert.equals("/tmp/nvim.x/0.claudinho-1.json", session.settings_path)
      assert.equals(77, session.job)
      assert.equals(4242, session.pid)
      assert.equals(11, session.buf)
      assert.is_nil(session.exit_code)
    end)

    it("starts the server with the config and the token of the tab", function()
      session_module.start(session_module.new(1, config))
      assert.equals(config, state.server.config)
      assert.equals("0123456789abcdef0123456789abcdef", state.server_start_token)
    end)

    it("writes the lock file of the tab", function()
      session_module.start(session_module.new(2, config))
      assert.equals(41234, state.lock_args.port)
      assert.equals("0123456789abcdef0123456789abcdef", state.lock_args.token)
      assert.equals("Neovim (Claudinho 2)", state.lock_args.opts.ide_name)
      assert.same({ "/work/project", "/lsp/folder" }, state.lock_args.opts.workspace_folders)
    end)

    it("runs the command with --settings and without a shell", function()
      session_module.start(session_module.new(1, config))
      assert.same({ "claude", "--settings", "/tmp/nvim.x/0.claudinho-1.json" }, state.jobstart_calls[1].cmd)
    end)

    it("keeps the arguments of the configured command, bracketed aliases included", function()
      session_module.start(session_module.new(1, { terminal_cmd = "claude --model opus[1m]", env = {} }))
      assert.same(
        { "claude", "--model", "opus[1m]", "--settings", "/tmp/nvim.x/0.claudinho-1.json" },
        state.jobstart_calls[1].cmd
      )
    end)

    it("appends the extra arguments", function()
      local session = session_module.new(1, config)
      session_module.start(session, " --resume 'abc-123'")
      assert.same(
        { "claude", "--settings", "/tmp/nvim.x/0.claudinho-1.json", "--resume", "abc-123" },
        state.jobstart_calls[1].cmd
      )
    end)

    it("checks the first word of the command, not the whole string", function()
      local checked
      vim.fn.executable = function(name)
        checked = name
        return 1
      end
      session_module.start(session_module.new(1, { terminal_cmd = "/opt/bin/claude --flag", env = {} }))
      assert.equals("/opt/bin/claude", checked)
    end)

    it("starts a terminal job in the folder of the session", function()
      local session = session_module.new(1, config)
      session.cwd = "/other/folder"
      session_module.start(session)
      local opts = state.jobstart_calls[1].opts
      assert.is_true(opts.term)
      assert.equals("/other/folder", opts.cwd)
      assert.is_function(opts.on_exit)
    end)

    it("makes a hidden buffer that belongs to the session", function()
      local session = session_module.new(4, config)
      session_module.start(session)
      assert.equals("hide", vim.bo[session.buf].bufhidden)
      assert.equals("claudinho", vim.bo[session.buf].filetype)
      assert.equals(4, vim.b[session.buf].claudinho_session)
    end)

    it("gives the mention queue the server of the tab", function()
      local session = session_module.new(1, config)
      session_module.start(session)
      assert.equals(session.queue, state.queues[1])
      assert.equals(state.server, session.queue.opts.server)
      assert.equals(config, session.queue.opts.config)
    end)

    describe("environment", function()
      it("has the variables of the tab and leaves vim.env alone", function()
        session_module.start(session_module.new(1, config))
        local env = state.jobstart_calls[1].opts.env
        assert.equals("41234", env.CLAUDE_CODE_SSE_PORT)
        assert.equals("true", env.ENABLE_IDE_INTEGRATION)
        assert.equals("true", env.FORCE_CODE_TERMINAL)
        assert.equals("41234", env.CLAUDINHO_PORT)
        assert.equals("0123456789abcdef0123456789abcdef", env.CLAUDINHO_TOKEN)
        assert.same({}, vim.env)
        assert.is_nil(vim.env.CLAUDINHO_PORT)
        assert.is_nil(vim.env.CLAUDINHO_TOKEN)
      end)

      it("adds the keys of config.env", function()
        session_module.start(session_module.new(1, { env = { MY_KEY = "mine" } }))
        assert.equals("mine", state.jobstart_calls[1].opts.env.MY_KEY)
      end)

      it("does not set the prompt suggestions variable by default or with prompt_suggestions = true", function()
        session_module.start(session_module.new(1, { env = {} }))
        session_module.start(session_module.new(2, { env = {}, terminal = { prompt_suggestions = true } }))
        assert.is_nil(state.jobstart_calls[1].opts.env.CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION)
        assert.is_nil(state.jobstart_calls[2].opts.env.CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION)
      end)

      it("turns the prompt suggestions off with prompt_suggestions = false, and config.env wins", function()
        session_module.start(session_module.new(1, { env = {}, terminal = { prompt_suggestions = false } }))
        assert.equals("false", state.jobstart_calls[1].opts.env.CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION)
        session_module.start(session_module.new(2, {
          env = { CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION = "true" },
          terminal = { prompt_suggestions = false },
        }))
        assert.equals("true", state.jobstart_calls[2].opts.env.CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION)
      end)

      it("gives the settings file the option of the config of the session", function()
        local seen = {}
        package.loaded["claudinho.session_settings"].write = function(session, opts)
          table.insert(seen, opts)
          session.settings_path = "/tmp/nvim.x/0.claudinho-1.json"
          return session.settings_path
        end
        session_module.start(session_module.new(1, { env = {}, terminal = { prompt_suggestions = false } }))
        session_module.start(session_module.new(2, { env = {} }))
        assert.is_false(seen[1].prompt_suggestions)
        assert.is_true(seen[2].prompt_suggestions)
      end)

      describe("the user statusLine chain", function()
        local resolved_cwds

        local function stub_resolve(result)
          resolved_cwds = {}
          package.loaded["claudinho.user_statusline"] = {
            resolve = function(cwd)
              table.insert(resolved_cwds, cwd)
              return result
            end,
          }
        end

        it("gives the job CLAUDINHO_CHAIN_CMD with the resolved command", function()
          stub_resolve({ command = 'sh "$HOME/dotfiles/.claude/statusline.sh"', refresh_interval = 5 })
          session_module.start(session_module.new(1, { env = {} }))
          assert.equals(
            'sh "$HOME/dotfiles/.claude/statusline.sh"',
            state.jobstart_calls[1].opts.env.CLAUDINHO_CHAIN_CMD
          )
        end)

        it("sets CLAUDINHO_CHAIN_CMD to an empty string when no user statusLine resolves", function()
          stub_resolve(nil)
          session_module.start(session_module.new(1, { env = {} }))
          assert.equals("", state.jobstart_calls[1].opts.env.CLAUDINHO_CHAIN_CMD)
        end)

        it("sets CLAUDINHO_CHAIN_CMD to an empty string with statusline.chain_user = false", function()
          stub_resolve({ command = "echo hi" })
          session_module.start(session_module.new(1, { env = {}, statusline = { chain_user = false } }))
          assert.equals("", state.jobstart_calls[1].opts.env.CLAUDINHO_CHAIN_CMD)
        end)

        it("lets config.env override CLAUDINHO_CHAIN_CMD", function()
          stub_resolve({ command = "echo hi" })
          session_module.start(session_module.new(1, { env = { CLAUDINHO_CHAIN_CMD = "mine" } }))
          assert.equals("mine", state.jobstart_calls[1].opts.env.CLAUDINHO_CHAIN_CMD)
        end)
      end)

      it("keeps the loopback hosts out of every proxy", function()
        session_module.start(session_module.new(1, { env = { no_proxy = "internal.example, localhost" } }))
        local env = state.jobstart_calls[1].opts.env
        assert.is_truthy(env.no_proxy:find("internal.example", 1, true))
        assert.is_truthy(env.no_proxy:find("127.0.0.1", 1, true))
        assert.is_truthy(env.no_proxy:find("::1", 1, true))
        assert.equals(env.no_proxy, env.NO_PROXY)
        -- localhost was in the user's value and is not repeated.
        local _, count = env.no_proxy:gsub("localhost", "")
        assert.equals(1, count)
      end)
    end)

    describe("when a step fails", function()
      local cases = {
        {
          name = "the command is not executable",
          arrange = function()
            state.executable = 0
          end,
          message = "is not executable",
          exact = "[Claudinho] Could not start Claude 1: 'claude' is not executable",
          log = {},
        },
        {
          name = "the server does not start",
          arrange = function()
            state.server_start = { false, "no free port" }
          end,
          message = "no free port",
          log = { "server.start" },
        },
        {
          name = "the lock file is not written",
          arrange = function()
            state.lock_create = { false, "read-only folder" }
          end,
          message = "read-only folder",
          log = { "server.start", "lock.create", "server.stop" },
        },
        {
          name = "the settings file is not written",
          arrange = function()
            state.settings_write = nil
          end,
          message = "disk full",
          log = { "server.start", "lock.create", "settings.write", "lock.remove", "server.stop" },
        },
        {
          name = "jobstart returns 0",
          arrange = function()
            state.job = 0
          end,
          message = "did not start",
          log = {
            "server.start",
            "lock.create",
            "settings.write",
            "buf.create",
            "jobstart",
            "buf.delete",
            "settings.remove",
            "lock.remove",
            "server.stop",
          },
        },
        {
          name = "jobstart returns -1",
          arrange = function()
            state.job = -1
          end,
          message = "did not start",
          log = {
            "server.start",
            "lock.create",
            "settings.write",
            "buf.create",
            "jobstart",
            "buf.delete",
            "settings.remove",
            "lock.remove",
            "server.stop",
          },
        },
        {
          name = "jobstart raises",
          arrange = function()
            state.jobstart_raises = "E475: bad cwd"
          end,
          message = "E475: bad cwd",
          log = {
            "server.start",
            "lock.create",
            "settings.write",
            "buf.create",
            "jobstart",
            "buf.delete",
            "settings.remove",
            "lock.remove",
            "server.stop",
          },
        },
      }

      for _, case in ipairs(cases) do
        it("undoes everything in the inverse order when " .. case.name, function()
          case.arrange()
          local session = session_module.new(1, config)

          local ok, err = session_module.start(session)

          assert.is_false(ok)
          assert.is_truthy(tostring(err):find(case.message, 1, true))
          assert.is_truthy(tostring(err):find("^%[Claudinho%] Could not start Claude 1: "))
          assert.is_truthy(tostring(err):find("Claude 1", 1, true))
          if case.exact then
            assert.equals(case.exact, err)
          end
          assert.same(case.log, log)
          -- Nothing is left on the session.
          assert.equals("exited", session.state)
          assert.is_nil(session.server)
          assert.is_nil(session.token)
          assert.is_nil(session.lock_port)
          assert.is_nil(session.settings_path)
          assert.is_nil(session.buf)
          assert.is_nil(session.job)
          assert.is_nil(session.queue)
          for _, valid in pairs(state.valid_bufs) do
            assert.is_nil(valid)
          end
        end)
      end

      it("stops the job it started when the buffer vanished", function()
        vim.fn.jobstart = function(cmd, opts)
          table.insert(log, "jobstart")
          state.jobstart_calls[1] = { cmd = cmd, opts = opts }
          state.valid_bufs[state.next_buf] = nil
          return state.job
        end
        local session = session_module.new(1, config)

        local ok = session_module.start(session)

        assert.is_false(ok)
        assert.equals(77, state.jobstopped)
        assert.is_truthy(index_of("jobstop") < index_of("settings.remove"))
        assert.is_truthy(index_of("server.stop"))
      end)
    end)
  end)

  describe("status POSTs", function()
    local session

    before_each(function()
      vim.json = vim.json or {}
      local saved_decode = vim.json.decode
      table.insert(restore_list, { vim.json, "decode", saved_decode })
      vim.json.decode = function(body)
        if body:sub(1, 1) ~= "{" then
          error("bad json")
        end
        -- The bodies of these tests are written as key=value pairs inside braces.
        local result = {}
        for key, value in body:gmatch('"([%w_]+)":"([^"]*)"') do
          result[key] = value
        end
        return result
      end
      session = started()
    end)

    it("merges the model and the session id of a statusline and tells the registry", function()
      server_opts.on_post("statusline", '{"session_id":"' .. SID .. '","model":"Opus"}')
      assert.equals(SID, session.data.session_id)
      assert.equals(1, #sessions_calls)
      assert.equals("on_change", sessions_calls[1][1])
      assert.equals(session, sessions_calls[1][2])
    end)

    it("does not erase what an earlier POST brought (rule 52)", function()
      server_opts.on_post("hook", '{"session_id":"' .. SID .. '","permission_mode":"plan"}')
      server_opts.on_post("statusline", '{"session_id":"' .. SID .. '"}')
      assert.equals("plan", session.data.mode)
      assert.equals(SID, session.data.session_id)
    end)

    it("drops a session id that is no UUID", function()
      server_opts.on_post("statusline", '{"session_id":"--dangerously-skip-permissions","model":"Opus"}')
      server_opts.on_post("hook", '{"session_id":"--settings=/tmp/x.json"}')
      assert.is_nil(session.data.session_id)
    end)

    it("takes the new value of a field that changed", function()
      server_opts.on_post("hook", '{"permission_mode":"plan"}')
      server_opts.on_post("hook", '{"permission_mode":"auto"}')
      assert.equals("auto", session.data.mode)
    end)

    it("ignores a body it cannot decode", function()
      server_opts.on_post("statusline", "not json")
      assert.same({}, session.data)
      assert.equals(0, #sessions_calls)
    end)

    it("tells the registry only when something changed", function()
      server_opts.on_post("hook", '{"permission_mode":"plan"}')
      server_opts.on_post("hook", '{"permission_mode":"plan"}')
      assert.equals(1, #sessions_calls)
    end)

    it("does nothing after the session closed", function()
      session_module.close(session)
      server_opts.on_post("hook", '{"permission_mode":"plan"}')
      assert.is_nil(session.data.mode)
    end)
  end)

  describe("status POSTs: mode, vim mode and usage", function()
    local session, decoded

    before_each(function()
      local saved_decode = vim.json.decode
      table.insert(restore_list, { vim.json, "decode", saved_decode })
      vim.json.decode = function()
        return decoded
      end
      decoded = {}
      session = started()
    end)

    local function post(kind)
      server_opts.on_post(kind or "statusline", "{}")
    end

    local function change_count()
      local n = 0
      for _, call in ipairs(sessions_calls) do
        if call[1] == "on_change" then
          n = n + 1
        end
      end
      return n
    end

    it("reads the screen of the session that posted, active or not, and keeps the mode", function()
      state.screen = { prompt = "empty", mode = "plan", mode_line = true }
      post()
      assert.equals("plan", session.data.mode)
      assert.same({ session.buf }, state.read_bufs)
      assert.equals(1, change_count())
      assert.equals(0, #state.deferred)
    end)

    it("does not tell the registry when the screen shows the mode it had", function()
      session.data.mode = "plan"
      state.screen = { prompt = "empty", mode = "plan", mode_line = true }
      post()
      assert.equals(0, change_count())
    end)

    it("keeps the mode and schedules the three readings when the screen does not decide", function()
      session.data.mode = "auto"
      state.screen = { prompt = nil, mode = nil, mode_line = false }
      post()
      assert.equals("auto", session.data.mode)
      local delays = {}
      for _, d in ipairs(state.deferred) do
        table.insert(delays, d.ms)
      end
      assert.same({ 150, 400, 1000 }, delays)
    end)

    it("leaves the mode nil before the first reading that decides", function()
      state.screen = nil
      post()
      assert.is_nil(session.data.mode)
      assert.equals(3, #state.deferred)
    end)

    it("takes the mode of the first reading that decides and drops the other two", function()
      state.screen = nil
      post()
      state.screen = { prompt = "empty", mode = "default", mode_line = true }
      state.deferred[1].fn()
      assert.equals("default", session.data.mode)
      assert.equals(1, change_count())
      local reads = #state.read_bufs
      state.deferred[2].fn()
      state.deferred[3].fn()
      assert.equals(reads, #state.read_bufs)
    end)

    it("keeps trying while the readings do not decide", function()
      state.screen = nil
      post()
      state.deferred[1].fn()
      state.deferred[2].fn()
      state.screen = { prompt = "empty", mode = "auto", mode_line = true }
      state.deferred[3].fn()
      assert.equals("auto", session.data.mode)
    end)

    it("drops the readings of an older POST when a newer one arrives", function()
      state.screen = nil
      post()
      post()
      local reads = #state.read_bufs
      state.screen = { prompt = "empty", mode = "plan", mode_line = true }
      for i = 1, 3 do
        state.deferred[i].fn()
      end
      assert.equals(reads, #state.read_bufs)
      assert.is_nil(session.data.mode)
      -- The readings of the second POST still act.
      state.deferred[4].fn()
      assert.equals("plan", session.data.mode)
    end)

    it("drops a reading when the session closes or its process ended", function()
      state.screen = nil
      post()
      local reads = #state.read_bufs
      state.screen = { prompt = "empty", mode = "plan", mode_line = true }
      session.state = "exited"
      state.deferred[1].fn()
      session.state = "running"
      session.closing = true
      state.deferred[2].fn()
      assert.equals(reads, #state.read_bufs)
      assert.is_nil(session.data.mode)
    end)

    it("ignores a POST of a closing session", function()
      session.closing = true
      post()
      assert.equals(0, #state.read_bufs)
    end)

    it("keeps the mode when the reading raises", function()
      session.data.mode = "plan"
      state.read_raises = true
      post()
      assert.equals("plan", session.data.mode)
      assert.equals(3, #state.deferred)
    end)

    it("lets the last writer win between the hook and the screen", function()
      decoded = { permission_mode = "plan" }
      state.screen = { prompt = "empty", mode = "auto", mode_line = true }
      post("hook")
      assert.equals("plan", session.data.mode)
      post("statusline")
      assert.equals("auto", session.data.mode)
      decoded = { permission_mode = "plan" }
      post("hook")
      assert.equals("plan", session.data.mode)
    end)

    it("does not read the screen on a hook POST", function()
      decoded = { permission_mode = "plan" }
      post("hook")
      assert.equals(0, #state.read_bufs)
      assert.equals(0, #state.deferred)
    end)

    it("keeps and clears the vim mode", function()
      state.screen = { prompt = "empty", mode = "default", mode_line = true }
      decoded = { vim = { mode = "INSERT" } }
      post()
      assert.equals("INSERT", session.vim_mode)
      assert.is_nil(session.data.vim_mode)
      assert.equals(1, change_count())
      decoded = {}
      post()
      assert.is_nil(session.vim_mode)
      assert.equals(2, change_count())
    end)

    it("gives rate_limits to usage and tells the registry when only the usage changed", function()
      state.screen = { prompt = "empty", mode = "default", mode_line = true }
      session.data.mode = "default"
      state.usage_changed = true
      decoded = { rate_limits = { five_hour = { used_percentage = 23.5, resets_at = 4102444800 } } }
      post()
      assert.equals(1, #state.usage_updates)
      assert.same({ five_hour = { used = 23.5, resets_at = 4102444800 } }, state.usage_updates[1])
      assert.equals(1, change_count())
    end)

    it("does not tell the registry when the usage did not change", function()
      state.screen = { prompt = "empty", mode = "default", mode_line = true }
      session.data.mode = "default"
      state.usage_changed = false
      decoded = { rate_limits = { five_hour = { used_percentage = 1 } } }
      post()
      assert.equals(1, #state.usage_updates)
      assert.equals(0, change_count())
    end)

    it("does not call usage on a POST without rate_limits", function()
      state.screen = { prompt = "empty", mode = "default", mode_line = true }
      post()
      assert.equals(0, #state.usage_updates)
    end)

    describe("context", function()
      local ctx = { tokens = 84000, size = 200000, percent = 42 }

      before_each(function()
        state.screen = { prompt = "empty", mode = "default", mode_line = true }
        session.data.mode = "default"
      end)

      it("stores the context and tells the registry, once for the same value", function()
        decoded =
          { context_window = { total_input_tokens = 84000, context_window_size = 200000, used_percentage = 42 } }
        post()
        assert.same(ctx, session.data.context)
        assert.equals(1, change_count())
        post()
        assert.same(ctx, session.data.context)
        assert.equals(1, change_count())
      end)

      it("keeps the value on a POST without a usable context_window", function()
        session.data.context = ctx
        for _, bad in ipairs({ vim.NIL, {}, "x" }) do
          decoded = { context_window = bad }
          post()
        end
        decoded = {}
        post()
        assert.same(ctx, session.data.context)
        assert.equals(0, change_count())
      end)

      it("replaces the whole value, a missing percent included", function()
        decoded = { context_window = { total_input_tokens = 1000, context_window_size = 200000 } }
        post()
        assert.same({ tokens = 1000, size = 200000 }, session.data.context)
        decoded = { context_window = { total_input_tokens = 2000, context_window_size = 200000, used_percentage = 1 } }
        post()
        assert.same({ tokens = 2000, size = 200000, percent = 1 }, session.data.context)
        decoded = { context_window = { total_input_tokens = 2000, context_window_size = 200000 } }
        post()
        assert.same({ tokens = 2000, size = 200000 }, session.data.context)
        assert.equals(3, change_count())
      end)

      it("leaves the context alone on a hook POST", function()
        session.data.context = ctx
        decoded = { context_window = { total_input_tokens = 1, context_window_size = 2 } }
        post("hook")
        assert.same(ctx, session.data.context)
      end)

      it("merges model and usage as before", function()
        decoded = {
          model = { display_name = "Opus 4.7" },
          context_window = { total_input_tokens = 84000, context_window_size = 200000, used_percentage = 42 },
          rate_limits = { five_hour = { used_percentage = 1 } },
        }
        post()
        assert.is_truthy(session.data.model)
        assert.same(ctx, session.data.context)
        assert.equals(1, #state.usage_updates)
      end)

      it("ignores a POST of a closing session", function()
        session.closing = true
        decoded = { context_window = { total_input_tokens = 1, context_window_size = 2 } }
        post()
        assert.is_nil(session.data.context)
      end)

      it("keeps the context through the end of the process and a restart until the next POST", function()
        decoded =
          { context_window = { total_input_tokens = 84000, context_window_size = 200000, used_percentage = 42 } }
        post()
        state.jobstart_calls[1].opts.on_exit(77, 0)
        assert.same(ctx, session.data.context)
        assert.is_true((session_module.restart(session)))
        assert.same(ctx, session.data.context)
        decoded = { context_window = { total_input_tokens = 5, context_window_size = 200000, used_percentage = 0 } }
        post()
        assert.same({ tokens = 5, size = 200000, percent = 0 }, session.data.context)
      end)
    end)

    it("logs only the prompt kind and the mode code of a screen reading, never text from the screen", function()
      local logger = require("claudinho.logger")
      local seen, others = {}, 0
      for _, level in ipairs({ "trace", "info", "warn", "error" }) do
        stub(logger, level, function()
          others = others + 1
        end)
      end
      stub(logger, "debug", function(component, ...)
        local parts = {}
        for _, v in ipairs({ ... }) do
          table.insert(parts, tostring(v))
        end
        table.insert(seen, { component, table.concat(parts, " ") })
      end)
      state.screen = { prompt = "text", mode = "plan", mode_line = true, secret = "SECRET-SCREEN-TEXT" }
      post()
      state.screen = nil
      post()
      state.deferred[1].fn()
      assert.equals(0, others)
      local status_lines = {}
      for _, entry in ipairs(seen) do
        assert.is_nil(entry[2]:find("SECRET", 1, true))
        if entry[1] == "status" then
          table.insert(status_lines, entry[2])
        end
      end
      assert.is_truthy(#status_lines >= 2)
      assert.is_truthy(status_lines[1]:find("prompt text", 1, true))
      assert.is_truthy(status_lines[1]:find("plan", 1, true))
    end)
  end)

  describe("a client connects", function()
    it("lets the mention queue send what waits", function()
      local session = started()
      server_opts.on_open({ id = "c1" })
      assert.equals(1, session.queue.opened)
    end)

    it("reports the client to the registry", function()
      local session = started()
      local client = { id = "c1" }
      server_opts.on_open(client)
      assert.equals(1, #sessions_calls)
      assert.same({ "on_connect", session, client }, sessions_calls[1])
    end)

    it("does not report a client of a closed session", function()
      local session = started()
      session_module.close(session)
      sessions_calls = {}
      server_opts.on_open({ id = "c1" })
      assert.equals(0, #sessions_calls)
    end)

    it("does not feed a queue of a closed session", function()
      local session = started()
      local queue = session.queue
      session_module.close(session)
      server_opts.on_open({ id = "c1" })
      assert.equals(0, queue.opened)
    end)
  end)

  describe("when the process ends", function()
    local session, queue

    before_each(function()
      session = started()
      queue = session.queue
      session.pending_diffs = { { tab_name = "x", path = "/a", co = coroutine.create(function() end) } }
    end)

    it("marks the session as exited and keeps the buffer", function()
      local buf = session.buf
      state.jobstart_calls[1].opts.on_exit(77, 3)

      assert.equals("exited", session.state)
      assert.equals(3, session.exit_code)
      assert.is_nil(session.job)
      assert.equals(buf, session.buf)
      assert.is_true(vim.api.nvim_buf_is_valid(buf))
      assert.same({}, state.deleted_bufs)
    end)

    it("removes the chain lock of the tab, by its port, when the session is released", function()
      state.jobstart_calls[1].opts.on_exit(77, 0)

      assert.same({ 41234 }, state.chain_locks_removed)
    end)

    it("clears the queue, drops the waiting diffs and releases the server and the files", function()
      state.jobstart_calls[1].opts.on_exit(77, 0)

      assert.equals(1, queue.cleared)
      assert.same({}, session.pending_diffs)
      assert.same({ "server.stop", "lock.remove", "settings.remove" }, log)
      assert.is_nil(session.server)
      assert.is_nil(session.lock_port)
      assert.is_nil(session.settings_path)
      assert.is_nil(session.token)
    end)

    it("tells the registry", function()
      state.jobstart_calls[1].opts.on_exit(77, 0)
      assert.equals(1, #sessions_calls)
      assert.equals("on_exit", sessions_calls[1][1])
      assert.equals(session, sessions_calls[1][2])
    end)

    it("ignores the end of a job that is no longer the session's", function()
      state.jobstart_calls[1].opts.on_exit(5, 1)
      assert.equals("running", session.state)
      assert.equals(0, #sessions_calls)
    end)

    it("ignores the end of a job after close", function()
      session_module.close(session)
      sessions_calls = {}
      state.jobstart_calls[1].opts.on_exit(77, 0)
      assert.equals(0, #sessions_calls)
      assert.is_nil(session.exit_code)
    end)

    it("starts no terminal mode in the ended buffer (rule 39)", function()
      state.jobstart_calls[1].opts.on_exit(77, 0)
      local guard
      for _, entry in ipairs(state.autocmds) do
        if entry.event == "TermEnter" and entry.opts.buffer == session.buf then
          guard = entry.opts
        end
      end
      assert.is_not_nil(guard)

      state.current_buf = session.buf
      guard.callback()
      assert.equals(1, state.stopinsert)
    end)

    it("lets a running session enter terminal mode", function()
      local guard
      for _, entry in ipairs(state.autocmds) do
        if entry.event == "TermEnter" and entry.opts.buffer == session.buf then
          guard = entry.opts
        end
      end
      state.current_buf = session.buf
      guard.callback()
      assert.equals(0, state.stopinsert)
    end)

    describe("the TermClose guard", function()
      local guard

      before_each(function()
        state.mode = "t"
        stub(vim.api, "nvim_get_mode", function()
          return { mode = state.mode }
        end)
        for _, entry in ipairs(state.autocmds) do
          if entry.event == "TermClose" and entry.opts.buffer == session.buf then
            guard = entry.opts
          end
        end
        assert.is_not_nil(guard)
      end)

      it("leaves terminal mode when the ended terminal is the current buffer", function()
        state.current_buf = session.buf
        guard.callback()
        assert.equals(1, state.stopinsert)
      end)

      it("does nothing when another buffer is current", function()
        state.current_buf = session.buf + 100
        guard.callback()
        assert.equals(0, state.stopinsert)
      end)

      it("does nothing when the mode is not terminal mode", function()
        state.current_buf = session.buf
        state.mode = "n"
        guard.callback()
        assert.equals(0, state.stopinsert)
      end)

      it("does nothing when the session no longer owns the buffer", function()
        state.current_buf = session.buf
        session.buf = nil
        guard.callback()
        assert.equals(0, state.stopinsert)
      end)
    end)
  end)

  describe("restart", function()
    it("refuses a running session", function()
      local session = started()
      local ok, err = session_module.restart(session)
      assert.is_false(ok)
      assert.is_truthy(err:find("still running", 1, true))
      assert.same({}, log)
    end)

    it("resumes the Claude session when the data has its id", function()
      local session = started()
      session.data.session_id = SID
      state.jobstart_calls[1].opts.on_exit(77, 0)
      state.jobstart_calls = {}

      assert.is_true((session_module.restart(session)))

      assert.same({
        "claude",
        "--settings",
        "/tmp/nvim.x/0.claudinho-1.json",
        "--resume=" .. SID,
      }, state.jobstart_calls[1].cmd)
      assert.equals("running", session.state)
    end)

    it("passes a hostile session id as no argument at all", function()
      local session = started()
      server_opts.on_post("hook", '{"session_id":"--dangerously-skip-permissions"}')
      state.jobstart_calls[1].opts.on_exit(77, 0)
      state.jobstart_calls = {}

      assert.is_true((session_module.restart(session)))

      assert.same({ "claude", "--settings", "/tmp/nvim.x/0.claudinho-1.json" }, state.jobstart_calls[1].cmd)
    end)

    it("starts without arguments when there is no session id", function()
      local session = started()
      state.jobstart_calls[1].opts.on_exit(77, 0)
      state.jobstart_calls = {}

      assert.is_true((session_module.restart(session)))

      assert.same({ "claude", "--settings", "/tmp/nvim.x/0.claudinho-1.json" }, state.jobstart_calls[1].cmd)
    end)

    it("keeps the number, the folder and the data, and makes a new server and queue", function()
      local session = started()
      session.cwd = "/kept/folder"
      session.data = { model = "Opus 5.5", session_id = "sid" }
      local first_server, first_queue = session.server, session.queue
      state.jobstart_calls[1].opts.on_exit(77, 0)

      assert.is_true((session_module.restart(session)))

      assert.equals(1, session.number)
      assert.equals("/kept/folder", session.cwd)
      assert.equals("/kept/folder", state.jobstart_calls[#state.jobstart_calls].opts.cwd)
      assert.equals("Opus 5.5", session.data.model)
      assert.are_not.equal(first_server, session.server)
      assert.are_not.equal(first_queue, session.queue)
      assert.is_nil(session.exit_code)
    end)

    it("puts the new buffer in the windows of the old one and deletes the old one after the new job", function()
      local session = started()
      local old_buf = session.buf
      state.windows = { [1000] = old_buf, [1001] = 3 }
      state.jobstart_calls[1].opts.on_exit(77, 0)
      log = {}

      assert.is_true((session_module.restart(session)))

      assert.are_not.equal(old_buf, session.buf)
      assert.equals(session.buf, state.windows[1000])
      assert.equals(3, state.windows[1001])
      assert.same({ old_buf }, state.deleted_bufs)
      assert.is_truthy(index_of("jobstart") < index_of("buf.delete"))
    end)

    describe("prompt_suggestions", function()
      local saved_plugin

      before_each(function()
        saved_plugin = package.loaded["claudinho"]
      end)

      after_each(function()
        package.loaded["claudinho"] = saved_plugin
      end)

      ---Start a tab with `at_start`, end it, restart it with `now` as the current configuration.
      local function restarted(at_start, now)
        local seen = {}
        package.loaded["claudinho.session_settings"].write = function(session, opts)
          table.insert(seen, opts)
          session.settings_path = "/tmp/nvim.x/0.claudinho-1.json"
          return session.settings_path
        end
        local session = session_module.new(1, { env = {}, terminal = at_start, keep = "old" })
        assert.is_true((session_module.start(session)))
        state.jobstart_calls[1].opts.on_exit(77, 0)
        package.loaded["claudinho"] = { state = { config = { terminal = now, keep = "new" } } }
        assert.is_true((session_module.restart(session)))
        return session, seen, state.jobstart_calls[2].opts.env
      end

      it("turns the suggestions off on restart when the current config says so, in the file and the env", function()
        local session, seen, env = restarted({ prompt_suggestions = true }, { prompt_suggestions = false })
        assert.is_true(seen[1].prompt_suggestions)
        assert.is_false(seen[2].prompt_suggestions)
        assert.equals("false", env.CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION)
        assert.is_false(session.config.terminal.prompt_suggestions)
        assert.equals("old", session.config.keep)
      end)

      it("turns them back on on restart when the current config says so", function()
        local session, seen, env = restarted({ prompt_suggestions = false }, { prompt_suggestions = true })
        assert.is_false(seen[1].prompt_suggestions)
        assert.is_true(seen[2].prompt_suggestions)
        assert.is_nil(env.CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION)
        assert.is_true(session.config.terminal.prompt_suggestions)
      end)
    end)

    it("leaves the ended session as it was when the new start fails", function()
      local session = started()
      local old_buf = session.buf
      state.jobstart_calls[1].opts.on_exit(77, 5)
      state.settings_write = nil

      local ok = session_module.restart(session)

      assert.is_false(ok)
      assert.equals("exited", session.state)
      assert.equals(5, session.exit_code)
      assert.equals(old_buf, session.buf)
      assert.is_true(vim.api.nvim_buf_is_valid(old_buf))
    end)
  end)

  describe("close", function()
    it("stops the job, the server and the files, and deletes the buffer", function()
      local session = started()
      local buf = session.buf

      session_module.close(session, "tab closed")

      assert.equals(77, state.jobstopped)
      assert.same({ "server.drain", "jobstop", "server.stop", "lock.remove", "settings.remove", "buf.delete" }, log)
      assert.same({ buf }, state.deleted_bufs)
      assert.is_nil(session.server)
      assert.is_nil(session.buf)
      assert.is_nil(session.job)
      assert.is_nil(session.settings_path)
      assert.equals("exited", session.state)
      assert.is_true(session.closing)
    end)

    it("waits at most 200 ms for the write queues", function()
      local session = started()
      session_module.close(session)
      assert.equals(200, state.drain_ms)
    end)

    it("clears the mention queue", function()
      local session = started()
      session_module.close(session)
      assert.equals(1, session.queue.cleared)
    end)

    it("is idempotent", function()
      local session = started()
      session_module.close(session)
      log = {}
      session_module.close(session)
      assert.same({}, log)
    end)

    it("rejects the diffs that wait for the tab", function()
      local session = started()
      local co = coroutine.create(function()
        coroutine.yield()
      end)
      coroutine.resume(co)
      session.pending_diffs = { { tab_name = "t", path = "/a", co = co } }

      session_module.close(session)

      -- The registry answers them, through the senders the server kept, so the client gets DIFF_REJECTED (rule 38).
      assert.same({ { "reject_waiting", session } }, sessions_calls)
      assert.same({}, session.pending_diffs)
    end)

    it("rejects the open diffs of every client that finished its handshake", function()
      local session = started()
      local closed = {}
      package.loaded["claudinho.diff"] = {
        close_diffs_for_client = function(client_id, reason)
          table.insert(closed, { client_id, reason })
        end,
      }
      state.clients = {
        { id = "c1", handshake_complete = true },
        { id = "c2", handshake_complete = false },
        { id = "c3", handshake_complete = true },
      }

      session_module.close(session, "tab closed")

      assert.same({ { "c1", "tab closed" }, { "c3", "tab closed" } }, closed)
      -- The answers leave before the server stops.
      assert.is_truthy(index_of("server.drain") < index_of("server.stop"))
    end)

    it("closes a session whose process already ended without stopping a job", function()
      local session = started()
      state.jobstart_calls[1].opts.on_exit(77, 0)
      log = {}
      local buf = session.buf

      session_module.close(session)

      assert.is_nil(index_of("jobstop"))
      assert.same({ buf }, state.deleted_bufs)
    end)

    it("does not wait for a job that jobstop says already ended", function()
      local session = started()
      vim.fn.jobstop = function()
        return 0
      end
      local waited = false
      stub(vim, "wait", function()
        waited = true
        return true
      end)

      session_module.close(session)

      assert.is_false(waited)
    end)

    describe("when Neovim is already deleting the buffer", function()
      it("stops the job with no wait and does not delete the buffer again", function()
        local session = started()
        local waited = false
        stub(vim, "wait", function()
          waited = true
          return true
        end)

        session_module.close(session, "buffer gone", { buf_gone = true })

        assert.equals(77, state.jobstopped)
        assert.is_false(waited)
        assert.is_nil(index_of("buf.delete"))
        assert.same({}, state.deleted_bufs)
        assert.is_nil(session.buf)
        assert.equals("exited", session.state)
      end)

      it("still deletes the buffer without the option", function()
        local session = started()
        local buf = session.buf
        stub(vim, "wait", function()
          return true
        end)

        session_module.close(session, "tab closed")

        assert.same({ buf }, state.deleted_bufs)
      end)
    end)
  end)

  describe("opening options", function()
    local SETTINGS = "/tmp/nvim.x/0.claudinho-1.json"
    local attached

    before_each(function()
      attached = {}
      stub(vim.api, "nvim_buf_attach", function(buf, send_buffer, opts)
        table.insert(attached, { buf = buf, send_buffer = send_buffer, opts = opts })
        return true
      end)
    end)

    ---A session with opening options, started.
    local function with_options(open_args, cmd, origin)
      local session = session_module.new(1, { terminal_cmd = cmd, env = {} }, { open_args = open_args })
      assert.is_true((session_module.start(session, nil, origin and { origin = origin } or nil)))
      return session
    end

    describe("new", function()
      it("keeps the options and strips the configured command once", function()
        local session = session_module.new(
          1,
          { terminal_cmd = "claude --model opus --verbose", env = {} },
          { open_args = { "--model", "sonnet" } }
        )
        assert.same({ "--model", "sonnet" }, session.open_args)
        assert.same({ "claude", "--verbose" }, session.base_argv)
        assert.equals("claude --model opus --verbose", session.base_cmd)
      end)

      it("has no options and no stripped command without open_args", function()
        local session = session_module.new(1, { terminal_cmd = "claude --model opus", env = {} })
        assert.is_nil(session.open_args)
        assert.is_nil(session.base_argv)
        assert.is_nil(session.watch)
      end)

      it("takes an empty list as options (a tab with options that sets none)", function()
        local session = session_module.new(1, { terminal_cmd = "claude --model opus", env = {} }, { open_args = {} })
        assert.same({}, session.open_args)
        assert.same({ "claude", "--model", "opus" }, session.base_argv)
      end)

      it("strips with the help it is given", function()
        local effort = { long = "--effort", names = { "--effort" }, value = "required", repeatable = false }
        local help = { options = { effort }, by_name = { ["--effort"] = effort } }
        local session = session_module.new(
          1,
          { terminal_cmd = "claude --effort low --verbose", env = {} },
          { open_args = { "--effort", "high" }, help = help }
        )
        assert.same({ "claude", "--verbose" }, session.base_argv)
      end)
    end)

    describe("argv", function()
      it("is the stripped command, --settings, the extra arguments and the options, in that order", function()
        local session = session_module.new(
          1,
          { terminal_cmd = "claude --model opus --verbose", env = {} },
          { open_args = { "--model", "sonnet", "--add-dir", "../a" } }
        )
        session_module.start(session, { "--resume=abc" })
        assert.same(
          { "claude", "--verbose", "--settings", SETTINGS, "--resume=abc", "--model", "sonnet", "--add-dir", "../a" },
          state.jobstart_calls[1].cmd
        )
      end)

      it("checks the first word of the stripped command", function()
        local checked
        vim.fn.executable = function(name)
          checked = name
          return 1
        end
        with_options({ "--verbose" }, "/opt/claude --model opus")
        assert.equals("/opt/claude", checked)
      end)

      it("keeps the argv and the job options of today without options", function()
        session_module.start(session_module.new(1, { terminal_cmd = "claude --model opus", env = {} }))
        local call = state.jobstart_calls[1]
        assert.same({ "claude", "--model", "opus", "--settings", SETTINGS }, call.cmd)
        assert.is_nil(call.opts.on_stdout)
        assert.same({}, attached)
        local keys = {}
        for key in pairs(call.opts) do
          table.insert(keys, key)
        end
        table.sort(keys)
        assert.same({ "cwd", "env", "on_exit", "term" }, keys)
      end)

      it("restarts with --resume before the options, and reads no --help", function()
        local saved_help = package.loaded["claudinho.claude_help"]
        package.loaded["claudinho.claude_help"] = {
          get = function()
            error("restart must not read the help")
          end,
        }
        local session = with_options({ "--model", "sonnet" }, "claude --model opus")
        session.data.session_id = SID
        state.jobstart_calls[1].opts.on_exit(77, 0)
        state.jobstart_calls = {}

        local ok = session_module.restart(session)
        package.loaded["claudinho.claude_help"] = saved_help

        assert.is_true(ok)
        assert.same(
          { "claude", "--settings", SETTINGS, "--resume=" .. SID, "--model", "sonnet" },
          state.jobstart_calls[1].cmd
        )
        assert.equals("tab-restart", session.watch.origin)
      end)

      it("restarts with the options alone when there is no session id", function()
        local session = with_options({ "--verbose" }, "claude")
        state.jobstart_calls[1].opts.on_exit(77, 0)
        state.jobstart_calls = {}
        assert.is_true((session_module.restart(session)))
        assert.same({ "claude", "--settings", SETTINGS, "--verbose" }, state.jobstart_calls[1].cmd)
      end)
    end)

    describe("the watch", function()
      it("exists after a start with options, for the origin of the start", function()
        local session = with_options({ "--verbose" }, "claude")
        assert.equals("new", session.watch.origin)
        assert.same({}, session.watch.output)
        assert.equals(0, session.watch.bytes)
        assert.is_function(state.jobstart_calls[1].opts.on_stdout)
        assert.equals(1, #attached)
        assert.equals(session.buf, attached[1].buf)
        assert.is_false(attached[1].send_buffer)
      end)

      it("takes the origin from opts", function()
        local session = with_options({}, "claude", "tab-restart")
        assert.equals("tab-restart", session.watch.origin)
      end)

      it("does not exist after a failed start", function()
        state.lock_create = { false, "boom" }
        local session = session_module.new(1, config, { open_args = { "--verbose" } })
        assert.is_false((session_module.start(session)))
        assert.is_nil(session.watch)
      end)

      it("ends with a statusline POST", function()
        local session = with_options({ "--verbose" }, "claude")
        server_opts.on_post("statusline", "{}")
        assert.is_nil(session.watch)
      end)

      it("ends with a hook POST", function()
        local session = with_options({ "--verbose" }, "claude")
        server_opts.on_post("hook", "{}")
        assert.is_nil(session.watch)
      end)

      it("ends with the handshake of a client", function()
        local session = with_options({ "--verbose" }, "claude")
        server_opts.on_open({ id = "c1" })
        assert.is_nil(session.watch)
      end)

      it("ends when the screen shows the prompt", function()
        local session = with_options({ "--verbose" }, "claude")
        state.screen = { prompt = "empty" }
        attached[1].opts.on_lines()
        assert.is_nil(session.watch)
        assert.same({ session.buf }, state.read_bufs)
      end)

      it("does not end when the screen has no prompt", function()
        local session = with_options({ "--verbose" }, "claude")
        state.screen = { prompt = nil }
        assert.is_nil(attached[1].opts.on_lines())
        assert.is_not_nil(session.watch)
      end)

      it("does not end when the screen read raises", function()
        local session = with_options({ "--verbose" }, "claude")
        state.read_raises = true
        attached[1].opts.on_lines()
        assert.is_not_nil(session.watch)
      end)

      it("asks for one screen reading at a time", function()
        local session = with_options({ "--verbose" }, "claude")
        local pending = {}
        stub(vim, "schedule", function(fn)
          table.insert(pending, fn)
        end)
        state.screen = { prompt = nil }
        attached[1].opts.on_lines()
        attached[1].opts.on_lines()
        assert.equals(1, #pending)
        pending[1]()
        attached[1].opts.on_lines()
        assert.equals(2, #pending)
        assert.is_not_nil(session.watch)
      end)

      it("turns the screen listener off when the watch is over", function()
        with_options({ "--verbose" }, "claude")
        server_opts.on_post("hook", "{}")
        assert.is_true(attached[1].opts.on_lines())
        assert.same({}, state.read_bufs)
      end)

      it("ignores the output after it is over", function()
        local session = with_options({ "--verbose" }, "claude")
        local opts = state.jobstart_calls[1].opts
        server_opts.on_open({ id = "c1" })
        opts.on_stdout(77, { "late" })
        assert.is_nil(session.watch)
      end)

      it("keeps the raw chunks of the output", function()
        local session = with_options({ "--verbose" }, "claude")
        local opts = state.jobstart_calls[1].opts
        opts.on_stdout(77, { "ab", "cd" })
        opts.on_stdout(77, { "ef" })
        assert.equals("ab\ncdef", table.concat(session.watch.output))
        assert.equals(7, session.watch.bytes)
      end)

      it("cuts the oldest bytes beyond 8 KB", function()
        local session = with_options({ "--verbose" }, "claude")
        local opts = state.jobstart_calls[1].opts
        opts.on_stdout(77, { string.rep("a", 6000) })
        opts.on_stdout(77, { string.rep("b", 6000) })
        local kept = table.concat(session.watch.output)
        assert.equals(session_module.WATCH_BYTES, #kept)
        assert.equals(8192, session.watch.bytes)
        assert.equals(string.rep("a", 2192) .. string.rep("b", 6000), kept)
      end)

      it("is dropped by close", function()
        local session = with_options({ "--verbose" }, "claude")
        stub(vim, "wait", function()
          return true
        end)
        session_module.close(session)
        assert.is_nil(session.watch)
      end)
    end)

    describe("when the process ends", function()
      it("tells on_start_failed, with the origin, the code and the tail, before it is ready", function()
        local session = with_options({ "--verbose" }, "claude")
        state.jobstart_calls[1].opts.on_stdout(77, { "error: bad option\r\n" })
        state.jobstart_calls[1].opts.on_exit(77, 1)

        assert.equals("exited", session.state)
        assert.equals(1, session.exit_code)
        assert.is_nil(session.watch)
        assert.equals(1, #sessions_calls)
        assert.equals("on_start_failed", sessions_calls[1][1])
        assert.equals(session, sessions_calls[1][2])
        assert.same({ origin = "new", code = 1, tail = "error: bad option" }, sessions_calls[1][3])
      end)

      it("logs the final argv and the exit before ready with its code, under the new component", function()
        local logger = require("claudinho.logger")
        local seen = {}
        stub(logger, "debug", function(component, ...)
          local parts = {}
          for _, v in ipairs({ ... }) do
            table.insert(parts, tostring(v))
          end
          table.insert(seen, { component, table.concat(parts, " ") })
        end)
        with_options({ "--model", "opus" }, "claude")
        state.jobstart_calls[1].opts.on_exit(77, 3)

        local argv_line, exit_line
        for _, entry in ipairs(seen) do
          if entry[2]:find("argv", 1, true) then
            assert.equals("new", entry[1])
            argv_line = entry[2]
          elseif entry[2]:find("exited before ready", 1, true) then
            assert.equals("new", entry[1])
            exit_line = entry[2]
          end
        end
        assert.is_not_nil(argv_line)
        assert.is_truthy(argv_line:find("opus", 1, true))
        assert.is_not_nil(exit_line)
        assert.is_truthy(exit_line:find("code 3", 1, true))
      end)

      it("releases the server and the files as before", function()
        with_options({ "--verbose" }, "claude")
        log = {}
        state.jobstart_calls[1].opts.on_exit(77, 1)
        assert.same({ "server.stop", "lock.remove", "settings.remove" }, log)
      end)

      it("gives a nil tail when the process wrote nothing readable", function()
        with_options({}, "claude", "tab-restart")
        state.jobstart_calls[1].opts.on_exit(77, 2)
        assert.same({ origin = "tab-restart", code = 2 }, sessions_calls[1][3])
      end)

      it("tells on_exit after it was ready", function()
        local session = with_options({ "--verbose" }, "claude")
        server_opts.on_post("hook", "{}")
        sessions_calls = {}
        state.jobstart_calls[1].opts.on_exit(77, 0)
        assert.equals(1, #sessions_calls)
        assert.equals("on_exit", sessions_calls[1][1])
        assert.equals(session, sessions_calls[1][2])
      end)

      it("tells on_exit for a session without options", function()
        local session = started()
        state.jobstart_calls[1].opts.on_exit(77, 1)
        assert.equals("on_exit", sessions_calls[1][1])
        assert.is_nil(session.watch)
      end)

      it("tells nothing when the session is closing", function()
        local session = with_options({ "--verbose" }, "claude")
        stub(vim, "wait", function()
          return true
        end)
        session_module.close(session)
        sessions_calls = {}
        state.jobstart_calls[1].opts.on_exit(77, 1)
        assert.same({}, sessions_calls)
      end)
    end)
  end)

  describe("output_tail", function()
    -- The last bytes of the on_stdout of the measured starts (spec section 11), as they came.
    local M9 =
      "error: option '--autocompact <auto|tokens>' argument '5' is invalid. It must be 'auto', or at least 100k (e.g. 500k, 200000, or 200 as shorthand)\r\n\x1b[?25h"
    local M11 =
      "m\x1b[?2026$p\x1b_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\x1b\\\x1b[16t\x1b[?1016$p\x1b[c\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[1D\x1b[4B\x1b[?1004l\x1b[>4m\x1b[<u\x1b[?2031l\x1b[?2004l\x1b(B\x0f\x1b[?1016l\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[?7h\x1b[?25h\x1b7\x1b[r\x1b8\x1b]0;\x07\r\nClaude Code didn't start because this folder isn't trusted.\r\nRun claude again and choose Yes, or run it in another folder.\r\n\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b(B\x0f\x1b[?1016l\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[>4m\x1b[?1004l\x1b[?2031l\x1b[?2004l\x1b[?7h\x1b[<u\x1b[?25h\x1b7\x1b[r\x1b8\x1b]0;\x07"
    local M12 =
      "y\x07https://code.claude.com/docs/en/security\x1b]8;;\x07\r\r\n\r\r\n\x1b[3G\x1b[38;5;153m\xe2\x9d\xaf\x1b[5GNo,\x1b[9Gexit\x1b[39m\r\r\n\x1b[5GYes,\x1b[10GI\x1b[12Gaccept\r\r\n\r\r\n\x1b[3G\x1b[38;5;246m\x1b[3mEnter\x1b[9Gto\x1b[12Gconfirm\x1b[20G\xc2\xb7\x1b[22GEsc\x1b[26Gto\x1b[29Gcancel\x1b[23m\x1b[39m\r\r\n\x1b[2C\x1b[4A\x1b[>0q\x1b[?u\x1b]7501;?\x07\x1b[c\x1b[<u\x1b[>5u\x1b[>4;2m\x1b[?2026$p\x1b_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\x1b\\\x1b[16t\x1b[?1016$p\x1b[c\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[2D\x1b[4B\x1b[?1004l\x1b[>4m\x1b[<u\x1b[?2031l\x1b[?2004l\x1b(B\x0f\x1b[?1016l\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[?7h\x1b[?25h\x1b7\x1b[r\x1b8\x1b]0;\x07"

    it("gives the whole message of an error with no TUI (M9)", function()
      assert.equals(
        "error: option '--autocompact <auto|tokens>' argument '5' is invalid. It must be 'auto', or at least 100k (e.g. 500k, 200000, or 200 as shorthand)",
        session_module.output_tail(M9)
      )
    end)

    it("gives the two lines of the trust dialog exit (M11)", function()
      assert.equals(
        "Claude Code didn't start because this folder isn't trusted. Run claude again and choose Yes, or run it in another folder.",
        session_module.output_tail(M11)
      )
    end)

    it("gives nil for the bypassPermissions dialog exit (M12)", function()
      assert.is_nil(session_module.output_tail(M12))
    end)

    it("keeps plain text as it is", function()
      assert.equals("hello", session_module.output_tail("hello"))
    end)

    it("gives nil for nothing, a non-string and only sequences", function()
      assert.is_nil(session_module.output_tail(nil))
      assert.is_nil(session_module.output_tail(""))
      assert.is_nil(session_module.output_tail("\x1b[?25h\x1b]0;title\x07\x1b[31m\x1b[0m\r\n"))
    end)

    it("keeps the last 3 lines, trimmed and without empty ones", function()
      assert.equals("c d e", session_module.output_tail("a\n\n  b  \r\nc\n\nd\ne\n"))
    end)

    it("restarts the line at a lone carriage return", function()
      assert.equals("new", session_module.output_tail("old text\rnew"))
      assert.equals("progress 100%", session_module.output_tail("progress 10%\rprogress 100%"))
    end)

    it("keeps the line when the carriage return is not followed by text", function()
      assert.equals("hello world", session_module.output_tail("hello world\r\r\n"))
      assert.equals("hello world", session_module.output_tail("hello world\r"))
      assert.equals("hello world", session_module.output_tail("hello world\r\x1b[?25h"))
    end)

    it("drops OSC sequences ended by BEL or by ST, and DCS", function()
      assert.equals("ab", session_module.output_tail("a\x1b]0;t\x07\x1b]8;;u\x1b\\\x1bPq\x1b\\b"))
    end)

    it("keeps only what follows the last cursor-moving or erasing sequence", function()
      assert.equals("after", session_module.output_tail("before\x1b[2Jmid\x1b[3;4Hafter"))
      assert.equals("before after", session_module.output_tail("before\x1b[r after"))
    end)

    it("keeps the last 300 characters with ... in front", function()
      local text = session_module.output_tail(string.rep("x", 250) .. "\n" .. string.rep("y", 250))
      assert.equals(303, #text)
      assert.equals("..." .. string.rep("x", 49) .. " " .. string.rep("y", 250), text)
    end)

    it("counts characters, not bytes, and never splits a multibyte sequence", function()
      local under = string.rep("é", 300)
      assert.equals(under, session_module.output_tail(under))

      assert.equals("..." .. string.rep("é", 300), session_module.output_tail("ab" .. string.rep("é", 300)))

      local mixed = string.rep("x", 10) .. string.rep("😀", 295)
      assert.equals("..." .. string.rep("x", 5) .. string.rep("😀", 295), session_module.output_tail(mixed))
    end)
  end)
end)
