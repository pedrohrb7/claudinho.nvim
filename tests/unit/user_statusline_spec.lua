require("tests.busted_setup")

describe("user_statusline", function()
  local user_statusline = require("claudinho.user_statusline")
  local files, env

  local function resolve(cwd)
    return user_statusline.resolve(cwd or "/work/proj", {
      read = function(path)
        return files[path]
      end,
      getenv = function(name)
        return env[name]
      end,
      -- The busted mock of vim.json.decode is a stub: files hold tables, and a string stands for invalid JSON.
      decode = function(text)
        if type(text) ~= "table" then
          error("invalid JSON")
        end
        return text
      end,
    })
  end

  local function line(command)
    return { statusLine = { type = "command", command = command } }
  end

  before_each(function()
    files, env = {}, { HOME = "/home/u" }
  end)

  it("reads the user settings file", function()
    files["/home/u/.claude/settings.json"] = line("sh user.sh")
    assert.are.same({ command = "sh user.sh" }, resolve())
  end)

  it("prefers local over project over user settings", function()
    files["/home/u/.claude/settings.json"] = line("user")
    files["/work/proj/.claude/settings.json"] = line("project")
    assert.equals("project", resolve().command)
    files["/work/proj/.claude/settings.local.json"] = line("local")
    assert.equals("local", resolve().command)
  end)

  it("skips a file without a statusLine key", function()
    files["/work/proj/.claude/settings.local.json"] = { model = "x" }
    files["/home/u/.claude/settings.json"] = line("user")
    assert.equals("user", resolve().command)
  end)

  it("uses CLAUDE_CONFIG_DIR instead of the home folder", function()
    env.CLAUDE_CONFIG_DIR = "/cfg"
    files["/home/u/.claude/settings.json"] = line("home")
    files["/cfg/settings.json"] = line("cfg")
    assert.equals("cfg", resolve().command)
  end)

  it("skips invalid JSON and missing files", function()
    files["/work/proj/.claude/settings.local.json"] = "{nope"
    files["/work/proj/.claude/settings.json"] = {}
    files["/home/u/.claude/settings.json"] = line("user")
    assert.equals("user", resolve().command)
  end)

  it("returns nil without any file", function()
    assert.is_nil(resolve())
  end)

  it("returns nil for a statusLine that is not a command, and does not fall through", function()
    files["/work/proj/.claude/settings.json"] = { statusLine = { type = "text", command = "x" } }
    files["/home/u/.claude/settings.json"] = line("user")
    assert.is_nil(resolve())
  end)

  it("returns nil for an empty or non-string command", function()
    files["/home/u/.claude/settings.json"] = line("")
    assert.is_nil(resolve())
    files["/home/u/.claude/settings.json"] = { statusLine = { type = "command", command = 3 } }
    assert.is_nil(resolve())
  end)

  it("returns nil for the command of the relay itself", function()
    files["/home/u/.claude/settings.json"] = line("nvim --clean -l /p/claudinho/sources/relay.lua statusline")
    assert.is_nil(resolve())
  end)

  it("returns a positive integer refreshInterval", function()
    files["/home/u/.claude/settings.json"] = {
      statusLine = { type = "command", command = "c", refreshInterval = 5 },
    }
    assert.are.same({ command = "c", refresh_interval = 5 }, resolve())
  end)

  it("drops an invalid refreshInterval", function()
    for _, bad in ipairs({ 0, -3, 1.5, "5" }) do
      files["/home/u/.claude/settings.json"] = {
        statusLine = { type = "command", command = "c", refreshInterval = bad },
      }
      assert.is_nil(resolve().refresh_interval)
    end
  end)
end)
