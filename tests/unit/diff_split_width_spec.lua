require("tests.busted_setup")

describe("Diff/idle terminal split width resolution", function()
  local diff = require("claudinho.diff")
  local config = require("claudinho.config")

  local function resolve(when)
    return diff._resolve_split_width_percentage(when)
  end

  it("uses window.right.width for both states when diff width is unset", function()
    diff.setup({ window = { right = { width = 0.5 } } })
    assert.are.equal(0.5, resolve("idle"))
    assert.are.equal(0.5, resolve("diff"))
  end)

  it("shrinks to window.right.diff_width while a diff is active, idle unchanged", function()
    diff.setup({ window = { right = { width = 0.5, diff_width = 0.3 } } })
    assert.are.equal(0.5, resolve("idle"))
    assert.are.equal(0.3, resolve("diff"))
  end)

  it("falls back to the default of config.defaults when no widths are configured", function()
    diff.setup({ window = { right = {} } })
    assert.are.equal(config.defaults.window.right.width, resolve("idle"))
    assert.are.equal(0.40, resolve("idle"))
    assert.are.equal(0.40, resolve("diff"))
  end)

  it("ignores an out-of-range diff width and falls back to the idle width", function()
    diff.setup({ window = { right = { width = 0.5, diff_width = 2.0 } } })
    assert.are.equal(0.5, resolve("diff"))
  end)

  it("ignores a non-number diff width and falls back to the idle width", function()
    diff.setup({ window = { right = { width = 0.4, diff_width = "wide" } } })
    assert.are.equal(0.4, resolve("diff"))
  end)

  it("allows a diff width wider than the idle width", function()
    diff.setup({ window = { right = { width = 0.3, diff_width = 0.6 } } })
    assert.are.equal(0.3, resolve("idle"))
    assert.are.equal(0.6, resolve("diff"))
  end)

  describe("left layout", function()
    it("reads window.left and ignores window.right", function()
      diff.setup({
        window = {
          layout = "left",
          left = { width = 0.4, diff_width = 0.2 },
          right = { width = 0.5, diff_width = 0.6 },
        },
      })
      assert.are.equal(0.4, resolve("idle"))
      assert.are.equal(0.2, resolve("diff"))
    end)

    it("uses the idle width when diff_width is unset", function()
      diff.setup({ window = { layout = "left", left = { width = 0.45 } } })
      assert.are.equal(0.45, resolve("diff"))
    end)

    it("falls back to the left default and ignores a bad diff width", function()
      local saved = config.defaults.window.left.width
      config.defaults.window.left.width = 0.45 -- told apart from the right default
      local ok, err = pcall(function()
        diff.setup({ window = { layout = "left", left = { diff_width = 2 }, right = { width = 0.5 } } })
        assert.are.equal(0.45, resolve("idle"))
        assert.are.equal(0.45, resolve("diff"))
      end)
      config.defaults.window.left.width = saved
      assert(ok, err)
    end)

    it("the right layout ignores window.left", function()
      diff.setup({ window = { layout = "right", left = { width = 0.4, diff_width = 0.2 }, right = { width = 0.5 } } })
      assert.are.equal(0.5, resolve("idle"))
      assert.are.equal(0.5, resolve("diff"))
    end)
  end)
end)
