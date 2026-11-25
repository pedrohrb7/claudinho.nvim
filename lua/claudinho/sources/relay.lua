---@brief [[
--- Relay script of a session: Claude Code runs it as the status line command and as a hook command, as
--- `nvim --clean -l <this file> <kind>`. It reads the JSON from stdin and posts it to the WebSocket server of its own
--- tab (`POST /claudinho/<kind>`, with the tab token), so the plugin learns the model, the effort and the mode.
---
--- (The marker "claudinho/sources/relay.lua" below is also `RELAY_MARKER` in user_statusline.lua; this script stays
--- standalone, so the literal is repeated.)
---
--- A `statusline` also runs the user's own statusLine command (`CLAUDINHO_CHAIN_CMD`, see user_statusline.lua), detached,
--- with the same JSON on its stdin and its output discarded; `CLAUDINHO_CHAINED=1` in the environment of a relay only skips this chain step (it stops a loop).
---
--- It never fails: whatever happens, it exits with 0, and a `hook` writes nothing to stdout or stderr. It needs only the
--- Neovim that runs it (no other dependency). The tab's port and token come from `CLAUDINHO_PORT` and
--- `CLAUDINHO_TOKEN`, which only the process of the tab has.
---@brief ]]
---@module 'claudinho.sources.relay'
local M = {}

---The routes the server answers (server/http.lua).
M.KINDS = { statusline = true, hook = true }

---Longest wait for the answer, in milliseconds.
M.TIMEOUT_MS = 500

---Parse the port from the environment.
---@param value string|nil
---@return integer|nil port An integer from 1 to 65535, or nil
function M.parse_port(value)
  local port = tonumber(value)
  if not port or port ~= math.floor(port) or port < 1 or port > 65535 then
    return nil
  end
  return port
end

---Build the bytes of the POST. `Content-Length` counts bytes, not characters.
---@param kind string "statusline" or "hook"
---@param body string
---@param token string|nil The tab token; without one the header is left out
---@return string request
function M.build_request(kind, body, token)
  local lines = {
    "POST /claudinho/" .. kind .. " HTTP/1.1",
    "Host: 127.0.0.1",
    "Content-Type: application/json",
    "Content-Length: " .. #body,
    "Connection: close",
  }
  if token and token ~= "" then
    table.insert(lines, "X-Claudinho-Token: " .. token)
  end
  return table.concat(lines, "\r\n") .. "\r\n\r\n" .. body
end

---Connect to the tab server, send the request and wait for the answer or the end of the socket.
---@param port integer
---@param request string
---@return boolean done True when the server answered or closed in time
local function send(port, request)
  local uv = vim.uv or vim.loop
  local handle = uv.new_tcp()
  if not handle then
    return false
  end
  local done = false
  local function finish()
    done = true
  end
  handle:connect("127.0.0.1", port, function(connect_err)
    if connect_err then
      return finish()
    end
    handle:read_start(function(read_err, data)
      if read_err or data == nil then
        finish()
      end
    end)
    handle:write(request, function(write_err)
      if write_err then
        finish()
      end
    end)
  end)
  vim.wait(M.TIMEOUT_MS, function()
    return done
  end, 2)
  if not handle:is_closing() then
    handle:close()
  end
  return done
end

---Replaced in tests: the libuv module, the environment and the hash.
---@class ClaudinhoRelayLockDeps
---@field uv table|nil
---@field getenv (fun(name: string): string|nil)|nil
---@field sha256 (fun(text: string): string)|nil

---@param deps ClaudinhoRelayLockDeps|nil
---@return table uv
---@return fun(name: string): string|nil getenv
local function lock_deps(deps)
  return (deps and deps.uv) or vim.uv or vim.loop, (deps and deps.getenv) or os.getenv
end

---The folder of the lock and body files: `$XDG_RUNTIME_DIR`, else `<tmpdir>/claudinho-<uid>`, made 0700 and checked
---(a real folder, not a link, owned by this user, no group or other bits). A shared tmpdir is never used as it is, so
---another user cannot hold or poison the lock.
---@param deps ClaudinhoRelayLockDeps|nil
---@return string|nil dir Nil when the folder cannot be trusted: the run does not chain
function M.lock_dir(deps)
  local uv, getenv = lock_deps(deps)
  local runtime = getenv("XDG_RUNTIME_DIR")
  if runtime and runtime ~= "" then
    return runtime
  end
  local passwd = uv.os_get_passwd()
  local uid = passwd and passwd.uid
  if not uid then
    return nil
  end
  local dir = uv.os_tmpdir() .. "/claudinho-" .. uid
  uv.fs_mkdir(dir, 448) -- 0700; an existing folder is checked below
  local stat = uv.fs_lstat(dir)
  if not stat or stat.type ~= "directory" or stat.uid ~= uid or stat.mode % 64 ~= 0 then
    return nil
  end
  return dir
end

---The lock of one tab: keyed by its port, else by a hash of the command. session.lua uses `M.lock_path` too, so the
---relay and the session agree on the name.
---@param cmd string|nil The chained command, for the key without a port
---@param port integer|nil
---@param deps ClaudinhoRelayLockDeps|nil
---@return string|nil path
function M.lock_path(cmd, port, deps)
  local dir = M.lock_dir(deps)
  if not dir then
    return nil
  end
  local sha256 = (deps and deps.sha256) or vim.fn.sha256
  local key = port and tostring(port) or sha256(cmd or ""):sub(1, 16)
  return dir .. "/claudinho-chain-" .. key
end

---Delete the lock of a tab (session close). It does nothing when there is none.
---@param port integer
---@param deps ClaudinhoRelayLockDeps|nil
function M.remove_lock(port, deps)
  local uv = lock_deps(deps)
  local path = M.lock_path(nil, port, deps)
  if path then
    uv.fs_unlink(path)
  end
end

---Write a whole string to a path that does not exist yet, mode 0600.
---@param uv table
---@param path string
---@param text string
---@return boolean ok
local function write_new(uv, path, text)
  local fd = uv.fs_open(path, "wx", 384)
  if not fd then
    return false
  end
  local pos = 0
  while pos < #text do
    local written = uv.fs_write(fd, text:sub(pos + 1), pos)
    if type(written) ~= "number" or written <= 0 then
      uv.fs_close(fd)
      uv.fs_unlink(path)
      return false
    end
    pos = pos + written
  end
  uv.fs_close(fd)
  return true
end

---Take the lock of the chained command. The lock is a file with a pid: it is written whole to a private name and then
---linked to the lock path (atomic, and it fails when the lock exists), so it is never empty. A lock whose pid is alive
---is held; a dead pid, or a file with no pid, is recovered. There is no age limit, so a slow user script never runs
---twice at once.
---@param path string
---@param deps ClaudinhoRelayLockDeps|nil
---@return boolean taken False when a live process holds it
function M.take_lock(path, deps)
  local uv = lock_deps(deps)
  local own = path .. "." .. uv.os_getpid()
  uv.fs_unlink(own)
  if not write_new(uv, own, tostring(uv.os_getpid())) then
    return false
  end
  local taken = false
  for _ = 1, 2 do
    if uv.fs_link(own, path) then
      taken = true
      break
    end
    local file = io.open(path, "r")
    local pid = file and tonumber(file:read("*a")) or nil
    if file then
      file:close()
    end
    if pid and pid > 0 and uv.kill(pid, 0) == 0 then
      break
    end
    uv.fs_unlink(path)
  end
  uv.fs_unlink(own)
  return taken
end

---The wrapper of the user's command, run as `/bin/sh -c <wrapper> sh <command>`: the command reaches it as `$1`, never
---inside the script text, so quotes and `$` in it are safe. The child first writes its own pid into the lock (atomically,
---by a rename), and on exit removes the lock if it still holds that pid; the lock path comes in
---`CLAUDINHO_CHAIN_LOCK`.
M.WRAPPER =
  [[printf %s "$$" > "$CLAUDINHO_CHAIN_LOCK.$$" && mv -f "$CLAUDINHO_CHAIN_LOCK.$$" "$CLAUDINHO_CHAIN_LOCK"; trap '[ "$(cat "$CLAUDINHO_CHAIN_LOCK" 2>/dev/null)" = "$$" ] && rm -f "$CLAUDINHO_CHAIN_LOCK"' EXIT; eval "$1"]]

---Start the user's statusLine command detached, with the JSON of Claude on its stdin and its output discarded. The
---relay does not wait for it, and it survives the relay. The body goes through a private file that the child reads as
---its stdin, so a body of any size arrives whole.
---@param cmd string
---@param body string
local function spawn_user(cmd, body)
  local uv = vim.uv or vim.loop
  local path = M.lock_path(cmd, M.parse_port(os.getenv("CLAUDINHO_PORT")))
  if not path or not M.take_lock(path) then
    return
  end
  local body_path = path .. ".in." .. uv.os_getpid()
  uv.fs_unlink(body_path)
  local stdin, devnull
  local function cleanup()
    if stdin then
      uv.fs_close(stdin)
    end
    if devnull then
      uv.fs_close(devnull)
    end
    uv.fs_unlink(body_path)
  end
  if write_new(uv, body_path, body) then
    stdin = uv.fs_open(body_path, "r", 384)
  end
  devnull = uv.fs_open("/dev/null", "w", 438)

  local handle
  if stdin and devnull then
    local child_env = {}
    for name, value in pairs(uv.os_environ()) do
      if name ~= "CLAUDINHO_PORT" and name ~= "CLAUDINHO_TOKEN" and name ~= "CLAUDINHO_CHAIN_CMD" then
        table.insert(child_env, name .. "=" .. value)
      end
    end
    table.insert(child_env, "CLAUDINHO_CHAINED=1")
    table.insert(child_env, "CLAUDINHO_CHAIN_LOCK=" .. path)
    handle = uv.spawn("/bin/sh", {
      args = { "-c", M.WRAPPER, "sh", cmd },
      detached = true,
      stdio = { stdin, devnull, devnull },
      env = child_env,
    }, function() end)
  end
  -- The child keeps its own copy of the open body file.
  cleanup()
  if not handle then
    uv.fs_unlink(path)
    return
  end
  handle:unref()
  -- The lock holds the pid of this relay until the child has written its own: the relay is alive meanwhile, so no
  -- other relay sees a free lock. A child that already ran and removed the lock ends the wait too.
  local own = tostring(uv.os_getpid())
  vim.wait(500, function()
    local file = io.open(path, "r")
    local held = file and file:read("*a")
    if file then
      file:close()
    end
    return held ~= own
  end, 2)
end

---@class ClaudinhoRelayDeps
---@field getenv fun(name: string): string|nil
---@field read_stdin fun(): string|nil
---@field write_stdout fun(text: string)
---@field send fun(port: integer, request: string): boolean
---@field spawn_user fun(cmd: string, body: string) Starts the user's statusLine command, detached

---@return ClaudinhoRelayDeps
local function default_deps()
  return {
    getenv = os.getenv,
    read_stdin = function()
      return io.read("*a")
    end,
    write_stdout = function(text)
      io.stdout:write(text)
      io.stdout:flush()
    end,
    send = send,
    spawn_user = spawn_user,
  }
end

---Run the relay once.
---@param kind string|nil "statusline" or "hook"; anything else does nothing
---@param deps ClaudinhoRelayDeps|nil Replaced in tests
---@return integer exit_code Always 0
function M.main(kind, deps)
  local merged = default_deps()
  for name, fn in pairs(deps or {}) do
    merged[name] = fn
  end
  deps = merged
  pcall(function()
    if not M.KINDS[kind] then
      return
    end
    local body = deps.read_stdin() or ""
    -- The status line shows what the command prints: an empty line, even when the relay fails after this point.
    if kind == "statusline" then
      deps.write_stdout("\n")
    end
    local port = M.parse_port(deps.getenv("CLAUDINHO_PORT"))
    if port then
      pcall(deps.send, port, M.build_request(kind, body, deps.getenv("CLAUDINHO_TOKEN")))
    end
    -- Only the status line chains: the user's command is not a hook. A failure here changes nothing above.
    -- The literal is `RELAY_MARKER` in user_statusline.lua, repeated to keep this script standalone.
    local chain = deps.getenv("CLAUDINHO_CHAIN_CMD")
    if
      kind == "statusline"
      and deps.getenv("CLAUDINHO_CHAINED") ~= "1"
      and chain
      and chain ~= ""
      and not chain:find("claudinho/sources/relay.lua", 1, true)
    then
      pcall(deps.spawn_user, chain, body)
    end
  end)
  return 0
end

-- Run by `nvim --clean -l <this file> <kind>`: `...` is nil there and the argument is in `_G.arg[1]`. A `require`
-- gets the module name in `...` and only returns the module.
if select("#", ...) == 0 and _G.arg then
  os.exit(M.main(_G.arg[1]))
end

return M
