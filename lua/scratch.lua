local M = {}

local buffer = require "buffer"
local filetypes = require "filetypes"
local region = require "text.region"
local status = require "status"
local tracked_region = require "text.tracked_region"
local utils = require "utils"

---@return integer
function M.open_with_current_cursor_as_origin()
  local origin_buffer = vim.api.nvim_get_current_buf()
  local origin_window = vim.api.nvim_get_current_win()

  local cursor = vim.api.nvim_win_get_cursor(origin_window)
  local line, column = cursor[1], cursor[2]

  local region_ = region.from {
    buffer_number = origin_buffer,
    line_begin = line,
    column_begin = column,
    line_end = line,
    column_end = column - 1,
    type_ = "char",
  }

  vim.api.nvim_buf_set_mark(origin_buffer, "[", line, column, {})
  vim.api.nvim_buf_set_mark(origin_buffer, "]", line, column - 1, {})

  local filetype = filetypes.at {
    buffer_number = origin_buffer,
    line = line,
    column = column,
  }

  local buffer_ = M.open()
  vim.opt_local.filetype = filetype
  vim.opt_local.statusline = status.buffer_statusline(region_.buffer_number)

  vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, region_.lines)

  M.bind_substitute_origin {
    binding_buffer_number = buffer_,
    origin_region = region_,
    origin_window_number = origin_window,
  }

  return buffer_
end

---@return integer
function M.open()
  local buffer_ = vim.api.nvim_create_buf(false, true)
  vim.cmd.sbuffer(buffer_)

  vim.cmd.clearjumps()

  local wipeout = vim.api.nvim_create_autocmd({ "BufWinLeave" }, {
    buf = buffer_,
    callback = function()
      vim.schedule(function()
        utils.try(vim.cmd, [[bwipeout! ]] .. buffer_)
      end)
    end,
    once = true,
  })
  vim.keymap.set("n", [[ZM]], function()
    utils.try(vim.api.nvim_del_autocmd, wipeout)
    buffer.as_temporary(buffer_)
  end, {
    buffer = buffer_,
    desc = [[Make scratch window a temporary file]],
  })

  return buffer_
end

---@class SubstituteOriginInput
---@field binding_buffer_number integer
---@field origin_region Region
---@field origin_window_number integer

---@param substitute_origin_input SubstituteOriginInput
---@return nil
function M.bind_substitute_origin(substitute_origin_input)
  local tracked =
    tracked_region.from_region(substitute_origin_input.origin_region)
  local previous_origin_window = substitute_origin_input.origin_window_number

  vim.api.nvim_create_autocmd("BufWipeout", {
    buf = substitute_origin_input.binding_buffer_number,
    callback = function()
      if vim.api.nvim_buf_is_valid(tracked.region.buffer_number) then
        tracked_region.release(tracked)
      end
    end,
    once = true,
  })

  ---@param lines string[]
  ---@return string[]
  local function normalize_substitution(lines)
    if #lines == 1 and lines[1] == "" then
      return {}
    else
      return lines
    end
  end

  ---@return string[]
  local function scratch_lines()
    return normalize_substitution(
      vim.api.nvim_buf_get_lines(
        substitute_origin_input.binding_buffer_number,
        0,
        vim.api.nvim_buf_line_count(
          substitute_origin_input.binding_buffer_number
        ),
        true
      )
    )
  end

  ---@return nil
  local function fix_marks()
    local line_count = vim.api.nvim_buf_line_count(tracked.region.buffer_number)
    vim.api.nvim_buf_set_mark(
      tracked.region.buffer_number,
      "[",
      math.max(1, math.min(tracked.region.line_begin, line_count)),
      tracked.region.column_begin,
      {}
    )
    vim.api.nvim_buf_set_mark(
      tracked.region.buffer_number,
      "]",
      math.max(1, math.min(tracked.region.line_end, line_count)),
      tracked.region.column_end,
      {}
    )
  end
  ---@return nil
  local function highlight()
    tracked_region.highlight(tracked)
  end

  ---@alias OnMissingAction "split"|"reuse"

  ---@param opts { on_missing: OnMissingAction }
  ---@return integer
  local function ensure_origin(opts)
    local origin_buffer = tracked.region.buffer_number
    if
      vim.api.nvim_win_is_valid(previous_origin_window)
      and vim.api.nvim_win_get_buf(previous_origin_window) == origin_buffer
    then
      return previous_origin_window
    end

    local scratch_window = vim.api.nvim_get_current_win()
    if opts.on_missing == "reuse" then
      vim.api.nvim_win_set_buf(scratch_window, origin_buffer)
      return scratch_window
    end

    -- Enter the new window to make it last accessed.
    local origin_window = vim.api.nvim_open_win(origin_buffer, true, {
      split = "below",
      win = scratch_window,
    })
    vim.api.nvim_set_current_win(scratch_window)

    return origin_window
  end

  ---@alias ScratchAction "keep"|"close"

  ---@param opts { scratch: ScratchAction }
  ---@return integer
  local function focus_origin(opts)
    local scratch_window = vim.api.nvim_get_current_win()
    local cursor = vim.api.nvim_win_get_cursor(scratch_window)
    local origin_window = ensure_origin {
      on_missing = opts.scratch == "close" and "reuse" or "split",
    }

    tracked_region.refresh(tracked)

    local scratch_line, scratch_column = cursor[1], cursor[2]

    local origin_line = math.min(
      tracked.region.line_begin + scratch_line - 1,
      vim.api.nvim_buf_line_count(tracked.region.buffer_number)
    )

    local column_offset
    if tracked.region.type_ == "line" then
      column_offset = 0
    elseif tracked.region.type_ == "char" then
      column_offset = scratch_line == 1 and tracked.region.column_begin or 0
    else
      column_offset = tracked.region.column_begin
    end
    local line_text = vim.api.nvim_buf_get_lines(
      tracked.region.buffer_number,
      origin_line - 1,
      origin_line,
      true
    )[1]
    local origin_column =
      math.max(0, math.min(scratch_column + column_offset, #line_text - 1))

    -- Add current cursor position in the origin window to a jumplist.
    vim.api.nvim_win_call(origin_window, function()
      vim.cmd "normal! m'"
    end)

    vim.api.nvim_win_set_cursor(origin_window, { origin_line, origin_column })

    vim.api.nvim_set_current_win(origin_window)

    fix_marks()
    highlight()

    if opts.scratch == "close" and scratch_window ~= origin_window then
      vim.api.nvim_win_close(scratch_window, true)
    end

    return origin_window
  end

  vim.keymap.set("n", [[ZP]], function()
    if not tracked_region.is_valid(tracked) then
      vim.notify("No origin region.", vim.log.levels.INFO)
      return
    end

    previous_origin_window = ensure_origin { on_missing = "split" }
    tracked_region.substitute(tracked, scratch_lines())

    fix_marks()
    highlight()
  end, {
    buffer = substitute_origin_input.binding_buffer_number,
    desc = "Paste scratch buffer's text back to the origin buffer in place of the selected lines by motion",
  })
  vim.keymap.set("n", [[ZT]], function()
    if not tracked_region.is_valid(tracked) then
      vim.notify("No origin region.", vim.log.levels.INFO)
      return
    end

    tracked_region.reset(
      tracked,
      region.from {
        buffer_number = tracked.region.buffer_number,
        line_begin = 1,
        column_begin = 0,
        line_end = vim.api.nvim_buf_line_count(tracked.region.buffer_number),
        column_end = 0,
        type_ = "line",
      }
    )

    tracked_region.substitute(tracked, scratch_lines())

    previous_origin_window = focus_origin { scratch = "close" }
  end, {
    buffer = substitute_origin_input.binding_buffer_number,
    desc = "Paste scratch buffer's text back to the origin buffer in place of its whole contents, enter origin buffer and close scratch window",
  })
  vim.keymap.set("n", [[ZD]], function()
    if not tracked_region.is_valid(tracked) then
      vim.notify("No origin region.", vim.log.levels.INFO)
      return
    end

    previous_origin_window = ensure_origin { on_missing = "split" }

    tracked_region.substitute(tracked, {})

    fix_marks()
  end, {
    buffer = substitute_origin_input.binding_buffer_number,
    desc = "Delete lines selected by motion in the origin buffer",
  })
  vim.keymap.set("n", [[ZE]], function()
    if not tracked_region.is_valid(tracked) then
      vim.notify("No origin region.", vim.log.levels.INFO)
      return
    end

    previous_origin_window = ensure_origin { on_missing = "split" }

    local lines = tracked_region.lines(tracked)

    vim.api.nvim_buf_set_lines(
      substitute_origin_input.binding_buffer_number,
      0,
      vim.api.nvim_buf_line_count(substitute_origin_input.binding_buffer_number),
      false,
      lines
    )
  end, {
    buffer = substitute_origin_input.binding_buffer_number,
    desc = "Read origin buffer lines selected by motion in place of the scratch buffer's text",
  })
  vim.keymap.set("n", [[ZI]], function()
    if not tracked_region.is_valid(tracked) then
      vim.notify("No origin region.", vim.log.levels.INFO)
      return
    end

    previous_origin_window = focus_origin { scratch = "keep" }
  end, {
    buffer = substitute_origin_input.binding_buffer_number,
    desc = "Enter origin window and restore '[ and '] marks",
  })

  vim.keymap.set("n", [[ZB]], function()
    if not tracked_region.is_valid(tracked) then
      vim.notify("No origin region.", vim.log.levels.INFO)
      return
    end

    previous_origin_window = focus_origin { scratch = "close" }
  end, {
    buffer = substitute_origin_input.binding_buffer_number,
    desc = [[Close scratch window and enter origin window]],
  })
  vim.keymap.set("n", [[ZO]], function()
    if not tracked_region.is_valid(tracked) then
      vim.notify("No origin region.", vim.log.levels.INFO)
      return
    end

    tracked_region.substitute(tracked, scratch_lines())
    previous_origin_window = focus_origin { scratch = "close" }
  end, {
    buffer = substitute_origin_input.binding_buffer_number,
    desc = [[Paste buffer's text into origin window, enter origin window and close scratch window]],
  })
end

return M
