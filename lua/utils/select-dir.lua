local M = {}

local uv = vim.uv or vim.loop
local CACHE_DIR = vim.fn.expand("~/.cache")
local CACHE_FILE = CACHE_DIR .. "/dir_search_history_vim.json"
local MAX_HISTORY = 20

local opts_in = {
  hidden = true,
  debug = false,
  no_ignore = false,
  show_preview = true,
}

local function notify_dir(dir)
  vim.notify(dir or "Null", vim.log.levels.INFO, { title = "base search dir" })
end

local function load_telescope()
  return {
    action_set = require("telescope.actions.set"),
    action_state = require("telescope.actions.state"),
    actions = require("telescope.actions"),
    conf = require("telescope.config").values,
    finders = require("telescope.finders"),
    make_entry = require("telescope.make_entry"),
    pickers = require("telescope.pickers"),
  }
end

local function ensure_cache_dir()
  if vim.fn.isdirectory(CACHE_DIR) == 0 then
    vim.fn.mkdir(CACHE_DIR, "p")
  end
end

local function read_json_file(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  if not content or content == "" then
    return nil
  end
  local ok, data = pcall(vim.json.decode, content)
  if ok and type(data) == "table" then
    return data
  end
  return nil
end

local function write_file_sync(path, content)
  local f = io.open(path, "w")
  if not f then
    return false
  end
  f:write(content)
  f:close()
  return true
end

M.write_file = function(path, content)
  uv.fs_open(path, "w", 438, function(open_err, fd)
    if open_err or not fd then
      return
    end
    uv.fs_write(fd, content, -1, function()
      uv.fs_close(fd)
    end)
  end)
end

M.save_unique_string = function(str)
  if not str or str == "" then
    return
  end
  local cache = type(vim.g.dir_cache) == "table" and vim.g.dir_cache or {}
  local new_cache = {}
  for _, v in ipairs(cache) do
    if v ~= str then
      table.insert(new_cache, v)
    end
  end
  table.insert(new_cache, str)
  if #new_cache > MAX_HISTORY then
    table.remove(new_cache, 1)
  end
  vim.g.dir_cache = new_cache
  vim.g.dir_stack_pt = #new_cache
end

M.save_dir = function()
  local cache = vim.g.dir_cache
  if type(cache) ~= "table" or #cache == 0 then
    return
  end

  ensure_cache_dir()
  local current_dir = vim.fn.getcwd()
  local existing_data = {}
  local data = read_json_file(CACHE_FILE)
  if data then
    for _, entry in ipairs(data) do
      if type(entry) == "table" and entry.current_dir ~= current_dir then
        table.insert(existing_data, entry)
      end
    end
  end

  table.insert(existing_data, { current_dir = current_dir, dir_cache = cache })
  local ok, encoded = pcall(vim.json.encode, existing_data)
  if ok then
    write_file_sync(CACHE_FILE, encoded)
  end
end

M.load_dir = function()
  ensure_cache_dir()
  local current_dir = vim.fn.getcwd()
  local dir_cache = {}
  local data = read_json_file(CACHE_FILE)

  if data then
    for _, entry in ipairs(data) do
      if type(entry) == "table" and entry.current_dir == current_dir and type(entry.dir_cache) == "table" then
        dir_cache = entry.dir_cache
        break
      end
    end
  end

  if #dir_cache == 0 then
    table.insert(dir_cache, current_dir)
  end

  vim.g.dir_cache = dir_cache
  vim.g.dir_stack_pt = #dir_cache
  return dir_cache[#dir_cache]
end

M.fzf_get_dirs = function()
  local ok, fzf = pcall(require, "fzf-lua")
  if not ok then
    vim.notify("fzf-lua is not installed.", vim.log.levels.ERROR)
    return
  end

  fzf.files({
    prompt = "Select a Directory: ",
    fzf_opts = { ["--ansi"] = "" },
    actions = {
      ["default"] = function(selected)
        if selected and #selected > 0 then
          vim.g.base_search_dir = selected[1]
          M.save_unique_string(selected[1])
          notify_dir(selected[1])
        end
      end,
    },
  })
end

local function build_find_dir_cmd()
  if opts_in.find_command then
    if type(opts_in.find_command) == "function" then
      return opts_in.find_command(opts_in)
    end
    return vim.deepcopy(opts_in.find_command)
  elseif vim.fn.executable("fd") == 1 then
    local cmd = { "fd", "--type", "d", "--color", "never" }
    if opts_in.hidden then
      table.insert(cmd, "--hidden")
    end
    if opts_in.no_ignore then
      table.insert(cmd, "--no-ignore")
    end
    return cmd
  elseif vim.fn.executable("fdfind") == 1 then
    local cmd = { "fdfind", "--type", "d", "--color", "never" }
    if opts_in.hidden then
      table.insert(cmd, "--hidden")
    end
    if opts_in.no_ignore then
      table.insert(cmd, "--no-ignore")
    end
    return cmd
  elseif vim.fn.executable("find") == 1 and vim.fn.has("win32") == 0 then
    local cmd = { "find", ".", "-type", "d" }
    if not opts_in.hidden then
      vim.list_extend(cmd, { "-not", "-path", "*/.*" })
    end
    return cmd
  end
  return nil
end

M.telescope_get_dirs = function()
  local find_command = build_find_dir_cmd()
  if not find_command then
    vim.notify("dir-telescope: You need to install either fd, fdfind, or find", vim.log.levels.ERROR)
    return
  end

  local t = load_telescope()
  local previewer = opts_in.show_preview and t.conf.file_previewer(opts_in) or nil

  vim.fn.jobstart(find_command, {
    stdout_buffered = true,
    on_stdout = function(_, data)
      if not data then
        vim.notify("No directories found", vim.log.levels.ERROR)
        return
      end
      local results = vim.tbl_filter(function(line)
        return line ~= ""
      end, data)
      if #results == 0 then
        vim.notify("No directories found", vim.log.levels.WARN)
        return
      end

      t.pickers
        .new(opts_in, {
          prompt_title = "Select a Directory",
          finder = t.finders.new_table({
            results = results,
            entry_maker = t.make_entry.gen_from_file(opts_in),
          }),
          previewer = previewer,
          sorter = t.conf.file_sorter(opts_in),
          attach_mappings = function(prompt_bufnr)
            t.action_set.select:replace(function()
              local current_picker = t.action_state.get_current_picker(prompt_bufnr)
              local selection = t.action_state.get_selected_entry()
              t.actions._close(prompt_bufnr, current_picker.initial_mode == "insert")
              if not selection or not selection.value then
                return
              end
              local full = vim.fn.getcwd() .. "/" .. selection.value
              vim.g.base_search_dir = full
              M.save_unique_string(full)
              notify_dir(full)
            end)
            return true
          end,
        })
        :find()
    end,
  })
end

M.get_dirs = function()
  local tool = vim.g.lazyvim_picker
  if tool == "fzf" then
    M.fzf_get_dirs()
  else
    M.telescope_get_dirs()
  end
end

M.dir_history = function(opts)
  opts = opts or {}
  local cache = type(vim.g.dir_cache) == "table" and vim.g.dir_cache or {}
  if #cache == 0 then
    M.load_dir()
    cache = vim.g.dir_cache or {}
  end

  local dirlist = {}
  for _, line in ipairs(cache) do
    table.insert(dirlist, 1, line)
  end

  local t = load_telescope()
  t.pickers
    .new(opts, {
      prompt_title = "Folder History",
      finder = t.finders.new_table(dirlist),
      sorter = t.conf.generic_sorter(opts),
      attach_mappings = function(prompt_bufnr)
        t.actions.select_default:replace(function()
          local selection = t.action_state.get_selected_entry()
          t.actions.close(prompt_bufnr)
          local chosen = (selection and selection.value ~= "" and selection.value) or vim.fn.getcwd()
          vim.g.base_search_dir = chosen
          M.save_unique_string(chosen)
          notify_dir(chosen)
        end)
        return true
      end,
    })
    :find()
end

local function step_history(delta)
  local cache = type(vim.g.dir_cache) == "table" and vim.g.dir_cache or {}
  if #cache == 0 then
    M.load_dir()
    cache = vim.g.dir_cache or {}
  end
  if #cache == 0 then
    notify_dir(nil)
    return nil
  end

  local pt = (vim.g.dir_stack_pt or #cache) + delta
  pt = math.max(1, math.min(#cache, pt))
  vim.g.dir_stack_pt = pt
  vim.g.base_search_dir = cache[pt]
  notify_dir(vim.g.base_search_dir)
  return vim.g.base_search_dir
end

M.move_prev = function()
  return step_history(-1)
end

M.move_next = function()
  return step_history(1)
end

return M
