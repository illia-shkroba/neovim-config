-- `mapleader` must be set before loading `package-manager` because bindings can be set within plugins configs.
vim.g.mapleader = " "

require "package-manager"

local buffer = require "buffer"
local case = require "text.case"
local char = require "text.char"
local completion = require "plugins.fzf.pickers.completion"
local filetypes = require "filetypes"
local flows = require "flows"
local fzf = require "fzf-lua"
local list = require "list"
local mark = require "mark"
local operator = require "operator"
local path = require "path"
local pickers = require "plugins.fzf.pickers"
local quote = require "text.quote"
local region = require "text.region"
local register = require "text.register"
local scratch = require "scratch"
local scratch_register = require "scratch.register"
local scratch_tmux = require "scratch.tmux"
local status = require "status"
local tmux = require "tmux"
local utils = require "utils"
local window = require "window"
local window_picker = require "window-picker"

local location = list.location
local quickfix = list.quickfix

local function set_options()
  vim.diagnostic.config { float = { border = "rounded" } }

  vim.opt.allowrevins = true
  vim.opt.autoindent = true
  vim.opt.cindent = true
  vim.opt.complete = { ".", "w", "b", "u", "k" }
  vim.opt.completeopt = { "menuone", "popup" }
  vim.opt.concealcursor = ""
  vim.opt.conceallevel = 0
  vim.opt.cpoptions = "aABceFMs%>"
  vim.opt.cursorline = true
  vim.opt.encoding = "utf-8"
  vim.opt.expandtab = true
  vim.opt.formatoptions = "tcro/qnl1j"
  vim.opt.hidden = true
  vim.opt.hlsearch = true
  vim.opt.ignorecase = false
  vim.opt.inccommand = "split"
  vim.opt.incsearch = true
  vim.opt.jumpoptions = { "stack" }
  vim.opt.linebreak = true
  vim.opt.matchpairs = { "(:)", "{:}", "[:]", "<:>" }
  vim.opt.modeline = true
  vim.opt.mouse = ""
  vim.opt.number = true
  vim.opt.path = { "**", "./**" }
  vim.opt.pumblend = 10
  vim.opt.pumborder = "rounded"
  vim.opt.pumheight = 10
  vim.opt.relativenumber = true
  vim.opt.shiftround = true
  vim.opt.shiftwidth = 2
  vim.opt.shortmess = "ltTAoOCF"
  vim.opt.softtabstop = 2
  vim.opt.spell = true
  vim.opt.splitbelow = true
  vim.opt.splitright = true
  vim.opt.statusline = status.statusline
  vim.opt.tabclose = { "uselast", "left" }
  vim.opt.tabstop = 2
  vim.opt.tagcase = "smart"
  vim.opt.termguicolors = true
  vim.opt.timeout = false
  vim.opt.undofile = true
  vim.opt.wildmenu = true
  vim.opt.wrapscan = false

  vim.g.netrw_banner = 0

  function vim.o.thesaurusfunc(findstart, base)
    if findstart == 1 then
      local cursor = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())
      local column = cursor[2]

      local line = vim.api.nvim_get_current_line()
      return column - #line:sub(1, column):match "%S*$"
    end

    local data_home = vim.env["XDG_DATA_HOME"] or "~/.local/share"
    local dict_file = vim.fs.joinpath(vim.fs.normalize(data_home), "dict.json")

    local handle = io.open(dict_file)
    if handle == nil then
      return {}
    end

    local contents = handle:read "*a"
    handle:close()

    local ok, entries = pcall(vim.json.decode, contents)
    if not ok or type(entries) ~= "table" then
      return {}
    end

    return vim
      .iter(entries)
      :filter(function(entry)
        return type(entry) == "table"
          and type(entry.text) == "string"
          and entry.text:lower():find(base:lower(), 1, true) ~= nil
      end)
      :map(function(entry)
        return { word = entry.text, menu = entry.topic }
      end)
      :totable()
  end
end
set_options()

local function set_filetypes()
  vim.cmd.filetype "on"

  ---@param filetype string
  ---@return vim.filetype.maptbl
  local function if_in_chart(filetype)
    ---@type vim.filetype.mapfn
    local function match(path_)
      if vim.fs.root(path_, "Chart.yaml") then
        return filetype
      end
    end

    -- `1` beats the K8s check `0`. Equal priorities tie in random order and
    -- negative ones run after the `yaml` extension has already matched.
    return { match, { priority = 1 } }
  end

  ---@type vim.filetype.mapfn
  local function kubernetes(_, bufnr)
    if not bufnr then
      return
    end

    local lines = vim.api.nvim_buf_get_lines(bufnr, 0, 50, false)
    local text = "\n" .. table.concat(lines, "\n")

    if text:find "\napiVersion:" and text:find "\nkind:" then
      return "yaml.kubernetes"
    end
  end

  vim.filetype.add {
    filename = {
      ["kustomization.yaml"] = "yaml",
      ["kustomization.yml"] = "yaml",
    },
    pattern = {
      [".*/templates/.*%.ya?ml"] = if_in_chart "helm",
      [".*/templates/.*%.tpl"] = if_in_chart "helm",
      [".*/values[^/]*%.ya?ml"] = if_in_chart "yaml.helm-values",

      [".*%.k8s%.ya?ml"] = "yaml.kubernetes",
      [".*%.ya?ml"] = kubernetes,
    },
  }
end
set_filetypes()

local function set_bindings()
  -- args
  vim.keymap.set("n", { [[<leader>aa]] }, function()
    vim.cmd.argadd()
    vim.cmd.argdedupe()

    vim.notify("Added to args: " .. buffer.short_name(0), vim.log.levels.INFO)
  end, { desc = "argadd" })
  vim.keymap.set("n", [[<leader>ad]], function()
    local ok = pcall(vim.cmd.argdelete, "%")

    if not ok then
      vim.notify("Not in args: " .. buffer.short_name(0), vim.log.levels.WARN)
      return
    end

    vim.notify(
      "Removed from args: " .. buffer.short_name(0),
      vim.log.levels.INFO
    )
  end, { desc = "argdelete %" })
  vim.keymap.set("n", [[<leader>ae]], function()
    local ok = pcall(vim.cmd.argdelete, "*")

    if not ok then
      vim.notify("Args already empty", vim.log.levels.WARN)
      return
    end

    vim.notify("Args emptied", vim.log.levels.INFO)
  end, { desc = "argdelete *" })
  vim.keymap.set("n", [[<leader>aG]], function()
    if vim.fn.arglistid() == 0 then
      vim.notify("Already using global args", vim.log.levels.INFO)
      return
    end

    local names = vim.iter(vim.fn.argv()):map(vim.fn.fnameescape):totable()

    vim.cmd.argglobal()
    pcall(vim.cmd.argdelete, "*")

    if #names > 0 then
      vim.cmd.argadd(names)
    end

    vim.notify("Global args replaced with local args", vim.log.levels.INFO)
  end, { desc = "Make local args global" })
  vim.keymap.set("n", [[<leader>ag]], function()
    vim.cmd.argglobal()
    vim.notify("Global args restored", vim.log.levels.INFO)
  end, { desc = "argglobal" })
  vim.keymap.set("n", [[<leader>al]], function()
    vim.cmd.arglocal { bang = true }
    pcall(vim.cmd.argdelete, "*")
    vim.notify("Local args created", vim.log.levels.INFO)
  end, { desc = "arglocal" })
  vim.keymap.set("n", [[<leader>aw]], function()
    local names = vim
      .iter(vim.api.nvim_buf_get_lines(0, 0, -1, true))
      :filter(function(line)
        return not line:match "^%s*$"
      end)
      :map(vim.fn.fnameescape)
      :totable()

    local count = #names
    if count == 0 then
      vim.notify("No args in buffer", vim.log.levels.WARN)
      return
    end

    vim.cmd.argadd(names)
    vim.cmd.argdedupe()

    vim.notify("Added to args: " .. count .. " file(s)", vim.log.levels.INFO)
  end, { desc = "Load args from the current buffer" })
  vim.keymap.set("n", [[<leader>ar]], vim.cmd.args, { desc = "args" })
  vim.keymap.set("n", [[<leader>aR]], function()
    local buffer_ = scratch.open()
    vim.opt_local.statusline = "args " .. status.statusline

    vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, vim.fn.argv())
    vim.api.nvim_win_set_cursor(0, { vim.fn.argidx() + 1, 0 })

    vim.keymap.set("n", [[ZP]], function()
      local lines = vim.api.nvim_buf_get_lines(buffer_, 0, -1, true)

      pcall(vim.cmd.argdelete, "*")

      if #lines > 0 then
        vim.cmd.argadd(lines)
      end

      vim.cmd.argdedupe()
    end, {
      buffer = buffer_,
      desc = "Load scratch buffer's text into the arguments list",
    })
    vim.keymap.set("n", [[ZO]], [[ZPZB]], {
      buffer = buffer_,
      remap = true,
      desc = "Load scratch buffer's text into the arguments list and close scratch window",
    })
  end, { desc = "Paste args in a scratch window" })
  vim.keymap.set("n", [[<leader>as]], vim.cmd.sall, { desc = "sall" })

  -- case
  vim.keymap.set(
    { "n", "v" },
    [[<leader>ic]],
    operator.expr { function_ = case.to_camel },
    { expr = true, desc = "Format selection to camel case" }
  )
  vim.keymap.set(
    { "n", "v" },
    [[<leader>is]],
    operator.expr { function_ = case.to_snake },
    { expr = true, desc = "Format selection to snake case" }
  )

  -- cmdline
  vim.keymap.set("c", [[<C-j>]], [[<Down>]], {
    desc = "Go to next item matching command that was typed so far in cmdline",
  })
  vim.keymap.set("c", [[<C-k>]], [[<Up>]], {
    desc = "Go to previous item matching command that was typed so far in cmdline",
  })
  vim.keymap.set("c", [[<C-_>]], [[<Home>\<<End>\><Left><Left>]], {
    desc = [[Wrap current line with \< and \>]],
  })
  vim.keymap.set(
    "c",
    [[<C-s>]],
    [[s///gc<Left><Left><Left>]],
    { desc = "Populate cmdline with s///gc" }
  )

  -- cwd
  local function step_into_buffer_dir()
    return path.step_into(vim.fn.getcwd(), buffer.dirname(0))
  end

  vim.keymap.set("n", [[<leader>-d]], function()
    vim.cmd.cd "-"
  end, { desc = "cd -" })
  vim.keymap.set("n", [[<leader>-l]], function()
    vim.cmd.lcd "-"
  end, { desc = "lcd -" })
  vim.keymap.set("n", [[<leader>-t]], function()
    vim.cmd.tcd "-"
  end, { desc = "tcd -" })
  vim.keymap.set("n", [[<leader>.d]], function()
    for _ = 1, vim.v.count1 do
      vim.cmd.cd ".."
    end
  end, { desc = "cd .." })
  vim.keymap.set("n", [[<leader>.l]], function()
    for _ = 1, vim.v.count1 do
      vim.cmd.lcd ".."
    end
  end, { desc = "lcd .." })
  vim.keymap.set("n", [[<leader>.t]], function()
    for _ = 1, vim.v.count1 do
      vim.cmd.tcd ".."
    end
  end, { desc = "tcd .." })
  vim.keymap.set("n", [[<leader>cD]], function()
    vim.cmd.cd(vim.fn.fnameescape(buffer.dirname(0)))
  end, { desc = "cd into current buffer's directory" })
  vim.keymap.set("n", [[<leader>cL]], function()
    vim.cmd.lcd(vim.fn.fnameescape(buffer.dirname(0)))
  end, { desc = "lcd into current buffer's directory" })
  vim.keymap.set("n", [[<leader>cT]], function()
    vim.cmd.tcd(vim.fn.fnameescape(buffer.dirname(0)))
  end, { desc = "tcd into current buffer's directory" })
  vim.keymap.set("n", [[<leader>cd]], function()
    for _ = 1, vim.v.count1 do
      vim.cmd.cd(vim.fn.fnameescape(step_into_buffer_dir()))
    end
  end, { desc = "cd by one level into current buffer's directory" })
  vim.keymap.set("n", [[<leader>cl]], function()
    for _ = 1, vim.v.count1 do
      vim.cmd.lcd(vim.fn.fnameescape(step_into_buffer_dir()))
    end
  end, { desc = "lcd by one level into current buffer's directory" })
  vim.keymap.set("n", [[<leader>ct]], function()
    for _ = 1, vim.v.count1 do
      vim.cmd.tcd(vim.fn.fnameescape(step_into_buffer_dir()))
    end
  end, { desc = "tcd by one level into current buffer's directory" })

  -- delete
  vim.keymap.set(
    { "n", "v" },
    [[<leader>D]],
    [["_D]],
    { desc = [[Alias for: "_D]] }
  )
  vim.keymap.set(
    { "n", "v" },
    [[<leader>d]],
    [["_d]],
    { desc = [[Alias for: "_d]] }
  )

  -- expression
  vim.keymap.set("n", [[<leader>mb]], function()
    scratch_tmux.edit()
  end, { desc = "Paste tmux buffer's contents in a scratch window" })
  vim.keymap.set("n", [[<leader>mc]], function()
    scratch_tmux.capture "{last}"
  end, { desc = "Paste last tmux pane's contents in a scratch window" })
  vim.keymap.set("n", [[<leader>mC]], function()
    local pane = tmux.pick_pane()
    if pane then
      scratch_tmux.capture(pane)
    end
  end, { desc = "Paste picked tmux pane's contents in a scratch window" })
  vim.keymap.set("n", [[<leader>md]], function()
    local buffer_ = scratch.open()
    vim.opt_local.statusline = "date " .. status.statusline
    vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, { os.date "%F" })
  end, { desc = "Paste current date in a scratch window" })
  vim.keymap.set("n", [[<leader>mh]], function()
    vim.cmd.History()
  end, { desc = "Paste shell history in a scratch window" })
  vim.keymap.set("n", [[<leader>mH]], function()
    vim.cmd.History { bang = true }
  end, { desc = "Paste shell history of cwd in a scratch window" })
  vim.keymap.set("n", [[<leader>mP]], function()
    local path_ = buffer.name(vim.api.nvim_get_current_buf())

    local cursor = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())
    local line = cursor[1]

    local buffer_ = scratch.open()
    vim.opt_local.statusline = "home-relative-line " .. status.statusline
    vim.api.nvim_buf_set_lines(
      buffer_,
      0,
      1,
      false,
      { vim.fn.fnamemodify(path_, ":~") .. ":" .. line }
    )
  end, {
    desc = "Paste current buffer's home-relative path with cursor line in a scratch window",
  })
  vim.keymap.set("n", [[<leader>mp]], function()
    local path_ = buffer.name(vim.api.nvim_get_current_buf())

    local buffer_ = scratch.open()
    vim.opt_local.statusline = "absolute " .. status.statusline
    vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, { path_ })
  end, { desc = "Paste current buffer's absolute path in a scratch window" })
  vim.keymap.set("n", [[<leader>mt]], function()
    local name =
      vim.fn.fnamemodify(buffer.name(vim.api.nvim_get_current_buf()), ":t")

    local buffer_ = scratch.open()
    vim.opt_local.statusline = "filename " .. status.statusline
    vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, { name })
  end, { desc = "Paste current buffer's filename in a scratch window" })
  vim.keymap.set("n", [[<leader>mw]], function()
    local buffer_ = scratch.open()
    vim.opt_local.statusline = "cwd " .. status.statusline
    vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, { vim.fn.getcwd() })
  end, { desc = "Paste current working directory in a scratch window" })
  vim.keymap.set(
    "n",
    [[<leader>my]],
    function()
      local path_ = buffer.short_name(vim.api.nvim_get_current_buf())

      local buffer_ = scratch.open()
      vim.opt_local.statusline = "cwd-relative " .. status.statusline
      vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, { path_ })
    end,
    { desc = "Paste current buffer's cwd-relative path in a scratch window" }
  )

  local function with_change_marks(buffer_number, function_)
    mark.with_marks {
      buffer_number = buffer_number,
      marks = {
        {
          name = "[",
          on_error = function()
            return { line = 1, column = 0 }
          end,
        },
        {
          name = "]",
          on_error = function()
            return {
              line = vim.api.nvim_buf_line_count(buffer_number),
              column = 0,
            }
          end,
        },
      },
      function_ = function_,
    }
  end

  -- git
  vim.keymap.set(
    "n",
    [[<leader>hD]],
    [[<Cmd>vertical Gdiffsplit! HEAD<CR>]],
    { desc = "Show git diff with HEAD" }
  )
  vim.keymap.set("n", [[<leader>hP]], function()
    with_change_marks(vim.api.nvim_get_current_buf(), function()
      vim.cmd [[update ++p | Git add --patch -- %]]
    end)
  end, { desc = "git add --patch" })
  vim.keymap.set(
    "n",
    [[<leader>hd]],
    [[<Cmd>vertical Gdiffsplit!<CR>]],
    { desc = "Show git diff" }
  )
  vim.keymap.set(
    "n",
    [[<leader>hB]],
    [[<Cmd>Git blame<CR>]],
    { desc = "Git blame" }
  )
  vim.keymap.set("n", [[<leader>hw]], function()
    with_change_marks(vim.api.nvim_get_current_buf(), function()
      vim.cmd [[Gwrite]]
    end)
  end, { desc = "Gwrite, but keep the [ and ] marks" })
  vim.keymap.set(
    "n",
    [[<leader>hj]],
    [[<Cmd>Git log<CR>]],
    { desc = "Git log" }
  )
  vim.keymap.set("n", [[<leader>hh]], [[<Cmd>Git<CR>]], { desc = "Git" })

  -- indent
  local function align(size, region_)
    return vim.text.indent(
      size,
      table.concat(region_.lines, "\n"),
      { expandtab = 1 }
    )
  end

  vim.keymap.set(
    "n",
    [[<p]],
    operator.expr {
      function_ = function(region_)
        return align(0, region_)
      end,
      force_type = "line",
    },
    {
      expr = true,
      desc = "Align indentation",
    }
  )
  vim.keymap.set(
    "v",
    [[<p]],
    operator.expr {
      function_ = function(region_)
        return align(vim.v.count, region_)
      end,
      force_type = "line",
    },
    {
      expr = true,
      desc = "Align indentation",
    }
  )

  -- leap
  vim.keymap.set(
    { "n", "v", "o" },
    [[<C-z>]],
    require("leap.visit").visit,
    { desc = "Perform remote action with Leap" }
  )
  vim.keymap.set(
    { "n", "v", "o" },
    [[<C-s>]],
    "<Plug>(leap)",
    { silent = true, desc = "Leap" }
  )
  vim.keymap.set(
    "n",
    [[<C-q>]],
    "<Plug>(leap-from-window)",
    { silent = true, desc = "Leap to other windows" }
  )
  vim.keymap.set(
    "i",
    [[<C-s>]],
    "<Esc><Plug>(leap)",
    { silent = true, desc = "Leap" }
  )
  vim.keymap.set(
    "i",
    [[<C-q>]],
    "<Esc><Plug>(leap-from-window)",
    { silent = true, desc = "Leap to other windows" }
  )
  vim.keymap.set("i", [[<C-z>]], function()
    if vim.fn.pumvisible() == 1 then
      return completion.completion_expr()
    else
      return [[<Esc>:lua require("leap.visit").visit()<CR>]]
    end
  end, {
    expr = true,
    desc = "Display popup-menu completions using fzf when the menu is visible; otherwise, perform remote action with Leap",
  })

  -- lsp
  vim.keymap.set("n", [[grh]], function()
    vim.lsp.inlay_hint.enable(true)
  end, { desc = "Enable inlay hints" })
  vim.keymap.set("n", [[grH]], function()
    vim.lsp.inlay_hint.enable(false)
  end, { desc = "Disable inlay hints" })

  -- move
  vim.keymap.set(
    "v",
    [[<C-j>]],
    [[:lua require("text.move").down(vim.api.nvim_buf_get_mark(0, "<"), vim.api.nvim_buf_get_mark(0, ">"))<CR>gv]],
    { desc = "Shift down" }
  )
  vim.keymap.set(
    "v",
    [[<C-k>]],
    [[:lua require("text.move").up(vim.api.nvim_buf_get_mark(0, "<"), vim.api.nvim_buf_get_mark(0, ">"))<CR>gv]],
    { desc = "Shift up" }
  )

  -- multicursor
  vim.keymap.set("n", [[<leader>Q]], function()
    local pattern = vim.fn.getreg "/"
    if pattern == "" then
      vim.notify("No previous regular expression", vim.log.levels.ERROR)
      return
    end

    local view = vim.fn.winsaveview()
    vim.cmd [[keepjumps normal gg0zqgn]]
    vim.fn.winrestview(view)
    vim.cmd.normal [[1q=]]
  end, { desc = "Multicursor on every match with 'follow'" })

  -- other
  local function pick_windows(opts)
    local palette = require("catppuccin.palettes").get_palette()
    vim.api.nvim_set_hl(0, "WinMarkedForClose", {
      bg = palette.surface1,
      fg = palette.red,
    })

    local picked_window = window_picker.pick_window(opts)

    -- Handle `autoselect_one = true`.
    if picked_window ~= nil then
      local current_tabpage = vim.api.nvim_get_current_tabpage()
      local all_windows = vim.api.nvim_tabpage_list_wins(current_tabpage)
      if #all_windows == 1 then
        return all_windows
      end
    end

    -- `win_id` -> original `winhighlight`
    local marked = {}

    local function toggle(window_)
      if marked[window_] ~= nil then
        vim.wo[window_].winhighlight = marked[window_]
        marked[window_] = nil
      else
        marked[window_] = vim.wo[window_].winhighlight
        vim.wo[window_].winhighlight =
          "Normal:WinMarkedForClose,NormalNC:WinMarkedForClose"
      end
    end

    while picked_window ~= nil do
      toggle(picked_window)
      picked_window = window_picker.pick_window(opts)
    end

    for window_, winhighlight in pairs(marked) do
      vim.wo[window_].winhighlight = winhighlight
    end

    return vim.tbl_keys(marked)
  end

  local function close_window_to_last_accessed()
    local windows = vim.tbl_filter(function(window_)
      return vim.api.nvim_win_get_config(window_).relative == ""
    end, vim.api.nvim_tabpage_list_wins(0))

    if #windows > 1 then
      -- Without bang to use `ZB`
      vim.cmd.normal [[ZB]]
    end
  end

  vim.keymap.set("n", [[<leader>B]], function()
    local buffer_ = vim.api.nvim_get_current_buf()
    local path_ = vim.api.nvim_buf_get_name(buffer_)
    if #path_ > 0 and vim.uv.fs_stat(path_) then
      vim.fs.rm(path_)
      vim.notify("Removed file: " .. path_, vim.log.levels.INFO)
    end
    close_window_to_last_accessed()
    if vim.api.nvim_buf_is_valid(buffer_) then
      vim.cmd.bwipeout { buffer_, bang = true }
    end
  end, { desc = "Remove current buffer's file and wipe the buffer" })
  vim.keymap.set("n", [[<leader>J]], function()
    local picked_windows = pick_windows {
      filter_rules = { autoselect_one = true, include_current_win = true },
    }
    if #picked_windows == 0 then
      return
    end

    local selected_tabpage = vim.v.count
    local origin_tabpage_current_window = vim.api.nvim_get_current_win()

    -- Reversing is needed to put windows in order these were picked.
    local windows = vim.iter(picked_windows):rev():totable()

    if selected_tabpage == 0 then
      -- When a window is moved to a new tab page it's window options are preserved.
      vim.api.nvim_set_current_win(table.remove(windows))
      vim.cmd.wincmd "T"
    else
      local current_tabpage_id = vim.api.nvim_get_current_tabpage()
      vim.cmd.normal(selected_tabpage .. "gt")
      local selected_tabpage_id = vim.api.nvim_get_current_tabpage()

      if current_tabpage_id == selected_tabpage_id then
        vim.notify(
          "Cannot move windows to the current tab page.",
          vim.log.levels.WARN
        )
        return
      end
    end

    local target_tabpage_current_window = vim.api.nvim_get_current_win()

    for _, window_ in pairs(windows) do
      local buffer_ = vim.api.nvim_win_get_buf(window_)
      vim.cmd.sbuffer(buffer_)

      -- Ensuring scratch windows `statusline`s are preserved.
      vim.opt_local.statusline = vim.wo[window_].statusline

      vim.api.nvim_set_current_win(target_tabpage_current_window)
    end

    for _, window_ in pairs(windows) do
      vim.api.nvim_set_current_win(window_)
      vim.cmd.wincmd "q"
    end

    if not vim.list_contains(picked_windows, origin_tabpage_current_window) then
      vim.api.nvim_set_current_win(origin_tabpage_current_window)
    end

    vim.api.nvim_set_current_win(target_tabpage_current_window)
  end, { desc = "Move picked windows to a new tab page" })
  vim.keymap.set("n", [[<leader>W]], function()
    with_change_marks(vim.api.nvim_get_current_buf(), function()
      local buffer_ = vim.api.nvim_buf_get_name(0)
      if path.remote(buffer_) then
        -- `++p` option causes an error when used with a "remote buffer".
        vim.cmd [[write]]
      else
        vim.cmd [[write ++p]]
      end
    end)
  end, { desc = "Like write ++p, but keep the [ and ] marks" })
  vim.keymap.set("n", [[<leader>Z]], function()
    scratch.open()
    vim.opt_local.filetype = "markdown"
    vim.cmd.startinsert()
  end, { desc = "Open markdown scratch buffer in insert mode" })
  vim.keymap.set({ "n", "v" }, { [[<C-w>y]], [[<C-w><C-y>]] }, function()
    local cursor = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())

    local origin_line, origin_column = cursor[1], cursor[2]

    local expr = operator.expr {
      function_ = function(region_)
        local origin_window = vim.api.nvim_get_current_win()

        local filetype = filetypes.at {
          buffer_number = region_.buffer_number,
          line = origin_line,
          column = origin_column,
        }

        local buffer_ = scratch.open()
        vim.opt_local.filetype = filetype
        vim.opt_local.statusline =
          status.buffer_statusline(region_.buffer_number)

        vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, region_.lines)

        -- Fix the cursor position as it was before spawning the scratch window
        local scratch_line = math.max(
          1,
          math.min(origin_line - region_.line_begin + 1, #region_.lines)
        )

        local column_offset
        if region_.type_ == "line" then
          column_offset = 0
        elseif region_.type_ == "char" then
          column_offset = scratch_line == 1 and region_.column_begin or 0
        else
          column_offset = region_.column_begin
        end
        local line_text = region_.lines[scratch_line] or ""
        local scratch_column =
          math.max(0, math.min(origin_column - column_offset, #line_text - 1))

        vim.api.nvim_win_set_cursor(
          vim.api.nvim_get_current_win(),
          { scratch_line, scratch_column }
        )

        scratch.bind_substitute_origin {
          binding_buffer_number = buffer_,
          origin_region = region_,
          origin_window_number = origin_window,
        }
      end,
      readonly = true,
    }
    return expr()
  end, { expr = true, desc = "Open a scratch window with selected lines" })
  vim.keymap.set(
    "n",
    [[<C-j>]],
    [[<C-w>yav]],
    { remap = true, desc = [[Alias for: <C-w>yav]] }
  )
  vim.keymap.set(
    "n",
    [[<C-k>]],
    [[<C-w>yiv]],
    { remap = true, desc = [[Alias for: <C-w>yiv]] }
  )
  vim.keymap.set("n", { [[<C-w>a]], [[<C-w><C-a>]] }, function()
    local window_ = window_picker.pick_window()
    if window_ ~= nil then
      vim.api.nvim_set_current_win(window_)
    end
  end, { desc = "Pick window" })
  vim.keymap.set("n", { [[<C-w><C-g>]] }, function()
    window.to_vertical(vim.api.nvim_get_current_win())
  end, {
    desc = "Move current window to a vertical split right of the origin window",
  })
  vim.keymap.set("n", { [[<C-w>e]], [[<C-w><C-e>]] }, function()
    local last_accessed_window = vim.fn.win_getid(vim.fn.winnr "#")
    local current_window = vim.api.nvim_get_current_win()

    vim.cmd.windo "wincmd J"
    vim.api.nvim_set_current_win(current_window)
    vim.cmd.wincmd "H"

    if last_accessed_window > 0 and last_accessed_window ~= current_window then
      vim.api.nvim_set_current_win(last_accessed_window)
      vim.api.nvim_set_current_win(current_window)
    end
  end, { desc = "Apply tall layout" })
  vim.keymap.set("n", { [[<C-w>m]], [[<C-w><C-m>]] }, function()
    local last_accessed_window = vim.fn.win_getid(vim.fn.winnr "#")
    local current_window = vim.api.nvim_get_current_win()

    if last_accessed_window > 0 and last_accessed_window ~= current_window then
      vim.api.nvim_win_close(last_accessed_window, true)
    else
      vim.notify("No last accessed window.", vim.log.levels.INFO)
    end
  end, { desc = "Close last accessed window" })
  vim.keymap.set("n", { [[<C-w>u]], [[<C-w><C-u>]] }, function()
    local windows =
      pick_windows { filter_rules = { include_current_win = true } }
    if #windows == 0 then
      return
    end

    local current_window = vim.api.nvim_get_current_win()

    for _, window_ in pairs(windows) do
      vim.api.nvim_set_current_win(window_)
      vim.cmd.wincmd "q"
    end

    if not vim.list_contains(windows, current_window) then
      vim.api.nvim_set_current_win(current_window)
    end
  end, { desc = "Quit picked window" })
  vim.keymap.set("n", { [[<C-w>yy]], [[<C-w><C-y><C-y>]] }, function()
    local origin_buffer = vim.api.nvim_get_current_buf()
    local origin_window = vim.api.nvim_get_current_win()

    local cursor = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())
    local line, column = cursor[1], cursor[2]

    local region_ = region.from {
      buffer_number = origin_buffer,
      line_begin = line,
      column_begin = 0,
      line_end = line - 1 + vim.v.count1,
      column_end = 0,
      type_ = "line",
    }

    vim.api.nvim_buf_set_mark(origin_buffer, "[", line, 0, {})
    vim.api.nvim_buf_set_mark(
      origin_buffer,
      "]",
      line - 1 + vim.v.count1,
      0,
      {}
    )

    local filetype = filetypes.at {
      buffer_number = origin_buffer,
      line = line,
      column = column,
    }

    local buffer_ = scratch.open()
    vim.opt_local.filetype = filetype
    vim.opt_local.statusline = status.buffer_statusline(region_.buffer_number)

    vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, region_.lines)

    scratch.bind_substitute_origin {
      binding_buffer_number = buffer_,
      origin_region = region_,
      origin_window_number = origin_window,
    }
  end, { desc = "Open a scratch window with [count] lines" })
  vim.keymap.set("n", [[<leader>b]], function()
    local buffer_ = vim.api.nvim_get_current_buf()
    close_window_to_last_accessed()
    if vim.api.nvim_buf_is_valid(buffer_) then
      vim.cmd.bwipeout { buffer_, bang = true }
    end
  end, { desc = "Wipe buffer and enter last accessed window" })
  vim.keymap.set("n", [[<leader>n]], function()
    local buffer_ = vim.api.nvim_get_current_buf()
    local cursor = vim.api.nvim_win_get_cursor(vim.api.nvim_get_current_win())
    local line = cursor[1]

    vim.api.nvim_buf_set_lines(buffer_, line, -1, false, {})
    vim.api.nvim_buf_set_lines(buffer_, 0, line - 1, false, {})
  end, { desc = "Keep only the current line" })
  vim.keymap.set("n", [[<leader>v]], function()
    local mode = vim.fn.visualmode()
    if string.len(mode) == 0 then
      mode = "v"
    elseif mode == "\22" then
      mode = "<C-v>"
    end
    return "`[" .. mode .. "`]"
  end, {
    expr = true,
    desc = "Visually select previously changed or yanked text region",
  })
  vim.keymap.set("n", [[Z!]], [[<Cmd>qall!<CR>]], { desc = "qall!" })
  vim.keymap.set("n", [[ZA]], [[<Cmd>qall<CR>]], { desc = "qall" })
  vim.keymap.set("n", [[ZW]], [[<Cmd>wqall ++p<CR>]], { desc = "wqall ++p" })
  vim.keymap.set("n", [[<leader>e]], [[<Cmd>e!<CR>]], { desc = "e!" })
  vim.keymap.set("n", [[<leader>w]], function()
    with_change_marks(vim.api.nvim_get_current_buf(), function()
      local buffer_ = vim.api.nvim_buf_get_name(0)
      if path.remote(buffer_) then
        -- `++p` option causes an error when used with a "remote buffer".
        vim.cmd [[update]]
      else
        vim.cmd [[update ++p]]
      end
    end)
  end, { desc = "Like update ++p, but keep the [ and ] marks" })
  vim.keymap.set("n", [[<leader>z]], function()
    scratch.open()
    vim.opt_local.filetype = "markdown"
  end, { desc = "Open markdown scratch buffer" })
  vim.keymap.set("n", [[ZB]], function()
    local last_accessed_window = vim.fn.win_getid(vim.fn.winnr "#")
    local current_window = vim.api.nvim_get_current_win()

    if last_accessed_window > 0 and last_accessed_window ~= current_window then
      return [[<C-w>p<C-w>m]]
    else
      return [[ZQ]]
    end
  end, {
    expr = true,
    remap = true,
    desc = [[Close window and enter last accessed window]],
  })
  vim.keymap.set("n", [[@"]], [[<Cmd>@"<CR>]], { desc = [[@"]] })
  vim.keymap.set("n", [[@+]], [[<Cmd>@+<CR>]], { desc = [[@+]] })
  vim.keymap.set({ "n", "v" }, [[<leader>']], [["_]], { desc = [["_]] })
  vim.keymap.set("i", [[<C-f>]], function()
    scratch.open_with_current_cursor_as_origin()
  end, {
    desc = "Open a scratch window for insertion into current cursor position",
  })
  vim.keymap.set(
    "i",
    [[<C-g><C-f>]],
    [[<C-f>]],
    { remap = false, desc = "Builtin <C-f>" }
  )
  vim.keymap.set(
    "i",
    [[<C-g><C-s>]],
    vim.lsp.buf.signature_help,
    { desc = "Signature help" }
  )
  vim.keymap.set(
    "i",
    [[#]],
    [[<C-v>#]],
    { desc = "Prevent indent removal when 'cindent' is on" }
  )

  -- overloads
  vim.keymap.set({ "n", "v" }, [["]], register.normalized_expr, {
    expr = true,
    desc = [[Same as "{register} binding but "unshifts" 1-0, ? and > keys]],
  })
  vim.keymap.set(
    "n",
    [[<C-l>]],
    [[<Cmd>mode | nohlsearch | diffupdate]]
      .. [[ | call nvim_buf_clear_namespace(0, nvim_create_namespace("nvim.multicursor"), 0, -1)]]
      .. [[ | fclose!<CR>]],
    { desc = "<C-l> with :fclose! (clears multicursors)" }
  )

  -- paste
  vim.keymap.set(
    "n",
    [[<leader>O]],
    [[<Cmd>execute "put! " .. v:register<CR>]],
    { desc = "put! v:register" }
  )
  vim.keymap.set(
    "n",
    [[<leader>o]],
    [[<Cmd>execute "put " .. v:register<CR>]],
    { desc = "put v:register" }
  )
  vim.keymap.set(
    "n",
    [[<leader>P]],
    [[<Cmd>execute "iput! " .. v:register<CR>]],
    { desc = "iput! v:register" }
  )
  vim.keymap.set(
    "n",
    [[<leader>p]],
    [[<Cmd>execute "iput " .. v:register<CR>]],
    { desc = "iput v:register" }
  )

  -- pickers
  vim.keymap.set(
    "n",
    [[<leader>+]],
    fzf.tmux_buffers,
    { desc = "Tmux buffers" }
  )
  vim.keymap.set(
    "n",
    [[<leader>=]],
    require "neoclip.fzf",
    { desc = "Open neoclip" }
  )
  vim.keymap.set(
    "n",
    [[<leader>;]],
    fzf.command_history,
    { desc = "Command history" }
  )
  vim.keymap.set("n", [[<leader>F]], pickers.grep_cword_by_filetype, {
    desc = "Search for word under the cursor in files with current buffer's extension",
  })
  vim.keymap.set("n", [[<leader>M]], fzf.marks, { desc = "List marks" })
  vim.keymap.set("n", "<leader>]", fzf.tagstack, { desc = "Tag-stack" })
  vim.keymap.set(
    { "n", "v" },
    [[<leader>:]],
    fzf.blines,
    { desc = "Grep current buffer or visually selected lines" }
  )
  vim.keymap.set(
    "n",
    [[<leader>f/]],
    fzf.search_history,
    { desc = "Search history" }
  )
  vim.keymap.set(
    "n",
    [[<leader>fA]],
    fzf.builtin,
    { desc = "All builtin pickers" }
  )
  vim.keymap.set("n", [[<leader>fW]], fzf.lines, { desc = "Grep buffers" })
  vim.keymap.set(
    "n",
    [[<leader>fC]],
    fzf.git_bcommits,
    { desc = "List commits affecting current buffer" }
  )
  vim.keymap.set(
    { "n", "v" },
    [[<leader>g]],
    operator.expr {
      function_ = function(region_)
        pickers.grep_by_filetype(table.concat(region_.lines, "\n"))
      end,
      readonly = true,
    },
    {
      expr = true,
      desc = "Grep by filetype with motion/selection as search query",
    }
  )
  vim.keymap.set("n", [[<leader>G]], function()
    pickers.grep_by_filetype(vim.fn.getreg(vim.v.register))
  end, { desc = "Grep by filetype with register as search query" })
  vim.keymap.set(
    "n",
    [[<leader>fg]],
    pickers.live_grep_by_filetype,
    { desc = "Grep files with extension" }
  )
  vim.keymap.set("n", [[<leader>fm]], function()
    pickers.flows {
      flows = flows,
    }
  end, { desc = "List flows" })
  vim.keymap.set(
    "n",
    [[<leader>fv]],
    pickers.directories,
    { desc = "List directories" }
  )
  vim.keymap.set(
    { "n", "v" },
    [[<leader>fw]],
    operator.expr {
      function_ = function(region_)
        fzf.lines { query = "'" .. table.concat(region_.lines, "\n") }
      end,
      readonly = true,
    },
    { expr = true, desc = "Search in buffers" }
  )
  vim.keymap.set("n", [[<leader>fa]], pickers.args, { desc = "Args" })
  vim.keymap.set("n", [[<leader>fb]], fzf.buffers, { desc = "List buffers" })
  vim.keymap.set(
    "n",
    [[<leader>fc]],
    fzf.lsp_references,
    { desc = "References" }
  )
  vim.keymap.set(
    "n",
    [[<leader>fd]],
    fzf.diagnostics_workspace,
    { desc = "List diagnostics" }
  )
  vim.keymap.set(
    "n",
    [[<leader>fi]],
    fzf.lsp_incoming_calls,
    { desc = "Incoming calls" }
  )
  vim.keymap.set(
    "n",
    [[<leader>fo]],
    fzf.lsp_outgoing_calls,
    { desc = "Outgoing calls" }
  )
  vim.keymap.set(
    "n",
    [[<leader>fE]],
    fzf.lsp_live_workspace_symbols,
    { desc = "Dynamic workspace symbols" }
  )
  vim.keymap.set(
    "n",
    [[<leader>fD]],
    fzf.lsp_document_diagnostics,
    { desc = "List diagnostics for current buffer" }
  )
  vim.keymap.set("n", [[<leader>fF]], function()
    fzf.files { cwd = buffer.dirname(0) }
  end, { desc = "List files relative to current buffer" })
  vim.keymap.set(
    "n",
    [[<leader>fl]],
    pickers.loclist,
    { desc = "List location list" }
  )
  vim.keymap.set("n", [[<leader>fR]], function()
    fzf.oldfiles { cwd = vim.fn.getcwd() }
  end, { desc = "List old files under cwd" })
  vim.keymap.set(
    "n",
    [[<leader>fL]],
    fzf.loclist_stack,
    { desc = "List location lists" }
  )
  vim.keymap.set(
    "n",
    [[<leader>fQ]],
    fzf.quickfix_stack,
    { desc = "List quickfix lists" }
  )
  vim.keymap.set("n", [[<leader>T]], fzf.tabs, { desc = "List tabs" })
  vim.keymap.set(
    "n",
    [[<leader>fe]],
    fzf.treesitter,
    { desc = "List treesitter symbols for current buffer" }
  )
  vim.keymap.set("n", [[<leader>ff]], fzf.files, { desc = "List files" })
  vim.keymap.set("n", [[<leader>fh]], fzf.git_hunks, { desc = "Git hunks" })
  vim.keymap.set(
    "n",
    [[<leader>fp]],
    fzf.filetypes,
    { desc = "List filetypes" }
  )
  vim.keymap.set(
    "n",
    [[<leader>fq]],
    pickers.quickfix,
    { desc = "List quickfix" }
  )
  vim.keymap.set("n", [[<leader>fr]], fzf.oldfiles, { desc = "List old files" })
  vim.keymap.set(
    "n",
    [[<leader>fs]],
    fzf.resume,
    { desc = "Resume most recent picker" }
  )
  vim.keymap.set("n", [[<leader>ft]], fzf.tags, { desc = "List tags" })
  vim.keymap.set("n", [[<leader>fu]], fzf.undotree, { desc = "Undotree" })
  vim.keymap.set(
    "n",
    [[<leader>fx]],
    fzf.registers,
    { desc = "List registers" }
  )
  vim.keymap.set("n", [[<leader>j]], fzf.jumps, { desc = "List jumplist" })
  vim.keymap.set("n", [[<leader>k]], fzf.changes, { desc = "List changes" })
  vim.keymap.set("n", [[<leader>x]], fzf.zoxide, { desc = "Open zoxide" })
  vim.keymap.set("n", [[<leader>K]], fzf.manpages, { desc = "List man pages" })
  vim.keymap.set("n", [[ZG]], function()
    local buffer_ = vim.api.nvim_get_current_buf()
    local lines = vim.api.nvim_buf_get_lines(
      buffer_,
      0,
      vim.api.nvim_buf_line_count(buffer_),
      true
    )
    pickers.grep_by_filetype(table.concat(lines, "\n"))
  end, {
    desc = [[Grep by filetype with buffer text as search query]],
  })

  -- popup-menu
  vim.keymap.set("i", [[<C-k>]], function()
    return vim.fn.pumvisible() == 1 and [[<Up>]] or [[<C-k>]]
  end, { expr = true, desc = "Go up in popup-menu" })
  vim.keymap.set("i", [[<C-j>]], function()
    return vim.fn.pumvisible() == 1 and [[<Down>]] or [[<C-j>]]
  end, { expr = true, desc = "Go down in popup-menu" })

  -- quickfix/location
  vim.keymap.set("n", [[<leader>qd]], function()
    local index = quickfix.get_current_item_index()
    local item = quickfix.get_current_item()
    quickfix.remove(index)
    utils.try(vim.cmd, [[cc ]] .. index)
    if item.text then
      vim.notify(
        "Removed quickfix item: " .. vim.trim(item.text),
        vim.log.levels.INFO
      )
    end
  end, { desc = "Remove current quickfix item" })
  vim.keymap.set("n", [[<leader>ld]], function()
    local index = location.get_current_item_index()
    local item = location.get_current_item()
    location.remove(index)
    utils.try(vim.cmd, [[ll ]] .. index)
    if item.text then
      vim.notify(
        "Removed location item: " .. vim.trim(item.text),
        vim.log.levels.INFO
      )
    end
  end, { desc = "Remove current location item" })

  vim.keymap.set("n", [[<leader>qe]], function()
    quickfix.reset()
    vim.notify(
      "Removed all quickfix items: " .. quickfix.get_title(),
      vim.log.levels.INFO
    )
  end, { desc = "Remove all quickfix items" })
  vim.keymap.set("n", [[<leader>le]], function()
    location.reset()
    vim.notify(
      "Removed all location items: " .. location.get_title(),
      vim.log.levels.INFO
    )
  end, { desc = "Remove all location items" })

  vim.keymap.set("n", [[<leader>qa]], function()
    quickfix.add_item(list.create_current_position_item())
    vim.cmd.clast()
  end, { desc = "Add current line as quickfix item" })
  vim.keymap.set("n", [[<leader>la]], function()
    location.add_item(list.create_current_position_item())
    vim.cmd.llast()
  end, { desc = "Add current line as location item" })

  vim.keymap.set(
    { "n", "o" },
    [[<leader>qj]],
    [[<Cmd>execute v:count1 .. 'cbelow'<CR>]],
    { desc = "cbelow" }
  )
  vim.keymap.set(
    { "n", "o" },
    [[<leader>lj]],
    [[<Cmd>execute v:count1 .. 'lbelow'<CR>]],
    { desc = "lbelow" }
  )
  vim.keymap.set(
    { "n", "o" },
    [[<leader>qk]],
    [[<Cmd>execute v:count1 .. 'cabove'<CR>]],
    { desc = "cabove" }
  )
  vim.keymap.set(
    { "n", "o" },
    [[<leader>lk]],
    [[<Cmd>execute v:count1 .. 'labove'<CR>]],
    { desc = "labove" }
  )

  vim.keymap.set("n", [[<leader>ql]], function()
    local name = utils.try(vim.fn.input, "Enter quickfix list: ")
    if name then
      quickfix.create(name)
    end
  end, { desc = "Create new quickfix list" })
  vim.keymap.set("n", [[<leader>ll]], function()
    local name = utils.try(vim.fn.input, "Enter location list: ")
    if name then
      location.create(name)
    end
  end, { desc = "Create new location list" })

  local function load_list(current_list, buffer_)
    local title = current_list.get_title()
    if #title == 0 then
      title = vim.api.nvim_buf_get_name(buffer_)
      current_list.set_title(title)
    end
    current_list.reset()
    current_list.add_from_buffer(buffer_)
    vim.notify(
      "Load list from the current buffer: " .. title,
      vim.log.levels.INFO
    )
  end

  ---@param type_ "quickfix"|"location"
  local function dump_list(type_)
    local current_list = list[type_]
    local dumped = current_list.dump()
    if #dumped == 0 then
      return
    end

    local origin_window = vim.api.nvim_get_current_win()

    local buffer_ = scratch.open()
    vim.opt_local.filetype = "sh"
    vim.opt_local.statusline = type_ .. " " .. status.statusline

    vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, dumped)
    vim.api.nvim_win_set_cursor(0, { current_list.get_current_item_index(), 0 })

    vim.keymap.set("n", [[ZP]], function()
      load_list(current_list, buffer_)

      -- The scratch window holds its own copy of the origin window's location
      -- list, so copy the loaded list back.
      if type_ == "location" and vim.api.nvim_win_is_valid(origin_window) then
        local items = location.get_items()
        local title = location.get_title()

        vim.api.nvim_win_call(origin_window, function()
          location.set_items(items)
          location.set_title(title)
        end)
      end
    end, {
      buffer = buffer_,
      desc = "Load scratch buffer's text into the " .. type_ .. " list",
    })
    vim.keymap.set("n", [[ZO]], [[ZPZB]], {
      buffer = buffer_,
      remap = true,
      desc = "Load scratch buffer's text into the "
        .. type_
        .. " list and close scratch window",
    })
  end

  vim.keymap.set("n", [[<leader>qR]], function()
    dump_list "quickfix"
  end, { desc = "Dump quickfix list in a scratch window" })
  vim.keymap.set("n", [[<leader>lR]], function()
    dump_list "location"
  end, { desc = "Dump location list in a scratch window" })
  vim.keymap.set("n", [[<leader>qw]], function()
    load_list(quickfix, vim.api.nvim_get_current_buf())
  end, { desc = "Load quickfix list from the current buffer" })
  vim.keymap.set("n", [[<leader>lw]], function()
    load_list(location, vim.api.nvim_get_current_buf())
  end, { desc = "Load location list from the current buffer" })

  -- register
  ---@param register_ string
  ---@return nil
  local function yank_buffer(register_)
    local buffer_ = vim.api.nvim_get_current_buf()
    local lines = vim.api.nvim_buf_get_lines(
      buffer_,
      0,
      vim.api.nvim_buf_line_count(buffer_),
      true
    )

    register.put(register_, lines)
  end

  vim.keymap.set("n", [[<leader>X]], function()
    scratch_register.edit(vim.v.register)
  end, { desc = "Edit register in a buffer" })
  vim.keymap.set("n", [[ZC]], function()
    local register_ = vim.v.register:lower()
    yank_buffer(register_)
    return [[ZB]]
  end, {
    expr = true,
    remap = true,
    desc = "Paste buffer's text into register and close window",
  })
  vim.keymap.set("n", [[ZX]], function()
    local register_ = vim.v.register:lower()
    yank_buffer(register_)
  end, {
    desc = "Paste buffer's text into register",
  })
  vim.keymap.set("n", [[Z?]], function()
    yank_buffer "/"
    return [[ZB]]
  end, {
    expr = true,
    remap = true,
    desc = [[Paste buffer's text into register "/, and close window]],
  })
  vim.keymap.set("n", [[ZL]], function()
    yank_buffer "/"
    return [[ZB<leader>l/]]
  end, {
    expr = true,
    remap = true,
    desc = [[Paste buffer's text into register "/, close window and then `lvimgrep//gj %`]],
  })
  vim.keymap.set("n", [[ZS]], function()
    yank_buffer "s"
    return [[ZB]]
  end, {
    expr = true,
    remap = true,
    desc = [[Paste buffer's text into register "s, and close window]],
  })

  -- repeat
  local last ---@type vim.event.cmdatom.data?
  vim.api.nvim_create_autocmd("CmdAtom", {
    callback = function(ev)
      local motion = ev.data.moved or ev.match == "motion"
      if
        motion and not (ev.data.changed or ev.data.lhs == "<leader><leader>")
      then
        last = ev.data
      end
    end,
  })
  vim.keymap.set("n", "<leader><leader>", function()
    vim.schedule(function()
      if last then
        vim.api.nvim_feedkeys(
          last.keys or last.lhs,
          last.keys and "n" or "m",
          false
        )
      end
    end)
  end)

  -- search
  ---@param opts { type: "quickfix"|"location" }
  ---@return nil
  local function global_list_match(opts)
    local pattern = vim.fn.getreg "/"
    if pattern == "" then
      vim.notify("No previous regular expression", vim.log.levels.ERROR)
      return
    end

    local ok, error_ = pcall(vim.fn.searchpos, pattern, "n")
    if not ok then
      vim.notify(error_, vim.log.levels.ERROR)
      return
    end

    local buffer_ = vim.api.nvim_get_current_buf()
    local lines = vim.api.nvim_buf_get_lines(buffer_, 0, -1, true)

    local view = vim.fn.winsaveview()
    vim.api.nvim_win_set_cursor(vim.api.nvim_get_current_win(), { 1, 0 })

    local items = {}
    local begin = vim.fn.searchpos(pattern, "cW")
    while begin[1] ~= 0 do
      local end_ = vim.fn.searchpos(pattern, "cenW")
      if end_[1] == 0 then
        end_ = begin
      end

      local end_line = lines[end_[1]]
      local end_offset = end_[2] <= #end_line
          and vim.str_utf_end(end_line, end_[2])
        or 0

      table.insert(items, {
        bufnr = buffer_,
        lnum = begin[1],
        col = begin[2],
        end_lnum = end_[1],
        end_col = end_[2] + end_offset + 1,
        text = lines[begin[1]],
      })

      begin = vim.fn.searchpos(pattern, "W")
    end

    vim.fn.winrestview(view)

    if opts.type == "quickfix" then
      vim.fn.setqflist({}, " ", { items = items, title = "/" .. pattern })
    else
      vim.fn.setloclist(0, {}, " ", { items = items, title = "/" .. pattern })
    end
  end

  ---@param region_ Region
  ---@return string
  local function region_pattern(region_)
    local esc_lines = vim
      .iter(region_.lines)
      :map(function(v)
        return vim.fn.escape(v, [[\]])
      end)
      :totable()
    return [[\V]] .. table.concat(esc_lines, [[\n]])
  end

  ---@param region_ Region
  ---@return nil
  local function put_region_to_search_register(region_)
    register.put("/", { region_pattern(region_) })
  end

  vim.keymap.set("n", [[<leader>#]], function()
    return "?" .. vim.fn.expand "<cword>" .. "\\c<CR>"
  end, { expr = true, desc = "Same as #, but without \\< and \\>" })
  vim.keymap.set("n", [[<leader>*]], function()
    return "/" .. vim.fn.expand "<cword>" .. "\\c<CR>"
  end, { expr = true, desc = "Same as *, but without \\< and \\>" })
  vim.keymap.set("n", [[<leader>l/]], function()
    global_list_match { type = "location" }
  end, { desc = "lvimgrep//gj %" })
  vim.keymap.set("n", [[<leader>q/]], function()
    global_list_match { type = "quickfix" }
  end, { desc = "vimgrep//gj %" })
  vim.keymap.set(
    { "n", "v" },
    [[<leader>/]],
    operator.expr {
      function_ = put_region_to_search_register,
      readonly = true,
    },
    { expr = true, desc = "Set selection to / register" }
  )
  vim.keymap.set(
    "n",
    [[<leader>//]],
    [[<leader>/_]],
    { remap = true, desc = "Set [count] lines to / register" }
  )
  vim.keymap.set(
    { "n", "v" },
    [[<leader>?]],
    operator.expr {
      function_ = function(region_)
        put_region_to_search_register(region_)
        global_list_match { type = "location" }
      end,
      readonly = true,
    },
    {
      expr = true,
      desc = "Set selection to / register and then `lvimgrep//gj %`",
    }
  )
  vim.keymap.set("n", [[<leader>??]], [[<leader>?_]], {
    remap = true,
    desc = "Set [count] lines to / register and then `lvimgrep//gj %`",
  })
  vim.keymap.set(
    "v",
    [[<leader>#]],
    operator.expr {
      function_ = function(region_)
        vim.fn.setreg("/", region_pattern(region_) .. [[\c]])
        vim.v.searchforward = false
        vim.cmd.normal "n"
      end,
      readonly = true,
    },
    { expr = true, desc = "Same as #, but without \\< and \\>" }
  )
  vim.keymap.set(
    "v",
    [[<leader>*]],
    operator.expr {
      function_ = function(region_)
        vim.fn.setreg("/", region_pattern(region_) .. [[\c]])
        vim.v.searchforward = true
        vim.cmd.normal "n"
      end,
      readonly = true,
    },
    { expr = true, desc = "Same as *, but without \\< and \\>" }
  )

  -- surround
  vim.keymap.set("i", "<C-b>", "<Plug>(nvim-surround-insert)", {
    desc = "Add a surrounding pair around the cursor (insert mode)",
  })
  vim.keymap.set("n", "ys", "<Plug>(nvim-surround-normal)", {
    desc = "Add a surrounding pair around a motion (normal mode)",
  })
  vim.keymap.set("v", "<C-b>", "<Plug>(nvim-surround-visual)", {
    desc = "Add a surrounding pair around a visual selection",
  })
  vim.keymap.set("n", "ds", "<Plug>(nvim-surround-delete)", {
    desc = "Delete a surrounding pair",
  })
  vim.keymap.set("n", "cs", "<Plug>(nvim-surround-change)", {
    desc = "Change a surrounding pair",
  })

  -- tabs
  vim.keymap.set("n", [[<leader>tc]], function()
    if #vim.api.nvim_list_tabpages() == 1 then
      vim.cmd.qall { bang = true }
    else
      vim.cmd.tabclose()
    end
  end, { desc = "Close tab" })
  vim.keymap.set(
    "n",
    [[<leader>tm]],
    [[<Cmd>tabclose #<CR>]],
    { desc = "Close last accessed tab" }
  )
  vim.keymap.set(
    "n",
    [[<leader>to]],
    [[<Cmd>tabonly<CR>]],
    { desc = "Focus tab" }
  )
  vim.keymap.set("n", [[<leader>tw]], function()
    if #vim.api.nvim_list_tabpages() == 1 then
      vim.cmd.xall()
    else
      vim.cmd.windo "update"
      vim.cmd.tabclose()
    end
  end, { desc = "Update tab's buffers and close" })
  vim.keymap.set("n", [[<leader>th]], function()
    for _ = 1, vim.v.count1 do
      vim.cmd "-tabmove"
    end
  end, { desc = "Move tab left" })
  vim.keymap.set("n", [[<leader>tl]], function()
    for _ = 1, vim.v.count1 do
      vim.cmd "+tabmove"
    end
  end, { desc = "Move tab right" })

  -- tags
  vim.keymap.set("n", [[<leader>tg]], function()
    local language = vim.bo.filetype
    return [[:!ctags -R --languages=]] .. language .. [[ .]]
  end, { expr = true, desc = "Generate tags" })

  -- text manipulation
  vim.keymap.set(
    { "n", "v" },
    [[<leader>A]],
    operator.expr { function_ = char.append_prompt },
    {
      expr = true,
      desc = "Append character",
    }
  )
  vim.keymap.set(
    { "n", "v" },
    [[<leader>I]],
    operator.expr { function_ = char.prepend_prompt },
    {
      expr = true,
      desc = "Prepend character",
    }
  )
  vim.keymap.set(
    "n",
    [[<leader>$]],
    [[<Cmd>keeppatterns %substitute/\s\+$//gc<CR>]],
    { desc = "Remove trailing whitespaces" }
  )
  vim.keymap.set(
    { "n", "v" },
    [[<leader>S]],
    [[<Cmd>%substitute//\=@s/gc<CR>]],
    {
      desc = [[Substitute with the contents of "s register]],
    }
  )
  vim.keymap.set(
    { "n", "v" },
    [[<leader>s]],
    operator.expr { function_ = char.substitute_prompt },
    {
      expr = true,
      desc = "Substitute character",
    }
  )
  vim.keymap.set("n", [[<leader>tf]], function()
    local window_ = vim.api.nvim_get_current_win()
    local cursor = vim.api.nvim_win_get_cursor(window_)

    vim.cmd [[keepjumps normal gqal]]

    utils.try(vim.api.nvim_win_set_cursor, window_, cursor)
  end, { desc = "Format the buffer" })

  -- text objects
  vim.keymap.set(
    "o",
    [[<C-q>]],
    [[V<C-s>]],
    { remap = true, desc = "Leap select linewise" }
  )
  vim.keymap.set(
    "o",
    "a%",
    ":<C-U>execute 'normal v' .. v:count1 .. 'a%'<CR>",
    { desc = "Missing text object for a% from matchit" }
  )
  vim.keymap.set({ "o", "v" }, "a;", function()
    return "a" .. vim.fn.getcharsearch().char
  end, { expr = true, desc = "Around last search char" })
  vim.keymap.set({ "o", "v" }, "aa", "a<", { desc = "a<" })
  vim.keymap.set({ "o", "v" }, "ae", function()
    require("leap.treesitter").select {
      opts = require("leap.user").with_traversal_keys("<C-n>", "<C-p>"),
    }
    if vim.fn.mode() == "v" then
      vim.cmd "normal! V"
    end
  end, { desc = "Leap select treesitter node linewise" })
  vim.keymap.set({ "o", "v" }, "aq", function()
    return "a" .. quote.nearest_at_cursor()
  end, { expr = true, desc = "Around nearest quote" })
  vim.keymap.set({ "o", "v" }, "ar", "a[", { desc = "a[" })
  vim.keymap.set(
    { "o", "v" },
    "av",
    ":<C-U>normal '[V']<CR>",
    { desc = "Previously changed or yanked text region selected linewise" }
  )
  vim.keymap.set({ "o", "v" }, "i;", function()
    return "i" .. vim.fn.getcharsearch().char
  end, { expr = true, desc = "Inside last search char" })
  vim.keymap.set({ "o", "v" }, "ia", "i<", { desc = "i<" })
  vim.keymap.set({ "o", "v" }, "ie", function()
    require("leap.treesitter").select {
      opts = require("leap.user").with_traversal_keys("<C-n>", "<C-p>"),
    }
  end, { desc = "Leap select treesitter node" })
  vim.keymap.set({ "o", "v" }, "iq", function()
    return "i" .. quote.nearest_at_cursor()
  end, { expr = true, desc = "Inside nearest quote" })
  vim.keymap.set({ "o", "v" }, "ir", "i[", { desc = "i[" })
  vim.keymap.set(
    { "o", "v" },
    "iv",
    ":<C-U>normal `[v`]<CR>",
    { desc = "Previously changed or yanked text region selected charwise" }
  )

  -- tmux
  vim.keymap.set("n", [[<leader>"]], function()
    tmux.run { "split-window", "-v", "-c", buffer.dirname(0) }
  end, {
    desc = "Spawn new tmux pane vertically with buffer's parent directory as CWD",
  })
  vim.keymap.set("n", [[<leader>%]], function()
    tmux.run { "split-window", "-h", "-c", buffer.dirname(0) }
  end, {
    desc = "Spawn new tmux pane horizontally with buffer's parent directory as CWD",
  })
  vim.keymap.set(
    { "n", "v" },
    [[<leader>!]],
    operator.expr {
      function_ = function(region_)
        tmux.send("{last}", region_.lines, region_.type_ == "line")
      end,
      readonly = true,
    },
    { expr = true, desc = "Send selection to last tmux pane" }
  )
  vim.keymap.set("n", [[<leader>!!]], [[<leader>!_]], {
    remap = true,
    desc = "Send [count] lines to last tmux pane",
  })
  vim.keymap.set(
    { "n", "v" },
    [[<leader>@]],
    operator.expr {
      function_ = function(region_)
        local pane = tmux.pick_pane()
        if pane then
          tmux.send(pane, region_.lines, region_.type_ == "line")
        end
      end,
      readonly = true,
    },
    { expr = true, desc = "Send selection to picked tmux pane" }
  )
  vim.keymap.set("n", [[<leader>@@]], [[<leader>@_]], {
    remap = true,
    desc = "Send [count] lines to picked tmux pane",
  })

  -- undo
  vim.keymap.set(
    "n",
    [[<leader>U]],
    [[<Cmd>Undotree<CR>]],
    { desc = "Undotree" }
  )
  vim.keymap.set(
    "n",
    [[<leader>r]],
    [[<Cmd>execute 'later ' .. v:count1 .. 'f'<CR>]],
    { desc = "later [count]f" }
  )
  vim.keymap.set(
    "n",
    [[<leader>u]],
    [[<Cmd>execute 'earlier ' .. v:count1 .. 'f'<CR>]],
    { desc = "earlier [count]f" }
  )

  -- yank
  vim.keymap.set(
    { "n", "v" },
    [[<leader>Y]],
    [["+yg_]],
    { desc = [[Alias for: "+yg_]] }
  )
  vim.keymap.set(
    { "n", "v" },
    [[<leader>y]],
    [["+y]],
    { desc = [[Alias for: "+y]] }
  )
end
set_bindings()

local function set_commands()
  ---@param buffer_ integer
  ---@param dest string
  ---@return string
  local function move_target(buffer_, dest)
    local stat = vim.uv.fs_stat(dest)
    if stat and stat.type == "directory" or vim.fs.basename(dest) == "" then
      return vim.fs.joinpath(
        dest,
        vim.fs.basename(vim.api.nvim_buf_get_name(buffer_))
      )
    end

    return dest
  end

  vim.api.nvim_create_user_command("History", function(opts)
    local command = { "atuin", "search", "--reverse", "--format", "{command}" }
    if opts.bang then
      vim.list_extend(command, { "--cwd", vim.fn.getcwd() })
    end

    local result = vim.system(command, { text = true }):wait()
    if result.code ~= 0 and result.stderr == "" then
      vim.notify(
        "No shell history" .. (opts.bang and " for cwd." or "."),
        vim.log.levels.WARN
      )
      return
    elseif result.code ~= 0 then
      vim.notify(
        "Command `"
          .. table.concat(command, " ")
          .. "` has failed with code "
          .. result.code
          .. " and stderr:\n"
          .. result.stderr,
        vim.log.levels.ERROR
      )
      return
    end

    local buffer_ = scratch.open()
    vim.opt_local.filetype = "sh"
    vim.opt_local.statusline = (opts.bang and "cwd-history " or "history ")
      .. status.statusline

    vim.api.nvim_buf_set_lines(
      buffer_,
      0,
      1,
      false,
      vim.split(result.stdout, "\n", { trimempty = true })
    )
  end, {
    bang = true,
    desc = "Open a scratch window with a Shell history fetched from atuin (! for cwd only)",
  })
  vim.api.nvim_create_user_command("Cp", function(opts)
    local buffer_ = vim.api.nvim_get_current_buf()
    local dest = move_target(buffer_, opts.fargs[1])

    if buffer.type_(buffer_) == "scratch" then
      buffer.as_temporary(buffer_)
    end

    vim.cmd(
      "write"
        .. (opts.bang and "!" or "")
        .. " ++p "
        .. vim.fn.fnameescape(dest)
    )
    vim.cmd.edit "#"
  end, {
    nargs = 1,
    bang = true,
    complete = "file",
    desc = "Write the current buffer to {file}",
  })
  vim.api.nvim_create_user_command("Mv", function(opts)
    local buffer_ = vim.api.nvim_get_current_buf()
    local dest = move_target(buffer_, opts.fargs[1])

    if buffer.type_(buffer_) == "scratch" then
      buffer.as_temporary(buffer_)
    end

    vim.cmd(
      "saveas"
        .. (opts.bang and "!" or "")
        .. " ++p "
        .. vim.fn.fnameescape(dest)
    )

    local previous_buffer = vim.fn.bufnr "#"
    local previous = vim.fn.expand "#"
    if #previous > 0 then
      pcall(vim.fs.rm, previous)
      vim.cmd.bwipeout(previous_buffer)
    end
  end, {
    nargs = 1,
    bang = true,
    complete = "file",
    desc = "Rename the current file to {file}",
  })
  vim.api.nvim_create_user_command("Flow", function(opts)
    local key = opts.fargs[1]

    for _, flow in pairs(flows) do
      if flow.key == key then
        flow.flow()
        return
      end
    end

    vim.notify("No flow with key: " .. key, vim.log.levels.ERROR)
  end, {
    nargs = 1,
    complete = function(arg_lead)
      local keys = {}

      for _, flow in pairs(flows) do
        if flow.key:sub(1, #arg_lead) == arg_lead then
          table.insert(keys, flow.key)
        end
      end

      return keys
    end,
    desc = "Run flow",
  })
end
set_commands()

local function set_autocommands()
  vim.api.nvim_create_autocmd("BufReadPost", {
    callback = function()
      vim.opt_local.include = ""
    end,
  })
  vim.api.nvim_create_autocmd("BufReadPost", {
    pattern = "*.msg",
    callback = function()
      scratch.open()
      vim.opt_local.filetype = "markdown"

      vim.cmd [[0r !markitdown-wrapper #:S]]
      vim.cmd.normal [[gg]]
    end,
  })
  -- Show most recent commit when entering "COMMIT_EDITMSG".
  vim.api.nvim_create_autocmd("BufReadPost", {
    pattern = "COMMIT_EDITMSG",
    command = "G log --max-count=100 | wincmd k",
  })
  vim.api.nvim_create_autocmd({ "InsertLeave", "WinEnter" }, {
    callback = function()
      vim.opt_local.cursorline = true
    end,
  })
  vim.api.nvim_create_autocmd({ "InsertEnter", "WinLeave" }, {
    callback = function()
      vim.opt_local.cursorline = false
    end,
  })
  vim.api.nvim_create_autocmd("TermOpen", {
    callback = function()
      vim.opt_local.spell = false
    end,
  })
  vim.api.nvim_create_autocmd("TextYankPost", {
    callback = function()
      vim.hl.hl_op { higroup = "Visual", timeout = 300 }
    end,
  })
  vim.api.nvim_create_autocmd("User", {
    pattern = {
      "FugitiveIndex",
      "FugitiveObject",
      "FugitivePager",
      "FugitiveStageBlob",
    },
    callback = function(ev)
      for _, mode in ipairs { "n", "v" } do
        pcall(vim.keymap.del, mode, ".", { buffer = ev.buf })
      end
    end,
  })
end
set_autocommands()

local function set_templates()
  local function enable_template(pattern, template)
    local template_path =
      vim.fs.joinpath(vim.fn.stdpath "config", "etc", "templates", template)
    vim.api.nvim_create_autocmd("BufNewFile", {
      pattern = pattern,
      callback = function(ev)
        local lines = vim.api.nvim_buf_get_lines(
          ev.buf,
          0,
          vim.api.nvim_buf_line_count(ev.buf),
          true
        )
        if #lines == 1 and lines[1] == "" then
          vim.cmd(
            [[0r ]]
              .. vim.fn.fnameescape(template_path)
              .. [[ | normal G"_ddgg]]
          )
        end
      end,
    })
  end

  enable_template("*.cpp", "template.cpp")
  enable_template("*.dot", "template.dot")
  enable_template("*.hs", "template.hs")
  enable_template("*.java", "template.java")
  enable_template("*.md", "template.md")
  enable_template("*.pl", "template.pl")
  enable_template("*.scala", "template.scala")
  enable_template("tmux.sh", "tmux-template.sh")
  enable_template("*.sh", "template.sh")
end
set_templates()
