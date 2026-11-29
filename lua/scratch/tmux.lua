local M = {}

local scratch = require "scratch"
local status = require "status"
local tmux = require "tmux"

---@param buffer_name? string
---@return integer?
function M.edit(buffer_name)
  local args = { "show-buffer" }
  if buffer_name then
    vim.list_extend(args, { "-b", buffer_name })
  end

  local stdout = tmux.run(args)
  if not stdout then
    return nil
  end

  local buffer_ = scratch.open()
  vim.opt_local.filetype = "markdown"
  vim.opt_local.statusline = "tmux " .. status.statusline

  vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, vim.split(stdout, "\n"))

  return buffer_
end

---@param pane string
---@return integer?
function M.capture(pane)
  local pane_id, pane_path = vim
    .trim(tmux.run {
      "display-message",
      "-p",
      "-t",
      pane,
      "#{pane_id}\t#{pane_current_path}",
    } or "")
    :match "^(%S+)\t(.*)$"
  if not pane_id then
    return nil
  end

  local lines = tmux.capture(pane_id)
  if not lines then
    return nil
  end

  local buffer_ = scratch.open()
  -- Pane ID starts with "%" which is special in 'statusline'.
  vim.opt_local.statusline = "tmux-pane "
    .. pane_id:gsub("%%", "%%%%")
    .. " "
    .. status.statusline
  vim.cmd.lcd(vim.fn.fnameescape(pane_path))

  vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, lines)
  vim.cmd.normal { [[G]], bang = true }

  return buffer_
end

return M
