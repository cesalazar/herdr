-- Show $SCROLLBACK_FILE (the pane's scrollback) and, when it has content,
-- $SCROLLBACK_SESSION_FILE (the Claude session) as read-only tabs of ANSI
-- text: SGR colours become highlights, rows never wrap, q quits
local namespace = vim.api.nvim_create_namespace('scrollback')

local xterm_colors = {
  '#000000', '#cd0000', '#00cd00', '#cdcd00',
  '#0000ee', '#cd00cd', '#00cdcd', '#e5e5e5',
  '#7f7f7f', '#ff0000', '#00ff00', '#ffff00',
  '#5c5cff', '#ff00ff', '#00ffff', '#ffffff',
}

local hex = function(red, green, blue)
  return string.format('#%02x%02x%02x', red, green, blue)
end

local color_256 = function(index)
  if index < 16 then
    return vim.g['terminal_color_' .. index] or xterm_colors[index + 1]
  end

  if index < 232 then
    local cube = index - 16
    local level = function(step)
      return step == 0 and 0 or 55 + step * 40
    end

    return hex(
      level(math.floor(cube / 36)),
      level(math.floor(cube / 6) % 6),
      level(cube % 6)
    )
  end

  local gray = 8 + (index - 232) * 10
  return hex(gray, gray, gray)
end

-- Reads a 38/48 colour spec starting at codes[index]; returns colour, next
local extended_color = function(codes, index)
  if codes[index] == 5 then
    return color_256(codes[index + 1] or 0), index + 2
  end

  if codes[index] == 2 then
    local red = codes[index + 1] or 0
    local green = codes[index + 2] or 0
    local blue = codes[index + 3] or 0
    return hex(red, green, blue), index + 4
  end

  return nil, index + 1
end

-- The same few colour sequences repeat thousands of times: parse each once
local parsed_params = {}

local parse_params = function(params)
  local codes = parsed_params[params]
  if codes then
    return codes
  end

  codes = {}
  for part in (params .. ';'):gmatch('([^;]*);') do
    codes[#codes + 1] = tonumber(part) or 0
  end

  parsed_params[params] = codes
  return codes
end

local apply_sgr = function(state, params)
  local codes = parse_params(params)

  local index = 1
  while index <= #codes do
    local code = codes[index]
    index = index + 1

    if code == 0 then
      for key in pairs(state) do
        state[key] = nil
      end
    elseif code == 1 then
      state.bold = true
    elseif code == 2 then
      state.dim = true
    elseif code == 3 then
      state.italic = true
    elseif code == 4 then
      state.underline = true
    elseif code == 7 then
      state.reverse = true
    elseif code == 9 then
      state.strikethrough = true
    elseif code == 22 then
      state.bold, state.dim = nil, nil
    elseif code == 23 then
      state.italic = nil
    elseif code == 24 then
      state.underline = nil
    elseif code == 27 then
      state.reverse = nil
    elseif code == 29 then
      state.strikethrough = nil
    elseif code >= 30 and code <= 37 then
      state.fg = color_256(code - 30)
    elseif code >= 90 and code <= 97 then
      state.fg = color_256(code - 90 + 8)
    elseif code >= 40 and code <= 47 then
      state.bg = color_256(code - 40)
    elseif code >= 100 and code <= 107 then
      state.bg = color_256(code - 100 + 8)
    elseif code == 38 then
      state.fg, index = extended_color(codes, index)
    elseif code == 48 then
      state.bg, index = extended_color(codes, index)
    elseif code == 39 then
      state.fg = nil
    elseif code == 49 then
      state.bg = nil
    end
  end
end

local dim_color = vim.api.nvim_get_hl(0, { name = 'Comment', link = false }).fg
local groups = {}
local groups_with_bg = {}
local group_count = 0

local group_for = function(state)
  local fg = state.fg or (state.dim and dim_color or nil)
  local key = table.concat({
    tostring(fg), tostring(state.bg), tostring(state.bold),
    tostring(state.italic), tostring(state.underline),
    tostring(state.reverse), tostring(state.strikethrough),
  }, '|')

  if key == 'nil|nil|nil|nil|nil|nil|nil' then
    return nil
  end

  if not groups[key] then
    group_count = group_count + 1
    groups[key] = 'Scrollback' .. group_count
    vim.api.nvim_set_hl(0, groups[key], {
      fg = fg,
      bg = state.bg,
      bold = state.bold,
      italic = state.italic,
      underline = state.underline,
      reverse = state.reverse,
      strikethrough = state.strikethrough,
    })
    groups_with_bg[groups[key]] = state.bg ~= nil
  end

  return groups[key]
end

-- Drops OSC sequences (hyperlinks, titles) and non-colour CSI sequences
local strip_non_sgr = function(row)
  return row
    :gsub('\27%][^\7\27]*\7', '')
    :gsub('\27%][^\27]*\27\\', '')
    :gsub('\27%[[%d;?]*[A-Za-ln-z]', '')
end

-- Returns the file's plain lines and the highlight marks for their colours.
-- With fills_rows, a background reaching a line's end carries on to the
-- window edge, as session rows do in the terminal
local parse = function(file, fills_rows)
  local lines = {}
  local marks = {}
  local state = {}
  local group = nil
  local is_group_stale = false

  for line_index, raw_row in ipairs(vim.fn.readfile(file)) do
    local row = strip_non_sgr(raw_row)
    local parts = {}
    local column = 0
    local position = 1

    while true do
      local start, finish, params = row:find('\27%[([%d;]*)m', position)
      local chunk = row:sub(position, start and start - 1 or #row)

      if #chunk > 0 then
        if is_group_stale then
          group = group_for(state)
          is_group_stale = false
        end

        if group then
          marks[#marks + 1] = { line_index - 1, column, #chunk, group }
        end

        parts[#parts + 1] = chunk
        column = column + #chunk
      end

      if not start then
        break
      end

      apply_sgr(state, params)
      is_group_stale = true
      position = finish + 1
    end

    lines[line_index] = table.concat(parts)

    local last_mark = marks[#marks]
    if
      fills_rows
      and last_mark
      and last_mark[1] == line_index - 1
      and last_mark[2] + last_mark[3] == column
      and groups_with_bg[last_mark[4]]
    then
      last_mark[5] = true
    end
  end

  return lines, marks
end

-- Fills the current window's buffer with the file, read-only and unwrapped
local show = function(file, name, fills_rows)
  local buffer = vim.api.nvim_get_current_buf()
  local lines, marks = parse(file, fills_rows)
  vim.api.nvim_buf_set_lines(buffer, 0, -1, false, lines)

  for _, mark in ipairs(marks) do
    local line, column, length, group, fills_row = unpack(mark)
    -- hl_eol only paints past a line end the mark spans, so it ends a line on
    vim.api.nvim_buf_set_extmark(buffer, namespace, line, column, {
      end_row = fills_row and line + 1 or line,
      end_col = fills_row and 0 or column + length,
      hl_group = group,
      hl_eol = fills_row,
      strict = false,
    })
  end

  vim.api.nvim_buf_set_name(buffer, name)
  -- Kept when hidden, so switching buffers in one window doesn't drop one
  vim.bo[buffer].bufhidden = 'hide'
  vim.bo[buffer].swapfile = false
  vim.bo[buffer].modified = false
  vim.bo[buffer].modifiable = false
  vim.b[buffer].snacks_indent = false
  vim.b[buffer].miniindentscope_disable = true
  -- No smooth scroll for the opening jump; back on once it has landed
  vim.b[buffer].snacks_scroll = false
  vim.defer_fn(function()
    if vim.api.nvim_buf_is_valid(buffer) then
      vim.b[buffer].snacks_scroll = nil
    end
  end, 100)

  vim.wo.wrap = false
  vim.wo.list = false
  vim.wo.number = false
  vim.wo.relativenumber = false
  vim.wo.signcolumn = 'no'
  vim.wo.foldcolumn = '0'
  vim.wo.statuscolumn = ''
  vim.wo.scrolloff = 0

  vim.keymap.set('n', 'q', '<cmd>qa!<cr>', { buffer = buffer })
  return buffer
end

-- Suspending leaves the popup on a stopped nvim with nothing to resume it
vim.keymap.set({ 'n', 'v', 'i', 't' }, '<C-z>', '<Nop>')

local plain_buffer = show(vim.env.SCROLLBACK_FILE, 'scrollback', false)

-- :w records the top line on screen; scrollback-nvim.sh scrolls the pane to
-- it after nvim exits
vim.bo[plain_buffer].buftype = 'acwrite'
vim.api.nvim_create_autocmd('BufWriteCmd', {
  buffer = plain_buffer,
  callback = function()
    local top_line = tostring(vim.fn.line('w0'))
    vim.fn.writefile({ top_line }, vim.env.SCROLLBACK_RESULT)
    vim.bo[plain_buffer].modified = false
  end,
})

-- Puts the cursor on a turn marker (SEARCH_PATTERN, the n/N needle set by
-- scrollback-nvim.sh): the first one on screen when the view must keep the
-- pane's scroll position, else the last one above the cursor
local land_on_marker = function(keeps_screen)
  local pattern = vim.env.SEARCH_PATTERN or ''
  if pattern == '' then
    return
  end

  if keeps_screen then
    local last_row = vim.fn.line('w0') + vim.api.nvim_win_get_height(0) - 1
    pcall(vim.fn.search, pattern, 'cW', last_row)
  else
    pcall(vim.fn.search, pattern, 'bc')
  end
end

-- Session lines aren't pane rows, so this tab has no :w and opens at the end
local session_file = vim.env.SCROLLBACK_SESSION_FILE
local has_session = session_file and vim.fn.getfsize(session_file) > 0
if has_session then
  vim.cmd('tabnew')
  local session_buffer = show(session_file, 'session', true)
  vim.bo[session_buffer].buftype = 'nofile'
  vim.cmd('normal! G')
  -- Placed once the tab line shows, so its row doesn't shift the jump below
  vim.cmd('tabfirst')
end

-- Both tabs start at the bottom; N/n walk the turn anchors from there
vim.cmd('normal! G')

-- A tab or buffer switched to lands at the bottom too, like its first open;
-- deferred because nvim (and some plugins) restore the saved view after the
-- enter event, which would undo an immediate jump — so snap early and again
-- late, whichever wins. BufWinEnter covers :bn/:bp in a single window.
local snap_bottom = function()
  for _, delay in ipairs({ 20, 200 }) do
    vim.defer_fn(function()
      pcall(vim.api.nvim_win_set_cursor, 0, { vim.fn.line('$'), 0 })
    end, delay)
  end
end
vim.api.nvim_create_autocmd({ 'TabEnter', 'WinEnter', 'BufWinEnter' }, {
  callback = snap_bottom,
})

if has_session and vim.env.SCROLLBACK_FOCUS == 'session' then
  vim.cmd('tablast')
end
