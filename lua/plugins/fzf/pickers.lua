local M = {}

local buffer = require "buffer"
local filetypes = require "filetypes"
local fzf = require "fzf-lua"
local path = require "fzf-lua.path"
local register = require "text.register"
local scratch = require "scratch"
local tmux = require "tmux"
local utils = require "fzf-lua.utils"

---@param entry string
---@param opts table<string, any>
---@return string
local function dirname_from_entry(entry, opts)
  local file = path.entry_to_file(entry, opts)
  if file.bufnr and vim.api.nvim_buf_is_valid(file.bufnr) then
    return buffer.dirname(file.bufnr)
  else
    return vim.fn.fnamemodify(file.path, ":p:h")
  end
end

---@param selected string[]
---@param opts table<string, any>
---@return string[]
local function unique_entry_dirnames(selected, opts)
  return vim.list.unique(vim.tbl_map(function(entry)
    return dirname_from_entry(entry, opts)
  end, selected))
end

---@param selected string[]
---@param opts table<string, any>
---@return nil
function M.tmux_new_window(selected, opts)
  for _, dir in ipairs(unique_entry_dirnames(selected, opts)) do
    tmux.run { "new-window", "-c", dir }
  end
end

---@param selected string[]
---@param opts table<string, any>
---@return nil
function M.tmux_split_window_horizontally(selected, opts)
  for _, dir in ipairs(unique_entry_dirnames(selected, opts)) do
    tmux.run { "split-window", "-h", "-c", dir }
  end
end

---@param selected string[]
---@param opts table<string, any>
---@return nil
function M.tmux_split_window_vertically(selected, opts)
  for _, dir in ipairs(unique_entry_dirnames(selected, opts)) do
    tmux.run { "split-window", "-v", "-c", dir }
  end
end

-- Entries are colored with ANSI codes and may be prefixed with git/file icons
-- separated from the entry with `utils.nbsp`.
---@param e string
---@return string
local function strip_entry(e)
  local stripped = utils.strip_ansi_coloring(e)
  return stripped:match(".*" .. utils.nbsp .. "(.*)") or stripped
end

---@param selected string[]
---@return nil
function M.yank(selected)
  register.put([["]], vim.tbl_map(strip_entry, selected))
end

---@param e string
---@param opts table<string, any>
---@return string
local function absolute_path_from_entry(e, opts)
  return path.entry_to_file(
    e:match "[^\t]+$" or e,
    { cwd = opts.cwd or utils.cwd() }
  ).path
end

---@param selected string[]
---@param opts table<string, any>
---@return string[]
local function absolute_paths_from_entries(selected, opts)
  return vim.tbl_map(function(e)
    return absolute_path_from_entry(e, opts)
  end, selected)
end

---@param selected string[]
---@param opts table<string, any>
---@return nil
function M.yank_paths(selected, opts)
  register.put([["]], absolute_paths_from_entries(selected, opts))
end

---@param selected string[]
---@param opts table<string, any>
---@param rm_opts? vim.fs.rm.Opts
---@return nil
function M.remove_file(selected, opts, rm_opts)
  for _, sel in ipairs(selected) do
    local entry = path.entry_to_file(sel, opts)
    local entry_path = entry.bufname or entry.path
    assert(entry_path, "entry doesn't contain filepath")
    pcall(vim.fs.rm, entry_path, rm_opts)
  end
end

M.directories_actions = {
  ["enter"] = function(selected, opts)
    if #selected == 0 then
      return
    end

    if #selected > 1 then
      return fzf.actions.file_sel_to_qf(
        absolute_paths_from_entries(selected, opts),
        opts
      )
    end

    opts.scope = "tab"
    fzf.actions.zoxide_cd({ absolute_path_from_entry(selected[1], opts) }, opts)
  end,
  ["alt-n"] = M.yank_paths,
  ["alt-t"] = function(selected, opts)
    if #selected == 0 then
      return
    end
    fzf.files { cwd = absolute_path_from_entry(selected[1], opts) }
  end,
  ["ctrl-alt-t"] = function(selected, opts)
    for _, e in ipairs(selected) do
      tmux.run { "new-window", "-c", absolute_path_from_entry(e, opts) }
    end
  end,
  ["ctrl-alt-v"] = function(selected, opts)
    for _, e in ipairs(selected) do
      tmux.run { "split-window", "-h", "-c", absolute_path_from_entry(e, opts) }
    end
  end,
  ["ctrl-alt-x"] = function(selected, opts)
    for _, e in ipairs(selected) do
      tmux.run { "split-window", "-v", "-c", absolute_path_from_entry(e, opts) }
    end
  end,
  ["ctrl-l"] = function(selected, opts)
    if #selected == 0 then
      return
    end
    opts.scope = "local"
    fzf.actions.zoxide_cd({ absolute_path_from_entry(selected[1], opts) }, opts)
  end,
  ["ctrl-t"] = function(selected, opts)
    local paths = absolute_paths_from_entries(selected, opts)

    for _, path_ in ipairs(paths) do
      vim.cmd.tabedit()
      vim.cmd("tcd " .. vim.fn.fnameescape(path_))
    end

    if #paths > 0 then
      vim.system(vim.list_extend({ "zoxide", "add", "--" }, paths))
    end
  end,
  ["ctrl-v"] = function(selected, opts)
    local paths = absolute_paths_from_entries(selected, opts)

    for _, path_ in ipairs(paths) do
      vim.cmd.vnew()
      vim.cmd("lcd " .. vim.fn.fnameescape(path_))
    end

    if #paths > 0 then
      vim.system(vim.list_extend({ "zoxide", "add", "--" }, paths))
    end
  end,
  ["ctrl-x"] = function(selected, opts)
    local paths = absolute_paths_from_entries(selected, opts)

    for _, path_ in ipairs(paths) do
      vim.cmd.new()
      vim.cmd("lcd " .. vim.fn.fnameescape(path_))
    end

    if #paths > 0 then
      vim.system(vim.list_extend({ "zoxide", "add", "--" }, paths))
    end
  end,
}

-- "escaped": search is regex-escaped, so it matches as is within one line.
-- "regex": search is a regex.
-- "literal": search matches as is across lines; it isn't split into globs on
-- " --" (`rg_glob`).
---@alias GrepMode "escaped"|"regex"|"literal"

---@param picker any
---@param search? string
---@param matching_filetypes? string[]
---@param search_paths? string[]|false
---@param query? string
---@param mode? GrepMode
---@return nil
local function grep_by_filetype(
  picker,
  search,
  matching_filetypes,
  search_paths,
  query,
  mode
)
  if matching_filetypes == nil then
    local filetype = vim.bo.filetype
    local filename = vim.fs.basename(vim.api.nvim_buf_get_name(0))

    matching_filetypes = filetypes.match_rg(filetype, filename)
  end

  mode = mode or "escaped"

  -- Switch to a file picker, using the grep search (if any) as its query.
  local function switch_to(file_picker)
    return function(_, opts)
      local file_query = search and vim.split(search, "\n")[1]
        or opts.last_query
      file_picker { query = file_query }
    end
  end

  local actions = {
    ["alt-r"] = switch_to(fzf.oldfiles),
    ["alt-t"] = switch_to(fzf.files),
    ["alt-u"] = switch_to(fzf.buffers),
    ["alt-p"] = function(_, grep_opts)
      M.rg_filetypes {
        winopts = {
          title = search and " Filetypes Grep (" .. search .. ") "
            or " Filetypes Grep ",
        },
        actions = {
          ["enter"] = function(selected, opts)
            grep_by_filetype(
              picker,
              search,
              selected,
              grep_opts.search_paths,
              opts.__INFO.last_query,
              mode
            )
          end,
        },
      }
    end,
    ["alt-e"] = function(_, opts)
      grep_by_filetype(
        picker,
        search,
        matching_filetypes,
        opts.search_paths,
        opts.last_query,
        mode == "regex" and "escaped" or "regex"
      )
    end,
    ["alt-l"] = function(_, opts)
      grep_by_filetype(
        picker,
        search,
        matching_filetypes,
        opts.search_paths,
        opts.last_query,
        mode == "literal" and "escaped" or "literal"
      )
    end,
  }

  local options = {}
  local title = " Grep "

  if
    #matching_filetypes > 0 and not vim.tbl_contains(matching_filetypes, "")
  then
    for _, sel in ipairs(matching_filetypes) do
      table.insert(options, "--type=" .. sel)
    end
    title = " Grep (" .. table.concat(matching_filetypes, ", ") .. ") "
  end

  if mode == "literal" then
    table.insert(options, "--multiline --fixed-strings")
  end

  picker {
    winopts = {
      title = title .. "(" .. mode .. ") ",
    },
    actions = actions,
    silent = true,
    search = search,
    search_paths = search_paths,
    no_esc = mode ~= "escaped",
    rg_glob = mode ~= "literal",
    query = query,
    rg_opts = table.concat(options, " ")
      .. " --column --line-number --no-heading --color=always --smart-case"
      .. " --max-columns=4096 -e",
  }
end

---@param opts table<string, any>?
---@return nil
function M.rg_filetypes(opts)
  opts = opts or {}
  opts.winopts = opts.winopts ~= nil and opts.winopts
    or {
      title = " Filetypes Grep ",
    }

  local all_filetypes = vim.tbl_keys(filetypes.rg_to_patterns)
  -- "" file type resembles "no file type".
  table.insert(all_filetypes, 1, "")
  fzf.fzf_exec(all_filetypes, opts)
end

---@param search? string
---@param matching_filetypes? string[]
---@return nil
function M.grep_by_filetype(search, matching_filetypes)
  grep_by_filetype(fzf.grep, search, matching_filetypes)
end

---@param matching_filetypes? string[]
---@return nil
function M.live_grep_by_filetype(matching_filetypes)
  grep_by_filetype(fzf.live_grep, nil, matching_filetypes)
end

---@param matching_filetypes? string[]
---@return nil
function M.grep_cword_by_filetype(matching_filetypes)
  grep_by_filetype(fzf.grep_cword, nil, matching_filetypes)
end

---@class DirectoriesInput
---@field query? string

---@param directories_input? DirectoriesInput
---@return nil
function M.directories(directories_input)
  directories_input = directories_input or {}

  fzf.files {
    query = directories_input.query,
    winopts = {
      title = " Directories ",
    },
    actions = vim.tbl_deep_extend("keep", {
      ["alt-space"] = function(_, opts)
        M.directories_cwd {
          query = opts.last_query,
        }
      end,
      ["ctrl-z"] = {
        fn = function(selected, opts)
          M.remove_file(selected, opts, { recursive = true })
        end,
        reload = true,
      },
    }, M.directories_actions),
    find_opts = [[-type d \! -path '*/.git/*']],
    fd_opts = [[--color=never --type d --exclude .git]],
  }
end

---@param directories_input? DirectoriesInput
---@return nil
function M.directories_cwd(directories_input)
  directories_input = directories_input or {}

  fzf.files {
    query = directories_input.query,
    winopts = {
      title = " Directories (cwd) ",
    },
    actions = vim.tbl_deep_extend("keep", {
      ["alt-space"] = function(_, opts)
        M.directories {
          query = opts.last_query,
        }
      end,
      ["ctrl-z"] = {
        fn = function(selected, opts)
          M.remove_file(selected, opts, { recursive = true })
        end,
        reload = true,
      },
    }, M.directories_actions),
    find_opts = [[-maxdepth 1 -type d \! -path '*/.git/*']],
    fd_opts = [[--max-depth 1 --color=never --type d --exclude .git]],
  }
end

---@class Flow
---@field key string
---@field name string
---@field flow fun(): nil

---@class FlowsInput
---@field flows Flow[]

---@param flows_input FlowsInput
---@return nil
function M.flows(flows_input)
  local names = vim
    .iter(flows_input.flows)
    :map(function(flow)
      return flow.name
    end)
    :totable()

  local name_to_flow = {}
  local name_to_key = {}
  for _, flow in ipairs(flows_input.flows) do
    name_to_flow[flow.name] = flow.flow
    name_to_key[flow.name] = flow.key
  end

  fzf.fzf_exec(names, {
    winopts = {
      title = " Flows ",
    },
    actions = {
      ["enter"] = function(selected)
        if #selected == 0 then
          return
        end

        local name = selected[1]
        local flow = name_to_flow[name]

        -- `fzf-lua` runs actions in terminal mode. `cmdline` is cleared when terminal mode is left.
        if vim.api.nvim_get_mode().mode == "t" then
          vim.api.nvim_create_autocmd("ModeChanged", {
            pattern = "t:*",
            once = true,
            callback = function()
              vim.schedule(flow)
            end,
          })
        end
      end,
      ["ctrl-f"] = function(selected)
        local name = selected[1]
        local key = name_to_key[name] or ""
        vim.cmd "stopinsert"
        vim.fn.feedkeys(":Flow " .. key, "nt")
      end,
    },
    fzf_opts = {
      ["--no-multi"] = true,
      ["--no-sort"] = true,
    },
  })
end

---@return nil
function M.git_recent_branches()
  local result = vim
    .system({
      "git",
      "reflog",
      "--grep-reflog=checkout:",
      "--format=%gs",
    }, { text = true })
    :wait()
  if result.code ~= 0 then
    vim.notify(result.stderr, vim.log.levels.ERROR)
    return
  end

  local seen, branches = {}, {}
  for line in vim.gsplit(result.stdout, "\n", { trimempty = true }) do
    local branch = line:match "%S+$"
    if not seen[branch] and not branch:match "^%x%x%x%x%x%x%x+$" then
      table.insert(branches, branch)
      seen[branch] = true
    end
  end

  fzf.fzf_exec(branches, {
    winopts = {
      title = " Recent Branches ",
    },
    actions = {
      ["enter"] = function(selected)
        if #selected == 0 then
          return
        end
        vim.cmd.Git("checkout " .. selected[1])
      end,
      ["ctrl-f"] = function(selected)
        if #selected == 0 then
          return
        end
        local buffer_ = scratch.open()
        vim.api.nvim_buf_set_lines(buffer_, 0, 1, false, { selected[1] })
      end,
    },
    fzf_opts = {
      ["--no-multi"] = true,
      ["--no-sort"] = true,
    },
  })
end

---@return nil
function M.args()
  fzf.args {
    locate = true,
    __locate_pos = math.max(1, vim.fn.argidx() + 1),
  }
end

---@return nil
function M.quickfix()
  fzf.quickfix {
    locate = true,
    __locate_pos = math.max(1, vim.fn.getqflist({ idx = 0 }).idx),
  }
end

---@return nil
function M.loclist()
  fzf.loclist {
    locate = true,
    __locate_pos = math.max(1, vim.fn.getloclist(0, { idx = 0 }).idx),
  }
end

return M
