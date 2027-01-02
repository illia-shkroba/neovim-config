vim.opt_local.errorformat = "%f:%l:%c: %m"
vim.opt_local.expandtab = true
vim.opt_local.makeprg =
  "ruff check --output-format=concise --extend-exclude '*.ipynb'"
vim.opt_local.shiftwidth = 4
vim.opt_local.softtabstop = 4
vim.opt_local.tabstop = 4

local function venv_path()
  local function find(path)
    return vim.fs.find({ "env", "venv", ".env", ".venv" }, {
      path = path,
      upward = true,
      stop = vim.uv.os_homedir(),
      type = "directory",
    })[1]
  end

  return find(vim.api.nvim_buf_get_name(0))
    or find(vim.fn.getcwd())
    or vim.env.VIRTUAL_ENV
end

local function venv_bin(name)
  local venv = venv_path()
  return venv and vim.fs.joinpath(venv, "bin", name) or name
end

vim.treesitter.start()

vim.keymap.set("n", [[<leader>tf]], function()
  vim.lsp.buf.format { name = "ruff" }
  vim.lsp.buf.code_action {
    context = { only = { "source.fixAll" } },
    apply = true,
  }
end, { buffer = true, desc = "Format and fix with `ruff`" })
vim.keymap.set(
  "ia",
  [[def]],
  [[def() -> None:<CR>pass<Left><Left><Left><Left><Left><Up>]],
  { buffer = true, desc = "Populate buffer with function definition" }
)
vim.keymap.set("n", [[<leader><CR>]], function()
  vim.cmd.update()

  local command = vim.fn.shellescape(venv_bin "python", true)

  vim.cmd.new()
  vim.cmd.terminal(command .. " #:S")
  vim.cmd.startinsert()
end, { buffer = true, desc = "Run current buffer" })
vim.keymap.set("n", [[<leader><Tab>]], function()
  vim.cmd.update()

  local ipython = venv_bin "ipython"
  local command = vim.fn.executable(ipython) == 1
      and vim.fn.shellescape(ipython, true) .. " --no-banner"
    or vim.fn.shellescape(venv_bin "python", true)

  vim.cmd.new()
  vim.cmd.terminal(command .. " -i #:S")
  vim.cmd.startinsert()
end, { buffer = true, desc = "Load current buffer in a Python REPL" })

vim.b.undo_ftplugin = (vim.b.undo_ftplugin and vim.b.undo_ftplugin .. "|" or "")
  .. "setl efm< et< mp< sw< sts< ts<"
  .. "|call v:lua.vim.treesitter.stop()"
  .. "|sil! nunmap <buffer> <leader>tf|sil! nunmap <buffer> <leader><CR>"
  .. "|sil! nunmap <buffer> <leader><Tab>|sil! iunabbrev <buffer> def"
