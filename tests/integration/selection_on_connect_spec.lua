-- Rule 30 of base-ui: once the Claude of the active tab connects, it receives the latest selection. This covers a new
-- tab, a restarted tab and an external client; a background tab gets the selection when it is activated (rule 29).
-- Under busted's mock vim it is pending; scripts/run_integration_tests_individually.sh runs it in Neovim.
if vim == nil or vim.fn.has("nvim") ~= 1 or (vim.uv or vim.loop) == nil or vim.wait == nil or vim.system == nil then
  describe("criterion: the selection reaches a Claude that connects to the active tab", function()
    pending("needs a real Neovim")
  end)
  return
end

describe("criterion: the selection reaches a Claude that connects to the active tab", function()
  local criteria = require("tests.helpers.criteria")
  local ws_client = require("tests.helpers.ws_client")

  local ctx, sessions, selection, dir, editor, opened

  ---@param overrides table|nil
  local function start(overrides)
    ctx = criteria.start(vim.tbl_deep_extend("force", { connection_wait_delay = 50 }, overrides or {}))
    sessions = ctx.sessions
    selection = require("claudinho.selection")
    dir = vim.fn.tempname() .. "-criteria-on-connect"
    vim.fn.mkdir(dir, "p")
    vim.fn.writefile({ "one", "two", "three", "four" }, dir .. "/a.txt")
    vim.cmd("edit " .. vim.fn.fnameescape(dir .. "/a.txt"))
    editor = vim.api.nvim_get_current_win()
    opened = {}
  end

  ---Put the cursor of the editor window on a line and run the selection update the debounce would run.
  ---@param line integer
  local function move_cursor(line)
    vim.api.nvim_set_current_win(editor)
    vim.api.nvim_win_set_cursor(editor, { line, 0 })
    selection.update_selection()
  end

  ---@param tab table
  ---@return WsClient
  local function connect(tab)
    local client = ws_client.connect(tab.lock_port, tab.token)
    table.insert(opened, client)
    return client
  end

  ---@param client WsClient
  ---@return integer|nil line The 0-based start line of the next selection_changed, nil when none arrives
  local function selection_line(client)
    local message = criteria.next_of(client, "selection_changed", 1500)
    return message and message.params.selection.start.line or nil
  end

  after_each(function()
    for _, client in ipairs(opened or {}) do
      client:close()
    end
    criteria.stop(ctx)
    if dir then
      vim.fn.delete(dir, "rf")
    end
  end)

  describe("with the default tracking", function()
    before_each(function()
      start()
    end)

    it("gives the latest selection to the first tab's client that connects after the selection was made", function()
      move_cursor(3)
      local tab = assert(sessions.new())
      vim.api.nvim_set_current_win(editor)

      local client = connect(tab)

      assert.equals(2, selection_line(client))
    end)

    it("gives the latest selection to the client of a new tab created while another tab is connected", function()
      local first = assert(sessions.new())
      local first_client = connect(first)
      vim.api.nvim_set_current_win(editor)
      move_cursor(2)
      assert.equals(1, selection_line(first_client))

      local second = assert(sessions.new())
      assert.equals(2, sessions.state.active)
      vim.api.nvim_set_current_win(editor)
      move_cursor(4)
      local second_client = connect(second)

      assert.equals(3, selection_line(second_client))
    end)

    it("gives the latest selection to the client of a restarted tab", function()
      local tab = assert(sessions.new())
      local old_client = connect(tab)
      vim.fn.jobstop(tab.job)
      assert.is_true(vim.wait(3000, function()
        return tab.state == "exited"
      end, 20))
      old_client:close()
      vim.api.nvim_set_current_win(editor)

      assert.is_true(sessions.restart(1))
      vim.api.nvim_set_current_win(editor)
      move_cursor(3)
      local client = connect(sessions.state.tabs[1])

      assert.equals(2, selection_line(client))
    end)

    it(
      "sends nothing to a background tab's client that connects, then sends the selection when it is activated",
      function()
        local first = assert(sessions.new())
        local first_client = connect(first)
        local second = assert(sessions.new())
        vim.api.nvim_set_current_win(editor)
        assert.is_true(sessions.activate(1))
        vim.api.nvim_set_current_win(editor)
        move_cursor(3)
        assert.equals(2, selection_line(first_client))

        local second_client = connect(second)

        assert.equals(0, #criteria.all_of(second_client, "selection_changed", 300))

        assert.is_true(sessions.activate(2))
        vim.api.nvim_set_current_win(editor)

        assert.equals(2, selection_line(second_client))
        assert.equals(0, #criteria.all_of(second_client, "selection_changed", 300))
      end
    )

    it("gives a second client of the active tab the selection once and gives the first client no duplicate", function()
      move_cursor(2)
      local tab = assert(sessions.new())
      vim.api.nvim_set_current_win(editor)
      local first_client = connect(tab)
      -- Let the first client's own on-connect selection arrive (and settle past connection_wait_delay) first.
      assert.equals(1, selection_line(first_client))
      assert.equals(0, #criteria.all_of(first_client, "selection_changed", 200))

      local external = connect(tab)

      assert.equals(1, selection_line(external))
      assert.equals(0, #criteria.all_of(external, "selection_changed", 300))
      assert.equals(0, #criteria.all_of(first_client, "selection_changed", 300))
    end)
  end)

  describe("with track_selection = false", function()
    before_each(function()
      start({ track_selection = false })
    end)

    it("sends no selection to a client that connects", function()
      move_cursor(3)
      local tab = assert(sessions.new())
      vim.api.nvim_set_current_win(editor)

      local client = connect(tab)

      assert.equals(0, #criteria.all_of(client, "selection_changed", 400))
    end)
  end)

  describe("with a long connection_wait_delay", function()
    before_each(function()
      start({ connection_wait_delay = 400 })
    end)

    it("sends nothing to the client when another tab becomes active before the delay passes", function()
      local first = assert(sessions.new())
      local second = assert(sessions.new())
      vim.api.nvim_set_current_win(editor)
      move_cursor(3)
      assert.is_true(sessions.activate(1))
      vim.api.nvim_set_current_win(editor)
      local first_client = connect(first)

      assert.is_true(sessions.activate(2))
      vim.api.nvim_set_current_win(editor)

      -- Tab 2 is active now; the delayed send of tab 1 must not reach its client (it gets it when activated again).
      local arrived = criteria.all_of(first_client, "selection_changed", 800)
      assert.equals(0, #arrived)
      assert.equals(2, sessions.state.active)
      assert.is_not_nil(second)
    end)

    it("sends the selection once more when the tab is activated inside the delay and still active after it", function()
      local first = assert(sessions.new())
      local second = assert(sessions.new())
      vim.api.nvim_set_current_win(editor)
      move_cursor(3)
      assert.equals(2, sessions.state.active)
      local first_client = connect(first)

      assert.is_true(sessions.activate(1))
      vim.api.nvim_set_current_win(editor)

      -- The activation resend went out at once, before Claude was ready; the send after the delay is the second one.
      local arrived = criteria.all_of(first_client, "selection_changed", 1000)
      assert.equals(2, #arrived)
      assert.equals(2, arrived[2].params.selection.start.line)
      assert.is_not_nil(second)
    end)
  end)
end)
