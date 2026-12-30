local M = {}

local region = require "text.region"

local namespace = vim.api.nvim_create_namespace "tracked_region"

---@class TrackedRegion
---@field mark_begin integer
---@field mark_end integer
---@field region Region

local released_metatable = {
  __index = function(_, key)
    error(
      "Attempt to read `" .. tostring(key) .. "` on a released `TrackedRegion`.",
      2
    )
  end,
  __newindex = function(_, key)
    error(
      "Attempt to write `"
        .. tostring(key)
        .. "` on a released `TrackedRegion`.",
      2
    )
  end,
}

---@param buffer_number integer
---@param line integer 1-based.
---@param column integer 0-based.
---@return integer
local function clamp_column(buffer_number, line, column)
  local line_text = vim.api.nvim_buf_get_lines(
    buffer_number,
    line - 1,
    line,
    false
  )[1] or ""
  return math.max(0, math.min(column, #line_text))
end

---@param tracked TrackedRegion
---@return nil
local function delete_marks(tracked)
  vim.api.nvim_buf_del_extmark(
    tracked.region.buffer_number,
    namespace,
    tracked.mark_begin
  )
  vim.api.nvim_buf_del_extmark(
    tracked.region.buffer_number,
    namespace,
    tracked.mark_end
  )
end

---@param tracked TrackedRegion
---@return integer[], integer[]
local function marks(tracked)
  local mark_begin = vim.api.nvim_buf_get_extmark_by_id(
    tracked.region.buffer_number,
    namespace,
    tracked.mark_begin,
    {}
  )
  local mark_end = vim.api.nvim_buf_get_extmark_by_id(
    tracked.region.buffer_number,
    namespace,
    tracked.mark_end,
    {}
  )

  return mark_begin, mark_end
end

---@param tracked TrackedRegion
---@return boolean
function M.is_valid(tracked)
  if
    M.released(tracked)
    or not vim.api.nvim_buf_is_loaded(tracked.region.buffer_number)
  then
    return false
  end

  local mark_begin, mark_end = marks(tracked)
  return #mark_begin > 0 and #mark_end > 0
end

---@param tracked TrackedRegion
---@return nil
function M.refresh(tracked)
  local mark_begin, mark_end = marks(tracked)

  -- If `substitute_linewise` is called with a region having `line_begin = 1`
  -- and an empty `target`, then resulting `Region` will have `line_end = 0`.
  local new_line_end
  if tracked.region.line_end == 0 and mark_end[1] == 0 then
    new_line_end = 0
  else
    new_line_end = mark_end[1] + 1
  end

  -- If `substitute_charwise` is called with a region having `column_begin = 0`
  -- and an empty `target`, then resulting `Region` will have `column_end = -1`.
  -- According to the `:help api-indexing` -1 denotes the last column.
  local new_column_end
  if tracked.region.column_end == -1 and mark_end[2] == 0 then
    new_column_end = -1
  else
    new_column_end = mark_end[2]
  end

  local line_begin = mark_begin[1] + 1
  local column_begin = mark_begin[2]

  local line_count = vim.api.nvim_buf_line_count(tracked.region.buffer_number)

  -- If `substitute_linewise` or origin edits delete the trailing lines, then
  -- the extmarks are placed past the last line.
  if tracked.region.type_ == "char" then
    local last_column =
      clamp_column(tracked.region.buffer_number, line_count, math.huge)

    if line_begin > line_count then
      line_begin, column_begin = line_count, last_column
    end

    if new_line_end > line_count then
      new_line_end, new_column_end = line_count, last_column - 1
    end

    new_column_end = clamp_column(
      tracked.region.buffer_number,
      new_line_end,
      new_column_end + 1
    ) - 1
  else
    if new_line_end > line_count then
      new_line_end, new_column_end = line_count, tracked.region.column_end
    end

    line_begin = math.min(line_begin, new_line_end + 1)
  end

  -- If origin edits drifted the extmarks so "begin" lands after "end", the
  -- region has collapsed. Then, insert at "begin" so `substitute_charwise`
  -- never passes "start" > "end" to `nvim_buf_set_text` causing (E5108).
  if
    tracked.region.type_ == "char"
    and (
      line_begin > new_line_end
      or (line_begin == new_line_end and column_begin > new_column_end + 1)
    )
  then
    new_line_end = line_begin
    new_column_end = column_begin - 1
  end

  local ok, new_region = pcall(region.update, tracked.region, {
    line_begin = line_begin,
    column_begin = column_begin,
    line_end = new_line_end,
    column_end = new_column_end,
  })

  if ok then
    tracked.region = new_region
  else
    vim.notify(
      "Unable to update substitute region from extmarks; using previous region.",
      vim.log.levels.INFO
    )
  end
end

---@param tracked TrackedRegion
---@param target string[]
---@return nil
function M.substitute(tracked, target)
  M.refresh(tracked)

  local substitute_region = region.substitute(tracked.region, target)
  M.reset(tracked, substitute_region)
end

---@param tracked TrackedRegion
---@param region_ Region
---@return nil
function M.reset(tracked, region_)
  delete_marks(tracked)

  local reset = M.from_region(region_)

  tracked.mark_begin = reset.mark_begin
  tracked.mark_end = reset.mark_end
  tracked.region = reset.region
end

---Stop tracking `tracked`'s region. Passing `tracked` to any other function
---afterwards raises an error. Calling `release` again is a no-op.
---@param tracked TrackedRegion
---@return nil
function M.release(tracked)
  if M.released(tracked) then
    return
  end

  delete_marks(tracked)

  tracked.mark_begin, tracked.mark_end, tracked.region = nil, nil, nil
  setmetatable(tracked, released_metatable)
end

---@param tracked TrackedRegion
---@return boolean
function M.released(tracked)
  return getmetatable(tracked) == released_metatable
end

---@param region_ Region
---@return TrackedRegion
function M.from_region(region_)
  local column_begin, column_end
  if region_.type_ == "line" then
    column_begin, column_end = 0, 0
  else
    column_begin, column_end = region_.column_begin, region_.column_end
  end

  local mark_begin = vim.api.nvim_buf_set_extmark(
    region_.buffer_number,
    namespace,
    region_.line_begin - 1,
    clamp_column(region_.buffer_number, region_.line_begin, column_begin),
    { right_gravity = true, undo_restore = true }
  )

  -- If `substitute_linewise` is called with a region having `line_begin = 1`
  -- and an empty `target`, then resulting `Region` will have `line_end = 0`.
  local line_end = math.max(region_.line_end, 1)

  local mark_end = vim.api.nvim_buf_set_extmark(
    region_.buffer_number,
    namespace,
    line_end - 1,
    -- If `substitute_charwise` is called with a region having `column_begin = 0`
    -- and an empty `target`, then resulting `Region` will have `column_end = -1`.
    -- According to the `:help api-indexing` -1 denotes the last column.
    clamp_column(region_.buffer_number, line_end, column_end),
    { right_gravity = true, undo_restore = true }
  )

  return { mark_begin = mark_begin, mark_end = mark_end, region = region_ }
end

---@param tracked TrackedRegion
---@return string[]
function M.lines(tracked)
  M.refresh(tracked)
  return tracked.region.lines
end

---@param tracked TrackedRegion
---@return nil
function M.highlight(tracked)
  vim.hl.range(
    tracked.region.buffer_number,
    namespace,
    "Visual",
    { tracked.region.line_begin - 1, tracked.region.column_begin },
    {
      math.max(tracked.region.line_end - 1, 0),
      math.max(tracked.region.column_end, 0),
    },
    { inclusive = true, timeout = 300 }
  )
end

return M
