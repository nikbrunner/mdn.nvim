local scenario = assert(vim.env.MDN_SCREEN_SCENARIO, "screen scenario is required")
assert(#vim.api.nvim_list_uis() > 0, "screen scenarios require an attached UI")

vim.opt.runtimepath:prepend(vim.uv.cwd())

local Config = require("mdn.config")
Config.setup()
local Render = require("mdn.render")
Render.setup()
local Conceal = require("mdn.conceal")
Conceal.setup()

local buf = vim.api.nvim_create_buf(false, true)
vim.api.nvim_set_current_buf(buf)
vim.bo[buf].filetype = "markdown"

local function screen_text(win, row, width)
  local pos = vim.fn.win_screenpos(win)
  local chars = {}
  for col = pos[2], pos[2] + width - 1 do
    chars[#chars + 1] = vim.fn.screenstring(pos[1] + row - 1, col)
  end
  return table.concat(chars)
end

local function equal(expected, actual)
  assert(expected == actual, ("expected %q, got %q"):format(expected, actual))
end

local function wait_for_screen(check, message)
  local ok = vim.wait(2000, function()
    vim.treesitter.get_parser(buf, "markdown"):parse()
    vim.cmd("redraw!")
    return check()
  end, 10)
  assert(ok, message)
end

if scenario == "link" then
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "before",
    "[label](https://example.com)next",
    "```lua",
    "payload",
    "```",
    "after",
  })
  vim.api.nvim_win_set_cursor(win, { 1, 0 })
  Render.render(buf)
  vim.treesitter.start(buf, "markdown")
  wait_for_screen(function()
    return screen_text(win, 2, 9) == "labelnext"
  end, "link never rendered without a trailing gap")

  equal("labelnext", screen_text(win, 2, 9))
  equal("       ", screen_text(win, 3, 7))
  equal("payload", screen_text(win, 4, 7))
  equal("       ", screen_text(win, 5, 7))
  equal("after", screen_text(win, 6, 5))
elseif scenario == "table" then
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "before",
    "| `a` | [ ] |",
    "| --- | :-: |",
    "| **b** | x \\| y |",
    "",
    "`c` after",
  })
  vim.api.nvim_win_set_cursor(win, { 1, 0 })
  Render.render(buf)
  vim.treesitter.start(buf, "markdown")
  wait_for_screen(function()
    return screen_text(win, 6, 7) == "c after"
  end, "inline conceal never rendered outside the table")

  equal("│ `a`   │ [ ]    │", screen_text(win, 2, 18))
  equal("┝━━━━━━━┿━━━━━━━━┥", screen_text(win, 3, 18))
  equal("│ **b** │ x \\| y │", screen_text(win, 4, 18))

  vim.api.nvim_win_set_cursor(win, { 3, 0 })
  wait_for_screen(function()
    return screen_text(win, 3, 18) == "| ---━━ | :-:━━━ |"
  end, "cursor row never revealed delimiter source")
elseif scenario == "table_scroll" then
  vim.g.MDN_SCREEN_ASYNC = true
  vim.cmd("vsplit")
  local win = vim.api.nvim_get_current_win()
  vim.cmd("wincmd p | enew | wincmd p")
  vim.api.nvim_win_set_width(win, 40)
  local wo = vim.wo[win]
  wo.wrap, wo.linebreak, wo.breakindent = true, true, true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "[top](u)",
    "",
    "| When | What | Skill |",
    "| --- | :-: | --- |",
    "| I hand it over              | Turns it into `notes` that link | `x` |",
    "| a漢字漢字漢 | c | d |",
    "| missing",
    "",
    "> | quoted cell that is too long for it | b |",
    "> | - | - |",
    "",
    "after",
  })
  vim.api.nvim_win_set_cursor(win, { 2, 0 })
  Render.attach(buf)
  vim.treesitter.start(buf, "markdown")

  local views = {
    first = {
      "│ When           │ What                 ",
      "┝━━━━━━━━━━━━━━━━┿━━━━━━━━━━━━━━━━━━━━━━",
      "│ I hand it over │ Turns it into `notes`",
      "│ a漢字漢字漢    │ c                    ",
      "│ missing        │                      ",
    },
    second = {
      "     │ What                            │",
      "━━━━━┿━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┿",
      "over │ Turns it into `notes` that link │",
      "     │ c                               │",
      "     │                                 │",
    },
    last = {
      "hat                            │ Skill │",
      "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┿━━━━━━━┥",
      "urns it into `notes` that link │ `x`   │",
      "                               │ d     │",
      "                               │       │",
    },
  }
  local function shows(rows)
    for i, expected in ipairs(rows) do
      if screen_text(win, i + 2, 40) ~= expected then
        return false
      end
    end
    return screen_text(win, 12, 5) == "after"
  end
  local function cursor_on(row, text)
    local col = vim.fn.col(".")
    return vim.fn.line(".") == row and vim.api.nvim_get_current_line():sub(col, col + #text - 1) == text
  end

  local steps = {
    {
      keys = "",
      check = function()
        return shows(views.first) and screen_text(win, 9, 40) == "> │ quoted cell that is too long for it "
      end,
    },
    {
      keys = "jjjl",
      check = function()
        return shows(views.first) and cursor_on(5, " I hand") and wo.concealcursor == "nvc"
      end,
    },
    {
      keys = "fT",
      check = function()
        return shows(views.second) and vim.fn.screencol() == 8
      end,
    },
    {
      keys = "j",
      check = function()
        return shows(views.second) and cursor_on(6, "c |")
      end,
    },
    {
      keys = "k",
      check = function()
        return shows(views.second) and cursor_on(5, "Turns") and vim.fn.screencol() == 8
      end,
    },
    {
      keys = "gjgk",
      check = function()
        return shows(views.second) and cursor_on(5, "Turns") and vim.fn.screencol() == 8
      end,
    },
    {
      keys = "$",
      check = function()
        return shows(views.last) and vim.fn.screencol() == 40
      end,
    },
    {
      keys = "Vk",
      check = function()
        return shows(views.last)
      end,
    },
    {
      keys = "<Esc>5G0",
      check = function()
        return shows(views.first) and vim.fn.screencol() == 1
      end,
    },
    {
      keys = "8Ggk",
      check = function()
        return shows(views.first) and cursor_on(7, "| missing") and vim.fn.screencol() == 1
      end,
    },
    {
      keys = "lllgkgk",
      check = function()
        return shows(views.first) and cursor_on(5, " hand") and vim.fn.screencol() == 4
      end,
    },
    {
      keys = "gjgjgj",
      check = function()
        return vim.fn.line(".") == 8 and vim.fn.getcurpos()[5] == 4
      end,
    },
    {
      keys = "gk",
      check = function()
        return shows(views.first) and vim.fn.line(".") == 7 and vim.fn.screencol() == 4
      end,
    },
    {
      keys = "gg",
      check = function()
        return screen_text(win, 1, 8) == "[top](u)" and wo.concealcursor == ""
      end,
    },
    {
      keys = "5G<Cmd>vertical resize 60<CR>",
      check = function()
        return screen_text(win, 4, 60)
            == "┝━━━━━━━━━━━━━━━━┿━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┿━━━━━━━┥"
          and screen_text(win, 12, 5) == "after"
      end,
    },
    {
      keys = "<Cmd>setlocal conceallevel=0<CR>",
      check = function()
        return screen_text(win, 3, 24) == "| When | What | Skill | "
      end,
    },
  }

  local function finish(message)
    if message then
      io.stderr:write(message .. "\n")
      vim.cmd("cquit")
    end
    vim.g.MDN_SCREEN_DONE = true
    vim.cmd("qa!")
  end
  local function run_step(index)
    local step = steps[index]
    if not step then
      finish()
      return
    end
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(step.keys, true, false, true), "n", false)
    local deadline = vim.uv.hrtime() + 1e9
    local function tick()
      vim.cmd("redraw")
      if step.check() then
        run_step(index + 1)
      elseif vim.uv.hrtime() < deadline then
        vim.defer_fn(tick, 10)
      else
        local screen = {}
        for row = 1, 13 do
          screen[row] = screen_text(win, row, vim.api.nvim_win_get_width(win))
        end
        local cursor = vim.inspect(vim.fn.getcurpos()):gsub("%s+", " ")
        finish(
          ("step %d (%s) at %s, screen column %d:\n%s"):format(
            index,
            step.keys,
            cursor,
            vim.fn.screencol(),
            table.concat(screen, "\n")
          )
        )
      end
    end
    vim.defer_fn(tick, 20)
  end
  vim.defer_fn(function()
    run_step(1)
  end, 20)
elseif scenario == "insert" then
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "```lua", "payload", "```", "after" })
  vim.api.nvim_win_set_cursor(win, { 3, 0 })
  Render.render(buf)
  vim.treesitter.start(buf, "markdown")
  wait_for_screen(function()
    return screen_text(win, 2, 7) == "payload" and screen_text(win, 3, 10):match("```") ~= nil
  end, "initial fence screen did not stabilize")
  equal("       ", screen_text(win, 1, 7))
  equal("payload", screen_text(win, 2, 7))
  assert(screen_text(win, 3, 10):match("```"))
  equal("after", screen_text(win, 4, 5))

  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("Oinserted<Esc>", true, false, true), "x", false)
  equal("inserted", vim.api.nvim_buf_get_lines(buf, 2, 3, false)[1])
  vim.api.nvim_win_set_cursor(win, { 3, 0 })
  local during = {}
  _G.mdn_render_capture_insert = function()
    vim.treesitter.get_parser(buf, "markdown"):parse()
    vim.cmd("redraw!")
    during.mode = vim.api.nvim_get_mode().mode
    during.payload = screen_text(win, 3, 9)
    during.opening = screen_text(win, 1, 7)
    during.closing = screen_text(win, 4, 7)
  end
  vim.api.nvim_feedkeys(
    vim.api.nvim_replace_termcodes("A!<Cmd>lua _G.mdn_render_capture_insert()<CR><Esc>", true, false, true),
    "x",
    false
  )
  equal("i", during.mode)
  equal("inserted!", during.payload)
  equal("       ", during.opening)
  equal("       ", during.closing)

  equal("inserted!", vim.api.nvim_buf_get_lines(buf, 2, 3, false)[1])
  vim.api.nvim_win_set_cursor(win, { 4, 0 })
  wait_for_screen(function()
    return screen_text(win, 4, 10):match("```") ~= nil
  end, "closing fence source did not return on its cursor line")
  equal("       ", screen_text(win, 1, 7))
  equal("payload", screen_text(win, 2, 7))
  equal("inserted!", screen_text(win, 3, 9))
  assert(screen_text(win, 4, 10):match("```"))
elseif scenario == "conceal" then
  vim.g.MDN_SCREEN_ASYNC = true
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "- [ ] first",
    "- [x] second",
    "- [ ] third",
  })
  vim.wo.conceallevel = 2
  vim.api.nvim_win_set_cursor(win, { 1, 0 })
  Conceal.render(buf)

  local function contains(row, text)
    return screen_text(win, row, 20):find(text, 1, true) ~= nil
  end
  local function equals(row, text)
    return screen_text(win, row, #text) == text
  end
  local function finish(ok, message)
    if not ok then
      io.stderr:write(message .. "\n")
      vim.cmd("cquit")
      return
    end
    vim.g.MDN_SCREEN_DONE = true
    vim.cmd("qa!")
  end
  local function poll(check, message, next)
    local deadline = vim.uv.hrtime() + 2e9
    local function tick()
      vim.cmd("redraw!")
      if check() then
        next()
      elseif vim.uv.hrtime() < deadline then
        vim.defer_fn(tick, 10)
      else
        finish(false, message)
      end
    end
    vim.schedule(tick)
  end
  local steps = {
    {
      keys = "<C-v>j",
      check = function()
        return vim.fn.mode(1) == "\22"
          and equals(1, "- [ ] first")
          and equals(2, "- [x] second")
          and contains(3, "󰄱")
      end,
      message = "Visual Block selection did not reveal its rows and preserve the unselected row",
    },
    {
      keys = "j",
      check = function()
        return vim.fn.mode(1) == "\22"
          and equals(1, "- [ ] first")
          and equals(2, "- [x] second")
          and equals(3, "- [ ] third")
      end,
      message = "expanding the Visual Block did not reveal the added row",
    },
    {
      keys = "k",
      check = function()
        return vim.fn.mode(1) == "\22"
          and equals(1, "- [ ] first")
          and equals(2, "- [x] second")
          and contains(3, "󰄱")
      end,
      message = "shrinking the Visual Block did not restore conceal outside the selection",
    },
    {
      keys = "<Esc>",
      check = function()
        return vim.fn.mode(1) == "n" and contains(1, "󰄱")
      end,
      message = "conceal did not return after leaving Visual Block mode",
    },
    {
      keys = "j<C-v>k",
      check = function()
        return vim.fn.mode(1) == "\22"
          and contains(1, "󰄱")
          and equals(2, "- [x] second")
          and equals(3, "- [ ] third")
      end,
      message = "upward Visual Block selection did not reveal all selected rows",
    },
    {
      keys = "<Esc>",
      check = function()
        return vim.fn.mode(1) == "n" and contains(1, "󰄱") and contains(3, "󰄱")
      end,
      message = "conceal did not return after upward selection",
    },
  }
  local function run_step(index)
    local step = steps[index]
    if not step then
      finish(true)
      return
    end
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes(step.keys, true, false, true), "n", false)
    poll(step.check, step.message, function()
      run_step(index + 1)
    end)
  end

  poll(
    function()
      return contains(2, "󰄲")
    end,
    "checkboxes were not concealed before selection",
    function()
      run_step(1)
    end
  )
elseif scenario == "windows" then
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "```lua",
    "payload",
    "```",
    "[label](https://example.com)",
    "after",
  })
  Render.render(buf)
  vim.treesitter.start(buf, "markdown")
  local first_win = vim.api.nvim_get_current_win()
  vim.cmd("vsplit")
  local second_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_cursor(first_win, { 1, 0 })
  vim.api.nvim_win_set_cursor(second_win, { 4, 0 })

  vim.api.nvim_set_current_win(first_win)
  wait_for_screen(function()
    return screen_text(first_win, 1, 28):match("```lua") ~= nil
  end, "first window did not reveal fence source")
  assert(screen_text(first_win, 1, 28):match("```lua"))
  wait_for_screen(function()
    return screen_text(first_win, 4, 5) == "label"
  end, "first window did not conceal link source")

  vim.api.nvim_set_current_win(second_win)
  wait_for_screen(function()
    return screen_text(second_win, 4, 28):match("%[label%]") ~= nil
  end, "second window did not reveal link source")
  wait_for_screen(function()
    return screen_text(second_win, 1, 5) == "     "
  end, "second window did not conceal fence source")
  assert(screen_text(second_win, 4, 28):match("%[label%]"))
elseif scenario == "wrap" then
  vim.cmd("vsplit")
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_width(win, 44)
  local wo = vim.wo[win]
  wo.wrap, wo.linebreak, wo.breakindent, wo.number = true, true, true, false
  wo.breakindentopt = "list:-1"
  vim.bo[buf].formatlistpat = [[^\s*\d\+\.\s\+\|^\s*[-*+]\s\+]]
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, {
    "top",
    "See the [documentation page](https://example.com/a/very/long/path) for every detail you need.",
    "- [ ] A checkbox task whose text is long enough that it has to wrap.",
  })
  vim.api.nvim_win_set_cursor(win, { 1, 0 })
  Render.attach(buf)
  Conceal.render(buf)
  vim.treesitter.start(buf, "markdown")
  wait_for_screen(function()
    return screen_text(win, 2, 43) == "See the documentation page for every detail"
  end, "link never wrapped at its concealed width")

  equal("you need.", vim.trim(screen_text(win, 3, 44)))
  equal("  that it has to wrap.", screen_text(win, 5, 22))

  vim.api.nvim_win_set_cursor(win, { 2, 0 })
  wait_for_screen(function()
    return screen_text(win, 2, 9) == "See the ["
  end, "cursor row never revealed link source")
elseif scenario == "horizontal_rule" then
  vim.cmd("vsplit")
  local win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_width(win, 30)
  local wo = vim.wo[win]
  wo.wrap, wo.number, wo.conceallevel = true, false, 2
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "top", "", "---", "", ("-"):rep(70), "", "after" })
  vim.api.nvim_win_set_cursor(win, { 1, 0 })
  Conceal.render(buf)
  local fill = ("╌"):rep(30)
  wait_for_screen(function()
    return screen_text(win, 3, 30) == fill
  end, "rule never filled the window width")
  equal(fill, screen_text(win, 5, 30))
  equal((" "):rep(30), screen_text(win, 6, 30))
  equal("after", screen_text(win, 7, 5))

  vim.api.nvim_win_set_cursor(win, { 3, 0 })
  Conceal.render(buf)
  wait_for_screen(function()
    return screen_text(win, 3, 30) == "---" .. (" "):rep(27)
  end, "cursor row never revealed the rule source")
else
  error("unknown screen scenario: " .. scenario)
end
