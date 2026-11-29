local M = {}

---@param args string[]
---@param opts vim.SystemOpts?
---@return string?
function M.run(args, opts)
  local command = vim.list_extend({ "tmux" }, args)
  local result = vim
    .system(command, vim.tbl_extend("force", { text = true }, opts or {}))
    :wait()
  if result.code ~= 0 then
    vim.notify(
      "Command `"
        .. table.concat(command, " ")
        .. "` has failed with code "
        .. result.code
        .. " and stderr:\n"
        .. result.stderr,
      vim.log.levels.ERROR
    )
    return nil
  end

  return result.stdout
end

---@return string?
function M.pick_pane()
  if not vim.env.TMUX then
    vim.notify("Not inside tmux.", vim.log.levels.WARN)
    return nil
  end

  local pane = vim.trim(M.run { "display-panes", "-P", "-d", "0" } or "")

  if pane == "" then
    return nil
  elseif pane == vim.env.TMUX_PANE then
    vim.notify("Picked Neovim's own pane", vim.log.levels.WARN)
    return nil
  else
    return pane
  end
end

---@param pane string
---@return string[]?
function M.capture(pane)
  local stdout = M.run { "capture-pane", "-p", "-J", "-S", "-", "-t", pane }
  if not stdout then
    return nil
  end

  local lines = vim.split(stdout, "\n")
  while #lines > 0 and vim.trim(lines[#lines]) == "" do
    table.remove(lines)
  end

  return lines
end

---@param pane string
---@param lines string[]
---@param enter boolean
---@return nil
function M.send(pane, lines, enter)
  local text = table.concat(lines, "\n")

  if text ~= "" then
    local pasted = M.run({
      "load-buffer",
      "-b",
      "nvim-send",
      "-",
      ";",
      "paste-buffer",
      "-d",
      "-p",
      "-b",
      "nvim-send",
      "-t",
      pane,
    }, { stdin = text })

    if not pasted then
      -- A failed `paste-buffer` leaves the buffer loaded.
      vim.system({ "tmux", "delete-buffer", "-b", "nvim-send" }):wait()
      return
    end
  end

  if enter then
    M.run { "send-keys", "-t", pane, "Enter" }
  end
end

return M
