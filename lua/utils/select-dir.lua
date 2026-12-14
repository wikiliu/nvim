local M = {}

local uv = vim.uv or vim.loop
local project_root = uv.cwd() or vim.fn.getcwd()
local CACHE_FILE = vim.fn.expand("~/.cache/dir_search_history_vim.json")

local function get_snacks()
  local ok, snacks = pcall(require, "snacks")
  if ok and snacks and snacks.picker then
    return snacks
  end
  return nil
end

local function get_root_dir()
  local ok, util = pcall(require, "lazyvim.util")
  if ok and util.root then
    return util.root()
  end
  return project_root
end

---Convert an absolute path to a display path relative to the project root or home directory.
---@param path string|nil
---@return string|nil
function M.to_relative_path(path)
  if not path then
    return path
  end
  local root = get_root_dir()
  if root and root ~= "" and path:sub(1, #root) == root then
    local rel = path:sub(#root + 1):gsub("^/", "")
    return rel == "" and "." or rel
  end
  local home = vim.fn.expand("~")
  if path:sub(1, #home) == home then
    return "~" .. path:sub(#home + 1)
  end
  return path
end

---Return the active base search directory, loading from cache if not yet initialized.
---@return string
function M.get_base_dir()
  local base = vim.g.base_search_dir
  if base == nil or base == "" then
    base = M.load_dir()
  end
  return base
end

local function ensure_dir_cache()
  if type(vim.g.dir_cache) ~= "table" or #vim.g.dir_cache == 0 then
    M.load_dir()
  end
  return vim.g.dir_cache
end

---Push a directory onto the per-project LRU stack (max 20 entries).
---@param str string
function M.save_unique_string(str)
  if not str or str == "" then
    return
  end
  local cache = ensure_dir_cache()
  local updated = {}
  for _, v in ipairs(cache) do
    if v ~= str then
      table.insert(updated, v)
    end
  end
  table.insert(updated, str)
  if #updated > 20 then
    table.remove(updated, 1)
  end
  vim.g.dir_cache = updated
  vim.g.dir_stack_pt = #updated
end

---Atomically write `content` to `path` via a PID-scoped temporary file.
---@param path string
---@param content string
---@return boolean
function M.write_file(path, content)
  local temp_path = string.format("%s.tmp.%d", path, uv.os_getpid())
  local fd, open_err = uv.fs_open(temp_path, "w", 438)
  if not fd then
    vim.notify("Could not open directory-history cache: " .. open_err, vim.log.levels.WARN)
    return false
  end

  local bytes_written, write_err = uv.fs_write(fd, content, 0)
  local _, close_err = uv.fs_close(fd)
  if bytes_written ~= #content or close_err then
    uv.fs_unlink(temp_path)
    vim.notify("Could not write directory-history cache: " .. (write_err or close_err), vim.log.levels.WARN)
    return false
  end

  local renamed, rename_err = uv.fs_rename(temp_path, path)
  if not renamed then
    uv.fs_unlink(temp_path)
    vim.notify("Could not replace directory-history cache: " .. rename_err, vim.log.levels.WARN)
    return false
  end
  return true
end

local function load_history(cache_file)
  local f = io.open(cache_file, "r")
  if not f then
    return {}
  end

  local json_data = f:read("*a")
  f:close()
  if json_data == "" then
    return {}
  end

  local ok, data = pcall(vim.json.decode, json_data)
  if ok and type(data) == "table" then
    return data
  end

  vim.notify("Directory-history cache is invalid; it will be rebuilt.", vim.log.levels.WARN)
  return {}
end

local function ensure_cache_directory_exists()
  local cache_dir = vim.fs.dirname(CACHE_FILE)
  if vim.fn.isdirectory(cache_dir) == 0 then
    vim.fn.mkdir(cache_dir, "p")
  end
  if not uv.fs_stat(CACHE_FILE) then
    M.write_file(CACHE_FILE, "")
  end
end

---Persist the current project's directory history to `~/.cache/dir_search_history_vim.json`.
function M.save_dir()
  if type(vim.g.dir_cache) ~= "table" or #vim.g.dir_cache == 0 then
    return
  end
  ensure_cache_directory_exists()
  local root_dir = get_root_dir()
  local existing_data = {}

  for _, entry in ipairs(load_history(CACHE_FILE)) do
    if entry.root_dir ~= root_dir then
      table.insert(existing_data, entry)
    end
  end

  table.insert(existing_data, { root_dir = root_dir, dir_cache = vim.g.dir_cache })
  M.write_file(CACHE_FILE, vim.json.encode(existing_data))
end

---Load the current project's directory history and return the active base search directory.
---@return string
function M.load_dir()
  ensure_cache_directory_exists()
  local root_dir = get_root_dir()
  local loaded = {}
  for _, entry in ipairs(load_history(CACHE_FILE)) do
    if entry.root_dir == root_dir and type(entry.dir_cache) == "table" then
      loaded = entry.dir_cache
      break
    end
  end
  if #loaded == 0 then
    loaded = { root_dir }
  end
  vim.g.dir_cache = loaded
  vim.g.dir_stack_pt = #loaded
  return loaded[#loaded]
end

local function pick_dir_list(items, on_select, title)
  title = title or "Select a Directory"
  local snacks = get_snacks()
  if snacks then
    local picker_items = {}
    for _, item in ipairs(items) do
      table.insert(picker_items, { text = item })
    end

    snacks.picker.pick({
      title = title,
      items = picker_items,
      format = "text",
      win = { preview = { enable = false } },
      confirm = function(picker, item)
        picker:close()
        local dir = item and item.text
        if dir and dir ~= "" then
          on_select(dir)
        end
      end,
    })
    return
  end

  vim.ui.select(items, { prompt = title }, function(choice)
    if choice then
      on_select(choice)
    end
  end)
end

local function set_base_search_dir(target)
  vim.g.base_search_dir = target
  M.save_unique_string(target)
  vim.notify(M.to_relative_path(target), vim.log.levels.INFO, { title = "Base Search Dir" })
end

---Select a search directory using `fzf-lua`.
function M.fzf_get_dirs()
  local ok, fzf = pcall(require, "fzf-lua")
  if not ok or not fzf then
    vim.notify("fzf-lua is not installed.", vim.log.levels.ERROR)
    return
  end

  fzf.files({
    prompt = "Select a Directory: ",
    fzf_opts = { ["--ansi"] = "" },
    actions = {
      ["default"] = function(selected)
        if selected and #selected > 0 then
          set_base_search_dir(selected[1])
        end
      end,
    },
  })
end

local function build_find_dir_argv()
  if vim.fn.executable("fd") == 1 then
    return { "fd", "--type", "d", "--color", "never", "--hidden" }
  elseif vim.fn.executable("fdfind") == 1 then
    return { "fdfind", "--type", "d", "--color", "never", "--hidden" }
  elseif vim.fn.executable("find") == 1 and vim.fn.has("win32") == 0 then
    return { "find", ".", "-type", "d" }
  end
  return nil
end

---Asynchronously list project subdirectories and open a Snacks picker to choose the base search directory.
function M.snacks_get_dirs()
  local cmd = build_find_dir_argv()
  if not cmd then
    vim.notify("dir-picker: You need to install either find or fd/fdfind", vim.log.levels.ERROR)
    return
  end

  local root = uv.cwd() or vim.fn.getcwd()
  vim.system(
    cmd,
    { cwd = root, text = true },
    vim.schedule_wrap(function(res)
      if res.code ~= 0 or not res.stdout or res.stdout == "" then
        vim.notify("No directories found", vim.log.levels.ERROR)
        return
      end

      local items = vim.split(res.stdout, "\n", { trimempty = true })
      if #items == 0 then
        vim.notify("No directories found", vim.log.levels.ERROR)
        return
      end

      pick_dir_list(items, function(dir)
        local target = (dir:sub(1, 1) == "/") and dir or vim.fs.joinpath(root, dir)
        set_base_search_dir(target)
      end, "Select a Directory")
    end)
  )
end

---Open the configured directory picker (`fzf-lua` or `snacks`).
function M.get_dirs()
  if vim.g.lazyvim_picker == "fzf" then
    M.fzf_get_dirs()
  else
    M.snacks_get_dirs()
  end
end

---Open a picker over previously visited base search directories for the current project.
function M.dir_history()
  local cache = ensure_dir_cache()
  if #cache == 0 then
    return
  end

  local picker_items = {}
  for i = #cache, 1, -1 do
    local abs_path = cache[i]
    table.insert(picker_items, { text = M.to_relative_path(abs_path), abs_path = abs_path })
  end

  local snacks = get_snacks()
  if snacks then
    snacks.picker.pick({
      title = "folder_history",
      items = picker_items,
      format = "text",
      win = { preview = { enable = false } },
      confirm = function(picker, item)
        picker:close()
        local abs_path = item and item.abs_path
        if abs_path and abs_path ~= "" then
          set_base_search_dir(abs_path)
        end
      end,
    })
    return
  end

  vim.ui.select(picker_items, {
    prompt = "folder_history",
    format_item = function(item)
      return item.text
    end,
  }, function(choice)
    if choice and choice.abs_path then
      set_base_search_dir(choice.abs_path)
    end
  end)
end

local function step_history(delta)
  local cache = ensure_dir_cache()
  if #cache == 0 then
    return nil
  end
  local pt = vim.g.dir_stack_pt or #cache
  pt = math.max(1, math.min(#cache, pt + delta))
  vim.g.dir_stack_pt = pt
  local target = cache[pt]
  vim.g.base_search_dir = target
  vim.notify(M.to_relative_path(target), vim.log.levels.INFO, { title = "Base Search Dir" })
  return target
end

---Move backward in the search directory history stack.
---@return string|nil
function M.move_prev()
  return step_history(-1)
end

---Move forward in the search directory history stack.
---@return string|nil
function M.move_next()
  return step_history(1)
end

return M
