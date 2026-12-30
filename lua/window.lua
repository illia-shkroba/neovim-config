local M = {}

---Move `window` to a vertical split right of the last accessed window.
---@param window integer
---@return nil
function M.to_vertical(window)
  local last_accessed_window = vim.api.nvim_win_call(window, function()
    return vim.fn.win_getid(vim.fn.winnr "#")
  end)

  if last_accessed_window == 0 or last_accessed_window == window then
    vim.notify("No last accessed window.", vim.log.levels.INFO)
    return nil
  end

  vim.api.nvim_win_set_config(window, {
    split = "right",
    win = last_accessed_window,
  })
end

return M
