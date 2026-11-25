-- Real-Neovim check of the relay script: `nvim --clean -l <relay> <kind>` runs as a child process against a real
-- server instance, as Claude Code runs it for the status line and the hooks.
-- Under busted's mock vim it is pending; scripts/run_integration_tests_individually.sh runs it in Neovim.
if vim == nil or vim.fn.has("nvim") ~= 1 or (vim.uv or vim.loop) == nil or vim.wait == nil or vim.system == nil then
  describe("relay script", function()
    pending("needs a real Neovim")
  end)
  return
end

describe("relay script", function()
  local uv = vim.uv or vim.loop
  local server = require("claudinho.server.init")
  local relay_path = require("claudinho.session_settings").relay_path()
  local config = { port_range = { min = 20000, max = 40000 } }
  local token = "relay-tab-token-0123456789"
  local instance, posts

  ---Run the relay as a child process. The wait is the 500 ms of the relay plus a margin.
  ---@param kind string
  ---@param env table<string, string>
  ---@param stdin string|nil
  ---@return { code: integer, stdout: string, stderr: string, ms: number }
  local function run_relay(kind, env, stdin)
    local started = uv.hrtime()
    local result = vim
      .system({ vim.v.progpath, "--clean", "-l", relay_path, kind }, {
        env = env,
        clear_env = true,
        stdin = stdin or "{}",
        text = true,
      })
      :wait(5000)
    return {
      code = result.code,
      stdout = result.stdout,
      stderr = result.stderr,
      ms = (uv.hrtime() - started) / 1e6,
    }
  end

  local function tab_env(port)
    return { CLAUDINHO_PORT = tostring(port), CLAUDINHO_TOKEN = token, HOME = vim.env.HOME }
  end

  ---A port that nothing listens on.
  local function dead_port()
    local handle = assert(uv.new_tcp())
    assert(handle:bind("127.0.0.1", 0))
    local port = handle:getsockname().port
    handle:close()
    return port
  end

  before_each(function()
    posts = {}
    instance = server.new({
      on_post = function(kind, body)
        table.insert(posts, { kind = kind, body = body })
      end,
    })
    assert(instance:start(config, token))
  end)

  after_each(function()
    instance:stop()
  end)

  local function wait_for_posts(count)
    return vim.wait(2000, function()
      return #posts >= count
    end, 5)
  end

  it("delivers the body of a hook with the tab token and prints nothing", function()
    local body = '{"session_id":"s1","permission_mode":"plan"}'

    local result = run_relay("hook", tab_env(instance.port), body)

    assert.equals(0, result.code)
    assert.equals("", result.stdout)
    assert.equals("", result.stderr)
    assert.is_true(wait_for_posts(1))
    assert.are.same({ kind = "hook", body = body }, posts[1])
  end)

  it("delivers the body of a statusline and prints an empty line", function()
    local body = '{"session_id":"s1","model":{"display_name":"Opus \xc3\xa9"}}'

    local result = run_relay("statusline", tab_env(instance.port), body)

    assert.equals(0, result.code)
    assert.equals("\n", result.stdout)
    assert.is_true(wait_for_posts(1))
    assert.are.same({ kind = "statusline", body = body }, posts[1])
  end)

  it("runs the same status line command from a settings table built with prompt_suggestions = false", function()
    local settings_module = require("claudinho.session_settings")
    local default = settings_module.build(vim.v.progpath, relay_path)
    local off = settings_module.build(vim.v.progpath, relay_path, { prompt_suggestions = false })
    assert.equals(default.statusLine.command, off.statusLine.command)
    assert.are.same(default.hooks, off.hooks)

    local body = '{"session_id":"s3","vim":{"mode":"NORMAL"}}'
    local env = tab_env(instance.port)
    env.PATH = vim.env.PATH
    local result = vim
      .system({ "sh", "-c", off.statusLine.command }, { env = env, clear_env = true, stdin = body, text = true })
      :wait(5000)

    assert.equals(0, result.code)
    assert.equals("\n", result.stdout)
    assert.is_true(wait_for_posts(1))
    assert.are.same({ kind = "statusline", body = body }, posts[1])
  end)

  describe("chaining the user statusLine", function()
    local dir

    before_each(function()
      dir = vim.fn.tempname()
      vim.fn.mkdir(dir, "p")
    end)

    after_each(function()
      vim.fn.delete(dir, "rf")
    end)

    local function chain_env(port, cmd)
      local env = tab_env(port)
      env.CLAUDINHO_CHAIN_CMD = cmd
      env.PATH = vim.env.PATH
      env.XDG_RUNTIME_DIR = dir
      return env
    end

    local function read(path)
      local file = io.open(path, "r")
      if not file then
        return nil
      end
      local content = file:read("*a")
      file:close()
      return content
    end

    it("runs the user command with the exact JSON, and without the tab variables", function()
      local marker = dir .. "/marker"
      local cmd = "cat > "
        .. marker
        .. '.tmp; echo "$CLAUDINHO_CHAINED${CLAUDINHO_TOKEN}${CLAUDINHO_PORT}" > '
        .. marker
        .. "-env; mv "
        .. marker
        .. ".tmp "
        .. marker
      local body = '{"session_id":"c1","model":{"display_name":"Opus \xc3\xa9"}}'

      local result = run_relay("statusline", chain_env(instance.port, cmd), body)

      assert.equals(0, result.code)
      assert.equals("\n", result.stdout)
      assert.is_true(wait_for_posts(1))
      assert.is_true(vim.wait(3000, function()
        return read(marker) ~= nil and read(marker .. "-env") ~= nil
      end, 10))
      assert.equals(body, read(marker))
      assert.equals("1\n", read(marker .. "-env"))
    end)

    it("does not spawn again while the previous child holds the lock", function()
      local marker = dir .. "/runs"
      local cmd = "echo x >> " .. marker .. "; sleep 3"
      local env = chain_env(instance.port, cmd)

      assert.equals(0, run_relay("statusline", env).code)
      assert.is_true(vim.wait(3000, function()
        return read(marker) ~= nil
      end, 10))
      local second = run_relay("statusline", env)

      assert.equals(0, second.code)
      vim.wait(300)
      assert.equals("x\n", read(marker))
      for _, name in ipairs(vim.fn.readdir(dir)) do
        local pid = tonumber(read(dir .. "/" .. name))
        if name:match("^claudinho%-chain%-") and pid then
          uv.kill(pid, "sigterm")
        end
      end
    end)

    it("removes its own lock when the child exits", function()
      local result = run_relay("statusline", chain_env(instance.port, "true"))

      assert.equals(0, result.code)
      assert.is_true(vim.wait(3000, function()
        return read(dir .. "/claudinho-chain-" .. instance.port) == nil
      end, 10))
    end)

    it("leaves a lock that holds another pid", function()
      local cmd = 'echo 1 > "$CLAUDINHO_CHAIN_LOCK"'

      run_relay("statusline", chain_env(instance.port, cmd))

      local lock = dir .. "/claudinho-chain-" .. instance.port
      assert.is_true(vim.wait(3000, function()
        return read(lock) == "1\n"
      end, 10))
      vim.wait(300)
      assert.equals("1\n", read(lock))
    end)

    it("hands a body larger than a pipe buffer over whole", function()
      local marker = dir .. "/size"
      local body = '{"x":"' .. string.rep("a", 300000) .. '"}'

      run_relay(
        "statusline",
        chain_env(instance.port, "wc -c > " .. marker .. ".tmp; mv " .. marker .. ".tmp " .. marker),
        body
      )

      assert.is_true(vim.wait(5000, function()
        return read(marker) ~= nil
      end, 10))
      assert.equals(#body, tonumber(vim.trim(read(marker))))
      assert.are.same({}, vim.fn.glob(dir .. "/*.in.*", false, true))
    end)

    it("runs a command with quotes and dollar signs as written", function()
      local marker = dir .. "/quoted"
      local cmd = "printf '%s' \"a'b$((1+1))\" > " .. marker

      run_relay("statusline", chain_env(instance.port, cmd))

      assert.is_true(vim.wait(3000, function()
        return read(marker) ~= nil
      end, 10))
      assert.equals("a'b2", read(marker))
    end)

    it("does not chain for a hook", function()
      local marker = dir .. "/hook"
      run_relay("hook", chain_env(instance.port, "touch " .. marker))
      vim.wait(300)
      assert.is_nil(read(marker))
    end)
  end)

  describe("the lock", function()
    local relay = require("claudinho.sources.relay")
    local dir

    before_each(function()
      dir = vim.fn.tempname()
      vim.fn.mkdir(dir, "p")
    end)

    after_each(function()
      vim.fn.delete(dir, "rf")
    end)

    local function write(path, text)
      local file = assert(io.open(path, "w"))
      file:write(text)
      file:close()
    end

    local function read(path)
      local file = io.open(path, "r")
      if not file then
        return nil
      end
      local content = file:read("*a")
      file:close()
      return content
    end

    it("is taken when missing, and holds the pid of the taker", function()
      local path = dir .. "/lock"

      assert.is_true(relay.take_lock(path))

      assert.equals(tostring(uv.os_getpid()), read(path))
      assert.are.same({ "lock" }, vim.fn.readdir(dir))
    end)

    it("is held when its pid is alive", function()
      local path = dir .. "/lock"
      write(path, tostring(uv.os_getpid()))

      assert.is_false(relay.take_lock(path))
      assert.equals(tostring(uv.os_getpid()), read(path))
    end)

    it("is recovered when its pid is dead", function()
      local path = dir .. "/lock"
      local done = vim.system({ "true" }):wait()
      local obj = vim.system({ "true" })
      obj:wait()
      write(path, tostring(obj.pid))

      assert.equals(0, done.code)
      assert.is_true(relay.take_lock(path))
      assert.equals(tostring(uv.os_getpid()), read(path))
    end)

    it("is recovered when the file holds no pid", function()
      local path = dir .. "/lock"
      for _, junk in ipairs({ "", "garbage", "-4" }) do
        write(path, junk)
        assert.is_true(relay.take_lock(path), junk)
        os.remove(path)
      end
    end)

    it("is keyed by the port, else by a hash of the command", function()
      local deps = {
        getenv = function(name)
          return name == "XDG_RUNTIME_DIR" and dir or nil
        end,
      }

      assert.equals(dir .. "/claudinho-chain-4242", relay.lock_path("c", 4242, deps))
      assert.equals(dir .. "/claudinho-chain-" .. vim.fn.sha256("c"):sub(1, 16), relay.lock_path("c", nil, deps))
      assert.not_equals(relay.lock_path("c", nil, deps), relay.lock_path("d", nil, deps))
    end)

    describe("the folder", function()
      local function fake(stat)
        local calls = {}
        return {
          uv = {
            os_get_passwd = function()
              return { uid = 1000 }
            end,
            os_tmpdir = function()
              return "/tmp"
            end,
            fs_mkdir = function(path, mode)
              table.insert(calls, { path, mode })
              return true
            end,
            fs_lstat = function()
              return stat
            end,
          },
          getenv = function()
            return nil
          end,
        },
          calls
      end

      it("is XDG_RUNTIME_DIR when set", function()
        assert.equals(
          dir,
          relay.lock_dir({
            getenv = function(name)
              return name == "XDG_RUNTIME_DIR" and dir or nil
            end,
          })
        )
      end)

      it("is a 0700 folder of the user in the tmpdir", function()
        local deps, calls = fake({ type = "directory", uid = 1000, mode = 16832 })

        assert.equals("/tmp/claudinho-1000", relay.lock_dir(deps))
        assert.are.same({ { "/tmp/claudinho-1000", 448 } }, calls)
      end)

      for name, stat in pairs({
        ["another owner"] = { type = "directory", uid = 0, mode = 16832 },
        ["group bits"] = { type = "directory", uid = 1000, mode = 16872 },
        ["other bits"] = { type = "directory", uid = 1000, mode = 16833 },
        ["a symlink"] = { type = "link", uid = 1000, mode = 41471 },
        ["a file"] = { type = "file", uid = 1000, mode = 33152 },
      }) do
        it("is refused for " .. name, function()
          assert.is_nil(relay.lock_dir((fake(stat))))
          assert.is_nil(relay.lock_path("c", 1, (fake(stat))))
        end)
      end

      it("is refused when it cannot be read", function()
        assert.is_nil(relay.lock_dir((fake(nil))))
      end)
    end)

    it("is removed for a tab by remove_lock, and only that one", function()
      local deps = {
        getenv = function(name)
          return name == "XDG_RUNTIME_DIR" and dir or nil
        end,
      }
      write(dir .. "/claudinho-chain-11", "1")
      write(dir .. "/claudinho-chain-12", "1")

      relay.remove_lock(11, deps)
      relay.remove_lock(99, deps)

      assert.are.same({ "claudinho-chain-12" }, vim.fn.readdir(dir))
    end)
  end)

  it("works with an empty PATH, since it needs only the absolute Neovim binary", function()
    local env = tab_env(instance.port)
    env.PATH = ""

    local result = run_relay("hook", env, '{"session_id":"s2"}')

    assert.equals(0, result.code)
    assert.is_true(wait_for_posts(1))
    assert.equals('{"session_id":"s2"}', posts[1].body)
  end)

  it("exits 0 and sends nothing for an unknown kind", function()
    local result = run_relay("other", tab_env(instance.port))

    assert.equals(0, result.code)
    assert.equals("", result.stdout)
    vim.wait(100)
    assert.are.same({}, posts)
  end)

  it("exits 0 with a dead port, and a statusline still prints the empty line", function()
    local env = tab_env(dead_port())

    local hook = run_relay("hook", env)
    local statusline = run_relay("statusline", env)

    assert.equals(0, hook.code)
    assert.equals("", hook.stdout)
    assert.equals("", hook.stderr)
    assert.equals(0, statusline.code)
    assert.equals("\n", statusline.stdout)
    assert.is_true(hook.ms < 2000, "took " .. hook.ms .. " ms")
  end)

  it("exits 0 without a port, and sends nothing", function()
    local result = run_relay("statusline", { HOME = vim.env.HOME })

    assert.equals(0, result.code)
    assert.equals("\n", result.stdout)
    assert.are.same({}, posts)
  end)

  it("exits 0 within the limit when a server accepts but never answers", function()
    local silent = assert(uv.new_tcp())
    assert(silent:bind("127.0.0.1", 0))
    assert(silent:listen(8, function() end))
    local port = silent:getsockname().port

    local result = run_relay("hook", tab_env(port))
    silent:close()

    assert.equals(0, result.code)
    assert.is_true(result.ms < 2000, "took " .. result.ms .. " ms")
  end)

  it("does not report a failure when the token is wrong", function()
    local env = tab_env(instance.port)
    env.CLAUDINHO_TOKEN = "wrong"

    local result = run_relay("hook", env)

    assert.equals(0, result.code)
    assert.equals("", result.stdout)
    vim.wait(100)
    assert.are.same({}, posts)
  end)

  it("runs in under 2000 ms each time (the average goes to the log)", function()
    local runs, total = 10, 0
    for _ = 1, runs do
      local result = run_relay("statusline", tab_env(instance.port), '{"session_id":"s"}')
      assert.equals(0, result.code)
      assert.is_true(result.ms < 2000, "took " .. result.ms .. " ms")
      total = total + result.ms
    end
    assert.is_true(wait_for_posts(runs))

    print(string.format("RELAY_AVG_MS=%.1f over %d runs (child process, round trip included)", total / runs, runs))
  end)
end)
