local M = {}

local scratch = require "scratch"
local status = require "status"
local tmux = require "tmux"

---@param buffer_name string?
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

return M
