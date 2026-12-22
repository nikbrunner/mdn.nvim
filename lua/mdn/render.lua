---@module 'mdn.render'

local Config = require("mdn.config")
local Table = require("mdn.table")
local M = {}

local fence_query_text = [[
(fenced_code_block
  (fenced_code_block_delimiter) @conceal)

(fenced_code_block
  (info_string
    (language) @conceal))

(pipe_table) @table
]]

---@type vim.treesitter.Query?
local fence_query
---@type integer[]
local autocmds = {}
local highlight_query_ready = false

local function get_fence_query()
  if fence_query then
    return fence_query
  end

  local ok, query = pcall(vim.treesitter.query.parse, "markdown", fence_query_text)
  if ok then
    fence_query = query
  end
  return fence_query
end

local function loaded_markdown_highlighters()
  local ok, highlighter = pcall(require, "vim.treesitter.highlighter")
  if not ok then
    return {}
  end

  local active = {}
  for buf in pairs(highlighter.active) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "markdown" then
      active[#active + 1] = buf
    end
  end
  return active
end

local function prepare_highlight_query()
  local ok, query = pcall(vim.treesitter.query.get, "markdown", "highlights")
  if not ok or not query or not query.info or not query.info.patterns or not query.query then
    return false
  end

  local active = loaded_markdown_highlighters()
  local prepared = false
  for pattern, directives in pairs(query.info.patterns) do
    for _, directive in ipairs(directives) do
      if directive[1] == "set!" and directive[2] == "conceal_lines" then
        if type(query.query.disable_pattern) ~= "function" then
          return false
        end
        local disabled = pcall(query.query.disable_pattern, query.query, pattern)
        if not disabled then
          return false
        end
        prepared = true
        break
      end
    end
  end

  if not prepared then
    return true
  end

  query.has_conceal_line = false
  for _, buf in ipairs(active) do
    pcall(vim.treesitter.stop, buf)
  end
  for _, buf in ipairs(active) do
    pcall(vim.treesitter.start, buf, "markdown")
  end
  return true
end

local function set_conceal(buf, row, start_col, end_col, char)
  vim.api.nvim_buf_set_extmark(buf, Config.render_ns, row, start_col, {
    end_col = end_col,
    conceal = char,
    priority = 200,
  })
end

---Text columns every window showing the buffer has room for.
---shortcut: extmarks are shared by all windows, so the narrowest one decides; use a namespace per window if that hurts.
---@param buf integer
---@return integer? columns `math.huge` without 'wrap', nil when no window conceals
local function text_width(buf)
  local width
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    if vim.wo[win].conceallevel > 0 then
      local columns = math.huge
      if vim.wo[win].wrap then
        columns = vim.api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff
      end
      width = math.min(width or math.huge, columns)
    end
  end
  return width
end

---@class MdnTableView
---@field row integer First row of the table under the cursor
---@field left integer First table column on screen
---@field revealed? integer Row that shows its source

---@type table<integer, MdnTableView> By buffer
local views = {}

local function table_width(widths)
  local total = 1
  for _, width in ipairs(widths) do
    total = total + width + 3
  end
  return total
end

---Draw one table row, keeping only the columns from `left` up to `right`.
---@param buf integer
---@param r MdnTableRow
---@param widths integer[]
---@param left integer
---@param right integer
local function render_row(buf, r, widths, left, right)
  local x = 0
  local texts = {}

  local function hide(from, to)
    if to > from then
      set_conceal(buf, r.row, from, to, "")
    end
  end

  local function symbol(col, char)
    set_conceal(buf, r.row, col, col + 1, x >= left and x < right and char or "")
    x = x + 1
  end

  -- Conceal has no effect on inline text, so it is clipped here. Every character is one column wide.
  local function inline(col, text)
    local from = math.max(left - x, 0)
    local to = math.min(right - x, vim.fn.strchars(text))
    if to > from then
      texts[col] = (texts[col] or "") .. vim.fn.strcharpart(text, from, to - from)
    end
    x = x + vim.fn.strchars(text)
  end

  local function source(from, text)
    local width = vim.fn.strdisplaywidth(text)
    if x >= left and x + width <= right then
      x = x + width
      return
    end
    local hidden = from
    for _, char in ipairs(vim.fn.split(text, "\\zs")) do
      local stop = x + vim.fn.strdisplaywidth(char)
      if stop > left and x < right then
        hide(hidden, from)
        hidden = from + #char
        if x < left or stop > right then
          set_conceal(buf, r.row, from, hidden, " ")
        end
      end
      from = from + #char
      x = stop
    end
    hide(hidden, from)
  end

  local offset = #r.prefix
  local first_pipe, pipe, last_pipe, fill = "│", "│", "│", " "
  if r.delimiter then
    first_pipe, pipe, last_pipe, fill = "┝", "┿", "┥", "━"
  end

  if r.cells[1].first == 0 then
    inline(offset, first_pipe)
  else
    symbol(offset + r.cells[1].first - 1, first_pipe)
  end
  for i, width in ipairs(widths) do
    local cell = r.cells[i]
    local separator = i == #widths and last_pipe or pipe
    if not cell then
      inline(#r.line, fill:rep(width + 2) .. separator)
    else
      local first, last = offset + cell.first, offset + cell.last
      local content = offset + cell.content
      local stop = content + #cell.text
      if r.delimiter then
        local drawn = math.min(last - first, width + 2)
        for col = first, first + drawn - 1 do
          symbol(col, fill)
        end
        hide(first + drawn, last)
        inline(stop, fill:rep(width + 2 - drawn))
      else
        if content == first then
          inline(first, " ")
        else
          source(first, " ")
          hide(first + 1, content)
        end
        source(content, cell.text)
        local gap = width + 1 - vim.fn.strdisplaywidth(cell.text)
        local spaces = math.min(last - stop, gap)
        source(stop, (" "):rep(spaces))
        hide(stop + spaces, last)
        inline(last, (" "):rep(gap - spaces))
      end
      if last < #r.line then
        symbol(last, separator)
      else
        inline(last, separator)
      end
    end
  end

  for col, text in pairs(texts) do
    vim.api.nvim_buf_set_extmark(buf, Config.render_ns, r.row, col, {
      virt_text = { { text, "Conceal" } },
      virt_text_pos = "inline",
      hl_mode = "combine",
    })
  end
end

local function render_table(buf, tbl, available)
  local rows, widths = Table.measure(buf, tbl)
  local total = table_width(widths)
  available = available - vim.fn.strdisplaywidth(rows[1].prefix)
  ---@type MdnTableView?
  local view = views[buf]
  if view and view.row ~= rows[1].row then
    view = nil
  end
  local left = view and math.max(math.min(view.left, total - available), 0) or 0

  for _, r in ipairs(rows) do
    if not (view and view.revealed == r.row and total > available) then
      render_row(buf, r, widths, left, left + available)
    end
  end
end

---Where a buffer column sits in the drawn table.
---@param r MdnTableRow
---@param widths integer[]
---@param col integer 0-indexed byte column
---@return integer x 0-indexed table column
---@return integer first Left border of the cell
---@return integer last Right border of the cell
local function locate(r, widths, col)
  col = col - #r.prefix
  local start = 0
  for i, cell in ipairs(r.cells) do
    local stop = start + widths[i] + 3
    if col < cell.first then
      return start, start, start
    elseif col < cell.last then
      local inside = r.delimiter and col - cell.first
        or col < cell.content and 0
        or 1 + vim.fn.strdisplaywidth(cell.text:sub(1, col - cell.content))
      return start + 1 + math.min(inside, widths[i] + 1), start, stop
    elseif col == cell.last then
      return stop, start, stop
    end
    start = stop
  end
  return start, start, start
end

---Buffer column drawn at a table column, or the end of the cell's text in its padding.
---@param r MdnTableRow
---@param widths integer[]
---@param x integer 0-indexed table column
---@return integer col 0-indexed byte column
local function column_at(r, widths, x)
  local start = 0
  for i, cell in ipairs(r.cells) do
    if x <= start then
      return #r.prefix + math.max(cell.first - 1, 0)
    end
    local stop = start + widths[i] + 3
    if x < stop then
      if r.delimiter then
        return #r.prefix + math.min(cell.first + x - start - 1, math.max(cell.last - 1, cell.first))
      end
      local used, col = start + 2, cell.content
      for _, char in ipairs(vim.fn.split(cell.text, "\\zs")) do
        used = used + vim.fn.strdisplaywidth(char)
        if used > x then
          break
        end
        col = col + #char
      end
      return #r.prefix + math.min(col, math.max(cell.last - 1, cell.first))
    end
    start = stop
  end
  return math.max(#r.line - 1, 0)
end

---@type table<string, string> 'concealcursor' to restore, by window and buffer
local concealcursor = {}

---Keep table rows drawn under the cursor, so moving through them leaves the layout alone.
---@param win integer
---@param buf integer
---@param drawn boolean
local function keep_drawn(win, buf, drawn)
  local key = win .. ":" .. buf
  local options = vim.wo[win][0]
  if drawn and not concealcursor[key] then
    concealcursor[key] = options.concealcursor
    options.concealcursor = "nvc" .. (options.concealcursor:find("i") and "i" or "")
  elseif not drawn and concealcursor[key] then
    if options.concealcursor:find("^nvc") then
      options.concealcursor = concealcursor[key]
    end
    concealcursor[key] = nil
  end
end

---@class MdnTableCursor
---@field line integer
---@field curswant integer
---@field x? integer Table column vertical moves keep
---@field column? integer Screen column of `x`, 1-indexed

---@type table<integer, MdnTableCursor> Cursor before the last move, by buffer
local cursors = {}

-- The last two keys after mappings. `gj` and `gk` count hidden text as extra
-- screen lines and change the remembered column, so they are told apart by key.
local last_keys = ""

---Scroll the table under the cursor sideways until the cursor's cell is on screen.
---@param buf integer Buffer shown in the current window
local function follow(buf)
  if not highlight_query_ready then
    return
  end
  local win = vim.api.nvim_get_current_win()
  local root = require("mdn.syntax").tree(buf)
  local available = vim.wo[win].conceallevel > 0 and text_width(buf)
  if not root or not available then
    keep_drawn(win, buf, false)
    return
  end

  local mode = vim.fn.mode()
  local _, line, col, _, curswant = unpack(vim.fn.getcurpos())
  local row = line - 1
  local other = mode:match("[vV\22]") and vim.fn.line("v") - 1 or row
  local touches = false
  local query = assert(get_fence_query())
  for id in query:iter_captures(root, buf, math.min(row, other), math.max(row, other) + 1) do
    touches = touches or query.captures[id] == "table"
  end
  keep_drawn(win, buf, touches)

  local previous = cursors[buf]
  local vertical = false
  if previous and previous.line ~= line and not mode:match("^[iR]") then
    if last_keys == "gj" or last_keys == "gk" then
      vertical = true
      curswant = previous.curswant
    else
      vertical = previous.curswant == curswant and curswant < vim.v.maxcol
    end
  end
  local view = views[buf]
  local cursor = { line = line, curswant = curswant }
  local next_view
  local tbl = touches and Table.at(root, buf, row)
  if tbl then
    local rows, widths = Table.measure(buf, tbl)
    local current
    for _, r in ipairs(rows) do
      current = r.row == row and r or current
    end
    if current then
      local prefix = vim.fn.strdisplaywidth(current.prefix)
      local total = table_width(widths)
      available = available - prefix
      local same = view and view.row == rows[1].row
      local left = same and view.left or 0
      if vertical and previous then
        -- Neovim keeps the column by counting hidden text, so the drawn column is restored here.
        cursor.x = same and previous.x or math.min(curswant - 1 - prefix, available - 1)
        vim.fn.cursor({ line, column_at(current, widths, cursor.x) + 1, 0, curswant })
      else
        local x, first, last = locate(current, widths, col - 1)
        cursor.x = x
        if last - first >= available then
          first, last = x, x
        end
        if first < left then
          left = first
        elseif last >= left + available then
          left = last - available + 1
        end
      end
      next_view = {
        row = rows[1].row,
        left = math.max(math.min(left, total - available), 0),
        revealed = mode:match("^[iR]") and row or nil,
      }
      cursor.column = cursor.x - next_view.left + prefix + 1
    end
  end
  if not next_view and vertical and previous and previous.column then
    cursor.curswant = previous.column
    vim.fn.cursor({ line, math.max(vim.fn.virtcol2col(win, line, cursor.curswant), 1), 0, cursor.curswant })
  end
  cursors[buf] = cursor
  if not vim.deep_equal(view, next_view) then
    views[buf] = next_view
    M.render(buf)
  end
end

---Apply configured rendering options to every window displaying a buffer.
---@param buf integer Buffer id
function M.apply_windows(buf)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].filetype ~= "markdown" then
    return
  end

  local applied = ("%d:%d:%s"):format(buf, Config.rendering.conceallevel, Config.rendering.concealcursor)
  for _, win in ipairs(vim.fn.win_findbuf(buf)) do
    -- Once per window and buffer, so a later manual change to these options stays.
    if vim.w[win].mdn_rendering ~= applied then
      vim.w[win].mdn_rendering = applied
      vim.wo[win][0].conceallevel = Config.rendering.conceallevel
      vim.wo[win][0].concealcursor = Config.rendering.concealcursor
    end
  end
end

---Render fences and tables in a Markdown buffer.
---@param buf integer Buffer id
function M.render(buf)
  vim.validate("buf", buf, "number")
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end

  vim.api.nvim_buf_clear_namespace(buf, Config.render_ns, 0, -1)
  if vim.bo[buf].filetype ~= "markdown" or not highlight_query_ready then
    return
  end

  local query = get_fence_query()
  local parser_ok, parser = pcall(vim.treesitter.get_parser, buf, "markdown")
  if not query or not parser_ok or not parser then
    return
  end

  local parse_ok, trees = pcall(parser.parse, parser)
  if not parse_ok or not trees or not trees[1] then
    return
  end

  local available = text_width(buf)
  local ok = pcall(function()
    for id, node in query:iter_captures(trees[1]:root(), buf, 0, -1) do
      local capture = query.captures[id]
      local start_row, start_col, end_row, end_col = node:range()
      if capture == "table" then
        if available then
          render_table(buf, node, available)
        end
      else
        vim.api.nvim_buf_set_extmark(buf, Config.render_ns, start_row, start_col, {
          end_row = end_row,
          end_col = end_col,
          conceal = "",
          priority = 200,
        })
      end
    end
  end)
  if not ok then
    vim.api.nvim_buf_clear_namespace(buf, Config.render_ns, 0, -1)
  end
end

---Apply window options and render a Markdown buffer.
---@param buf integer Buffer id
function M.attach(buf)
  M.apply_windows(buf)
  M.render(buf)
end

local function refresh(args)
  if vim.bo[args.buf].filetype == "markdown" then
    M.attach(args.buf)
  end
end

---Enable hybrid Markdown rendering.
function M.setup()
  highlight_query_ready = prepare_highlight_query()

  vim.on_key(function(key)
    last_keys = (last_keys .. key):sub(-2)
  end, Config.render_ns)

  for _, autocmd in ipairs(autocmds) do
    pcall(vim.api.nvim_del_autocmd, autocmd)
  end
  autocmds = {
    vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter" }, {
      group = Config.augroup,
      pattern = "*",
      callback = refresh,
    }),
    vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
      group = Config.augroup,
      pattern = "*",
      callback = function(args)
        if vim.bo[args.buf].filetype == "markdown" then
          M.render(args.buf)
        end
      end,
    }),
    vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "ModeChanged", "BufEnter", "WinEnter" }, {
      group = Config.augroup,
      pattern = "*",
      callback = function()
        local buf = vim.api.nvim_get_current_buf()
        if vim.bo[buf].filetype == "markdown" then
          follow(buf)
        end
      end,
    }),
    vim.api.nvim_create_autocmd("WinNew", {
      group = Config.augroup,
      pattern = "*",
      callback = function()
        -- A split copies window options, so it also needs the value to restore.
        local buf = vim.api.nvim_get_current_buf()
        local source = vim.fn.win_getid(vim.fn.winnr("#"))
        concealcursor[vim.api.nvim_get_current_win() .. ":" .. buf] = concealcursor[source .. ":" .. buf]
      end,
    }),
    vim.api.nvim_create_autocmd("WinResized", {
      group = Config.augroup,
      pattern = "*",
      callback = function()
        for _, win in ipairs(vim.v.event.windows) do
          M.render(vim.api.nvim_win_get_buf(win))
        end
      end,
    }),
    vim.api.nvim_create_autocmd("OptionSet", {
      group = Config.augroup,
      pattern = { "conceallevel", "wrap", "number", "relativenumber", "signcolumn", "foldcolumn" },
      callback = function()
        M.render(vim.api.nvim_get_current_buf())
      end,
    }),
  }

  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "markdown" then
      M.attach(buf)
    end
  end
end

return M
