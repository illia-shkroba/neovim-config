return {
  "ibhagwan/fzf-lua",
  dependencies = { "nvim-tree/nvim-web-devicons" },
  opts = {},
  config = function()
    local fzf = require "fzf-lua"
    local fzf_defaults = (require "fzf-lua.defaults").defaults
    local fzf_utils = require "fzf-lua.utils"
    local path = require "fzf-lua.path"
    local pickers = require "plugins.fzf.pickers"
    local register = require "text.register"
    local scratch = require "scratch"
    local scratch_register = require "scratch.register"
    local scratch_tmux = require "scratch.tmux"
    local status = require "status"
    local utils = require "utils"
    local win = require "fzf-lua.win"
    local window = require "window"

    local function args(selected, opts)
      utils.try(vim.cmd, [[argdelete *]])
      fzf.actions.arg_add(selected, opts)
    end

    local function wipeout_buffers(selected, opts)
      for _, sel in ipairs(selected) do
        local entry = path.entry_to_file(sel, opts)
        if entry.bufnr then
          vim.api.nvim_buf_delete(entry.bufnr, { force = true })
        end
      end
    end

    -- Switch to another picker with the current query.
    local function switch_to(picker)
      return function(_, opts)
        picker { query = opts.last_query }
      end
    end

    -- Windows of a tab that get an entry in the `tabs` picker list.
    local function displayed_windows(tabh)
      return vim.tbl_filter(function(window_)
        local buffer = vim.api.nvim_win_get_buf(window_)
        -- Ignore floating windows including `fzf`'s `tabs` picker.
        -- Floating windows have `relative == "editor"`.
        return vim.api.nvim_win_get_config(window_).relative == ""
          and vim.api.nvim_buf_is_loaded(buffer)
          and vim.bo[buffer].filetype ~= "qf"
      end, vim.api.nvim_tabpage_list_wins(tabh))
    end

    -- Position of a tab's topmost window entry in the `tabs` picker list.
    local function tab_position(target)
      local position = 0
      for tabnr, tabh in ipairs(vim.api.nvim_list_tabpages()) do
        local windows = displayed_windows(tabh)

        if tabnr == target then
          return position + (#windows > 0 and 2 or 1)
        end

        -- (+1) to skip title entries.
        position = position + 1 + #windows
      end

      return position
    end

    -- Move the cursor by tabs from the current entry.
    local function goto_tab(step)
      return function(selected, opts)
        -- `tabs` entries are prefixed with "<tabnr>\t<tabh>\t<winid>)".
        local tabh = tonumber((selected[1] or ""):match "(%d+)\t%d+%)")

        if tabh and vim.api.nvim_tabpage_is_valid(tabh) then
          local tabnr = vim.api.nvim_tabpage_get_number(tabh)
          opts.__locate_pos = tab_position(
            math.max(1, math.min(tabnr + step, #vim.api.nvim_list_tabpages()))
          )
        end
      end
    end

    ---@param selected string[]
    ---@return boolean?
    local function edit_register(selected)
      if #selected == 0 then
        return
      end

      -- `registers` entries are prefixed with "[<register>] [<regtype>] ".
      local register_ = selected[1]:match "%[(.-)%]"
      if register_ then
        scratch_register.edit(register_)
        return true
      end
    end

    local function edit_tmux_buffer(selected)
      if #selected == 0 then
        return
      end

      -- `tmux_buffers` entries are prefixed with "[<buffer>]: ".
      local buffer_name = selected[1]:match "^%[(.-)%]"
      if buffer_name then
        return scratch_tmux.edit(buffer_name)
      end
    end

    ---@param selected string[]
    ---@return boolean?
    local function scratch_undo_state(selected)
      if #selected == 0 then
        return
      end

      -- `undotree` entries are prefixed with a graph and "<seq>", as parsed by
      -- `fzf.actions.undo`.
      local state = fzf_utils.strip_ansi_coloring(selected[1]):match "%d+"
      if not state then
        return
      end

      local origin_buffer = vim.api.nvim_get_current_buf()

      local undofile = vim.fn.tempname()
      vim.api.nvim_buf_call(origin_buffer, function()
        vim.cmd.wundo { undofile, bang = true, mods = { silent = true } }
      end)

      local copy_buffer = vim.api.nvim_create_buf(false, true)
      local lines = vim.api.nvim_buf_get_lines(origin_buffer, 0, -1, true)
      vim.api.nvim_buf_set_lines(copy_buffer, 0, -1, true, lines)

      local ok, result = pcall(vim.api.nvim_buf_call, copy_buffer, function()
        local mods = { silent = true, noautocmd = true }
        if pcall(vim.cmd.rundo, { undofile, mods = mods }) then
          vim.cmd.undo { state, mods = mods }
        end
        return vim.api.nvim_buf_get_lines(copy_buffer, 0, -1, true)
      end)

      vim.api.nvim_buf_delete(copy_buffer, { force = true })
      vim.fs.rm(undofile, { force = true })

      if not ok then
        vim.notify(result, vim.log.levels.ERROR)
        return
      end

      local buffer_ = scratch.open()
      vim.bo[buffer_].filetype = vim.bo[origin_buffer].filetype
      vim.opt_local.statusline = "undo-"
        .. state
        .. " "
        .. status.buffer_statusline(origin_buffer)

      vim.api.nvim_buf_set_lines(buffer_, 0, -1, true, result)

      return true
    end

    local function close_tabs(selected, opts)
      local topmost_closed
      for _, sel in ipairs(selected) do
        -- `tabs` entries are prefixed with "<tabnr>\t<tabh>\t<winid>)".
        local tabh = tonumber(sel:match "(%d+)\t%d+%)")

        if tabh and vim.api.nvim_tabpage_is_valid(tabh) then
          local tabnr = vim.api.nvim_tabpage_get_number(tabh)

          utils.try(vim.cmd.tabclose, tabnr)

          -- `tabclose` may fail, e.g. on a modified buffer with `nohidden`, so
          -- track only the tabs that are actually gone.
          if
            not vim.api.nvim_tabpage_is_valid(tabh)
            and (not topmost_closed or tabnr < topmost_closed)
          then
            topmost_closed = tabnr
          end
        end
      end

      -- `tabs` picker keeps the cursor on `__locate_pos`, which is set on picker
      -- start to the current tab, on reload point it at the tab that took the
      -- place of the topmost closed one instead.
      if topmost_closed then
        local tabnr = math.min(topmost_closed, #vim.api.nvim_list_tabpages())
        opts.__locate_pos = tab_position(tabnr)
      end
    end

    fzf.setup {
      actions = {
        files = {
          true,
          ["alt-f"] = false,
          ["ctrl-alt-t"] = pickers.tmux_new_window,
          ["ctrl-alt-v"] = pickers.tmux_split_window_horizontally,
          ["ctrl-alt-x"] = pickers.tmux_split_window_vertically,
          ["ctrl-x"] = fzf.actions.file_split,
        },
      },
      defaults = {
        actions = {
          ["alt-n"] = pickers.yank,
          ["ctrl-s"] = false,
        },
      },
      keymap = {
        fzf = {
          ["alt-s"] = win.toggle_fullscreen,
          ["alt-e"] = "ignore",
        },
      },
      winopts = {
        on_create = function()
          -- Called once upon creation of the fzf main window.
          vim.keymap.set("t", "<C-r>", function()
            return [[<C-\><C-N>"]] .. vim.fn.getcharstr() .. [[pi]]
          end, { expr = true, buffer = true })
          vim.keymap.set("t", "<C-r><C-a>", function()
            vim.cmd.buffer "#"
            local word = vim.fn.expand "<cWORD>"
            vim.cmd.buffer "#"

            vim.api.nvim_feedkeys(word, "n", true)
          end, { buffer = true })
          vim.keymap.set("t", "<C-r><C-l>", function()
            vim.cmd.buffer "#"
            local word = vim.fn.getline "."
            vim.cmd.buffer "#"

            vim.api.nvim_feedkeys(word, "n", true)
          end, { buffer = true })
          vim.keymap.set("t", "<C-r><C-p>", function()
            vim.cmd.buffer "#"
            local word = vim.fn.expand "<cfile>"
            vim.cmd.buffer "#"

            vim.api.nvim_feedkeys(word, "n", true)
          end, { buffer = true })
          vim.keymap.set("t", "<C-r><C-w>", function()
            vim.cmd.buffer "#"
            local word = vim.fn.expand "<cword>"
            vim.cmd.buffer "#"

            vim.api.nvim_feedkeys(word, "n", true)
          end, { buffer = true })
        end,
      },
      args = {
        actions = {
          ["enter"] = function(selected, opts)
            if #selected ~= 1 then
              return fzf.actions.file_edit_or_qf(selected, opts)
            end

            local entry = path.entry_to_file(selected[1], opts)
            local target = vim.fs.abspath(vim.fs.normalize(entry.path))

            local count = vim
              .iter(vim.fn.argv())
              :enumerate()
              :find(function(_, arg)
                return vim.fs.abspath(vim.fs.normalize(arg)) == target
              end)

            if count then
              vim.cmd.argument(count)
            else
              fzf.actions.file_edit(selected, opts)
            end
          end,
          ["alt-r"] = switch_to(fzf.oldfiles),
          ["alt-t"] = switch_to(fzf.files),
          ["alt-u"] = switch_to(fzf.buffers),
          ["ctrl-x"] = fzf.actions.file_split,
          ["ctrl-z"] = { fn = fzf.actions.arg_del, reload = true },
        },
      },
      awesome_colorschemes = {
        actions = {
          ["ctrl-x"] = false,
          ["ctrl-z"] = { fn = fzf.actions.cs_delete, reload = true },
        },
      },
      buffers = {
        actions = {
          ["alt-a"] = switch_to(fzf.args),
          ["alt-r"] = switch_to(fzf.oldfiles),
          ["alt-t"] = switch_to(fzf.files),
          ["alt-z"] = { fn = wipeout_buffers, reload = true },
          ["ctrl-x"] = fzf.actions.file_split,
          ["ctrl-y"] = args,
          ["ctrl-z"] = { fn = fzf.actions.buf_del, reload = true },
          ["alt-y"] = fzf.actions.arg_add,
        },
      },
      changes = {
        actions = {
          ["ctrl-t"] = function(selected, opts)
            if #selected == 0 then
              return
            end
            vim.cmd "tab split"
            fzf.actions.goto_jump(selected, opts)
          end,
          ["ctrl-v"] = function(selected, opts)
            if #selected == 0 then
              return
            end
            vim.cmd.vsplit()
            fzf.actions.goto_jump(selected, opts)
          end,
          ["ctrl-x"] = function(selected, opts)
            if #selected == 0 then
              return
            end
            vim.cmd.split()
            fzf.actions.goto_jump(selected, opts)
          end,
        },
      },
      command_history = {
        actions = {
          ["ctrl-e"] = false,
          ["ctrl-f"] = fzf.actions.ex_run,
          ["ctrl-x"] = false,
          ["ctrl-z"] = {
            fn = fzf.actions.ex_del,
            field_index = "{+n}",
            reload = true,
          },
        },
      },
      dap = {
        breakpoints = {
          actions = {
            ["ctrl-x"] = fzf.actions.file_split,
            ["ctrl-z"] = { fn = fzf.actions.dap_bp_del, reload = true },
          },
        },
      },
      files = {
        actions = {
          ["alt-a"] = switch_to(fzf.args),
          ["alt-n"] = pickers.yank_paths,
          ["alt-r"] = switch_to(fzf.oldfiles),
          ["alt-u"] = switch_to(fzf.buffers),
          ["alt-space"] = function(_, opts)
            local cwd_only = not opts.__cwd_only
            opts.__call_fn(vim.tbl_deep_extend("keep", {
              __cwd_only = cwd_only,
              resume = true,
              winopts = {
                title = cwd_only and " Files (cwd) " or " Files ",
              },
              find_opts = (cwd_only and [[-maxdepth 1 ]] or "")
                .. fzf_defaults.files.find_opts,
              fd_opts = (cwd_only and [[--max-depth 1 ]] or "")
                .. fzf_defaults.files.fd_opts,
            }, opts.__call_opts or {}))
          end,
          ["ctrl-y"] = args,
          ["ctrl-z"] = {
            fn = pickers.remove_file,
            reload = true,
          },
          ["alt-y"] = fzf.actions.arg_add,
        },
      },
      git = {
        bcommits = {
          actions = {
            ["ctrl-x"] = fzf.actions.git_buf_split,
          },
        },
        blame = {
          actions = {
            ["ctrl-x"] = fzf.actions.git_buf_split,
          },
        },
        branches = {
          actions = {
            ["ctrl-x"] = false,
            ["ctrl-z"] = { fn = fzf.actions.git_branch_del, reload = true },
          },
        },
        stash = {
          actions = {
            ["ctrl-x"] = false,
            ["ctrl-z"] = { fn = fzf.actions.git_stash_drop, reload = true },
          },
        },
        hunks = {
          actions = {
            ["alt-r"] = {
              fn = function(_, opts)
                local call_opts = vim.deepcopy(opts.__call_opts or {})
                call_opts.ref, call_opts.cmd = nil, nil
                opts.__call_fn(call_opts)
              end,
              header = "all",
            },
            ["alt-h"] = {
              fn = function(_, opts)
                local call_opts = vim.deepcopy(opts.__call_opts or {})
                call_opts.ref = ""
                call_opts.cmd =
                  "git --no-pager diff --cached --color=always {ref1} {ref} {file}"
                opts.__call_fn(call_opts)
              end,
              header = "staged",
            },
            ["alt-u"] = {
              fn = function(_, opts)
                local call_opts = vim.deepcopy(opts.__call_opts or {})
                call_opts.ref, call_opts.cmd = "", nil
                opts.__call_fn(call_opts)
              end,
              header = "unstaged",
            },
          },
        },
        status = {
          actions = {
            ["ctrl-x"] = fzf.actions.file_split,
            ["ctrl-z"] = { fn = fzf.actions.git_reset, reload = true },
          },
        },
        worktrees = {
          actions = {
            ["ctrl-x"] = false,
            ["ctrl-z"] = { fn = fzf.actions.git_worktree_del, reload = true },
          },
        },
      },
      grep = {
        actions = {
          ["alt-space"] = function(_, opts)
            opts.__call_fn(vim.tbl_extend("keep", {
              search_paths = not opts.search_paths and vim
                .iter(vim.fn.argv())
                :map(function(arg)
                  return vim.fs.abspath(vim.fs.normalize(arg))
                end)
                :totable() or false,
              resume = true, -- keeps current query
            }, opts.__call_opts or {}))
          end,
          ["ctrl-y"] = args,
          ["alt-y"] = fzf.actions.arg_add,
        },
      },
      helptags = {
        actions = {
          ["ctrl-x"] = fzf.actions.help,
        },
      },
      jumps = {
        actions = {
          ["ctrl-t"] = function(selected, opts)
            if #selected == 0 then
              return
            end
            vim.cmd "tab split"
            fzf.actions.goto_jump(selected, opts)
          end,
          ["ctrl-v"] = function(selected, opts)
            if #selected == 0 then
              return
            end
            vim.cmd.vsplit()
            fzf.actions.goto_jump(selected, opts)
          end,
          ["ctrl-x"] = function(selected, opts)
            if #selected == 0 then
              return
            end
            vim.cmd.split()
            fzf.actions.goto_jump(selected, opts)
          end,
        },
      },
      keymaps = {
        actions = {
          ["ctrl-x"] = fzf.actions.keymap_split,
        },
      },
      loclist = {
        actions = {
          ["ctrl-x"] = fzf.actions.file_split,
          ["ctrl-z"] = { fn = fzf.actions.list_del, reload = true },
        },
      },
      manpages = {
        actions = {
          ["ctrl-x"] = fzf.actions.man,
        },
      },
      marks = {
        actions = {
          ["ctrl-x"] = fzf.actions.goto_mark_split,
          ["ctrl-z"] = { fn = fzf.actions.mark_del, reload = true },
        },
      },
      oldfiles = {
        actions = {
          ["alt-a"] = switch_to(fzf.args),
          ["alt-space"] = function(_, opts)
            opts.__call_fn(vim.tbl_extend("keep", {
              cwd_only = not opts.cwd_only,
              resume = true,
            }, opts.__call_opts or {}))
          end,
          ["alt-t"] = switch_to(fzf.files),
          ["alt-u"] = switch_to(fzf.buffers),
          ["ctrl-y"] = args,
          ["ctrl-z"] = {
            fn = pickers.remove_file,
            reload = true,
          },
          ["alt-y"] = fzf.actions.arg_add,
        },
      },
      quickfix = {
        actions = {
          ["ctrl-x"] = fzf.actions.file_split,
          ["ctrl-z"] = { fn = fzf.actions.list_del, reload = true },
        },
      },
      registers = {
        actions = {
          ["enter"] = edit_register,
          ["ctrl-t"] = function(selected)
            if edit_register(selected) then
              vim.cmd.wincmd "T"
            end
          end,
          ["ctrl-v"] = function(selected)
            if edit_register(selected) then
              window.to_vertical(vim.api.nvim_get_current_win())
            end
          end,
          ["ctrl-x"] = edit_register,
          ["ctrl-z"] = { fn = fzf.actions.reg_clear, reload = true },
        },
      },
      spellcheck = {
        actions = {
          ["alt-h"] = fzf.actions.spell_suggest,
        },
      },
      search_history = {
        actions = {
          ["enter"] = function(selected)
            if not selected[1] then
              return
            end
            register.put("/", { selected[1] })
          end,
          ["ctrl-e"] = false,
          ["ctrl-f"] = fzf.actions.search,
          ["ctrl-x"] = false,
          ["ctrl-z"] = {
            fn = fzf.actions.search_del,
            field_index = "{+n}",
            reload = true,
          },
        },
      },
      serverlist = {
        actions = {
          ["ctrl-x"] = false,
          ["ctrl-z"] = {
            fn = fzf.actions.serverlist_kill,
            reload = true,
            header = "kill",
          },
        },
      },
      tmux = {
        buffers = {
          actions = {
            ["ctrl-t"] = function(selected)
              if edit_tmux_buffer(selected) then
                vim.cmd.wincmd "T"
              end
            end,
            ["ctrl-v"] = function(selected)
              if edit_tmux_buffer(selected) then
                window.to_vertical(vim.api.nvim_get_current_win())
              end
            end,
            ["ctrl-x"] = edit_tmux_buffer,
          },
        },
      },
      tabs = {
        show_unlisted = true,
        actions = {
          ["alt-j"] = { fn = goto_tab(1), reload = true },
          ["alt-k"] = { fn = goto_tab(-1), reload = true },
          ["alt-z"] = { fn = close_tabs, reload = true },
          ["ctrl-x"] = fzf.actions.file_split,
          ["ctrl-z"] = { fn = fzf.actions.buf_del, reload = true },
        },
      },
      undotree = {
        actions = {
          ["ctrl-t"] = function(selected)
            if scratch_undo_state(selected) then
              vim.cmd.wincmd "T"
            end
          end,
          ["ctrl-v"] = function(selected)
            if scratch_undo_state(selected) then
              window.to_vertical(vim.api.nvim_get_current_win())
            end
          end,
          ["ctrl-x"] = scratch_undo_state,
        },
      },
      zoxide = {
        fzf_opts = {
          ["--multi"] = true,
          ["--no-multi"] = false,
        },
        actions = vim.tbl_deep_extend("keep", {
          ["ctrl-f"] = function(selected)
            if #selected == 0 then
              return
            end
            local buffer_ = scratch.open()
            vim.api.nvim_buf_set_lines(
              buffer_,
              0,
              1,
              false,
              vim.tbl_map(function(e)
                return e:match "[^\t]+$" or e
              end, selected)
            )
          end,
        }, pickers.directories_actions),
      },
    }

    fzf.register_ui_select()
  end,
}
