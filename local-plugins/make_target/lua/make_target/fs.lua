local M = {}

local uv = vim.uv or vim.loop

---Join path segments using vim.fs.joinpath.
---@param ... string
---@return string
function M.join(...)
  return vim.fs.joinpath(...)
end

---Check whether a path exists on disk.
---@param p string|nil
---@return boolean
function M.exists(p)
  return type(p) == "string" and p ~= "" and uv.fs_stat(p) ~= nil
end

---Check whether a path exists and is a directory.
---@param p string|nil
---@return boolean
function M.is_dir(p)
  if type(p) ~= "string" or p == "" then
    return false
  end
  local st = uv.fs_stat(p)
  return st ~= nil and st.type == "directory"
end

---Resolve a filesystem path to its canonical realpath, falling back to normalized absolute path.
---@param p string
---@return string
function M.realpath(p)
  if not p or p == "" then
    return ""
  end
  local rp = uv.fs_realpath(p)
  if rp and rp ~= "" then
    return rp
  end
  return vim.fs.normalize(vim.fn.fnamemodify(p, ":p"))
end

---Check whether `dir` is inside `root` (exact match or subpath).
---@param dir string
---@param root string
---@return boolean
function M.is_subpath(dir, root)
  local abs_dir = M.realpath(dir):gsub("/+$", "")
  local abs_root = M.realpath(root):gsub("/+$", "")
  if abs_dir == "" or abs_root == "" then
    return false
  end
  return abs_dir == abs_root or abs_dir:sub(1, #abs_root + 1) == (abs_root .. "/")
end

---Find the git project root starting from `start` using `"outermost_git"` or `"nearest_git"`.
---@param start string|nil
---@param strategy string|nil
---@return string|nil
function M.find_project_root(start, strategy)
  local start_dir = start
  if not start_dir or start_dir == "" then
    start_dir = vim.fn.expand("%:p:h")
  end
  if not start_dir or start_dir == "" then
    start_dir = uv.cwd() or "."
  end

  local dir = M.realpath(start_dir)
  if not M.is_dir(dir) then
    dir = vim.fs.dirname(dir)
  end

  local last_git = nil
  local cur = dir
  while cur and cur ~= "" do
    local has_git = M.exists(M.join(cur, ".git"))
    if strategy == "nearest_git" then
      if has_git then
        return cur
      end
    elseif has_git then
      last_git = cur
    end
    local parent = vim.fs.dirname(cur)
    if not parent or parent == cur then
      break
    end
    cur = parent
  end

  if last_git then
    return last_git
  end

  local res = vim.system({ "git", "-C", start_dir, "rev-parse", "--show-toplevel" }, { text = true }):wait()
  if res.code == 0 and res.stdout then
    local top = vim.trim(res.stdout):match("^[^\r\n]+")
    if top and top ~= "" then
      return top
    end
  end
  return nil
end

---Deduplicate a list of paths after normalizing with `realpath`, preserving order.
---@param list string[]
---@return string[]
function M.dedupe_keep_order(list)
  local out, seen = {}, {}
  for _, p in ipairs(list or {}) do
    local np = M.realpath(p)
    if np ~= "" and not seen[np] then
      seen[np] = true
      table.insert(out, np)
    end
  end
  return out
end

---Scan directories under `root` up to `max_depth` and invoke `on_dir(path, name)`.
---@param root string
---@param max_depth integer
---@param on_dir fun(path: string, name: string)
local function scan_dirs(root, max_depth, on_dir)
  local function walk(dir, depth)
    if depth > max_depth then
      return
    end
    local handle = uv.fs_scandir(dir)
    if not handle then
      return
    end
    while true do
      local name, typ = uv.fs_scandir_next(handle)
      if not name then
        break
      end
      if name:sub(1, 1) ~= "." then
        local full = M.join(dir, name)
        if not typ then
          local st = uv.fs_stat(full)
          typ = st and st.type or nil
        end
        if typ == "directory" then
          on_dir(full, name)
          if depth < max_depth then
            walk(full, depth + 1)
          end
        end
      end
    end
  end
  walk(root, 1)
end

---Discover `build*` directories under `root`.
---@param root string
---@param opts table|nil
---@return string[]
function M.find_build_dirs(root, opts)
  opts = opts or {}
  local max_depth = opts.search_nested and (opts.search_depth or 2) or 1
  local results = {}
  scan_dirs(root, max_depth, function(path, name)
    if name:match("^build") then
      table.insert(results, path)
    end
  end)
  results = M.dedupe_keep_order(results)
  table.sort(results)
  return results
end

---Scan files recursively under `dir` up to `max_depth` (skipping hidden entries).
---@param dir string
---@param max_depth integer
---@param on_file fun(path: string, name: string)
function M.scan_files(dir, max_depth, on_file)
  local function walk(cur, depth)
    if depth > max_depth then
      return
    end
    local handle = uv.fs_scandir(cur)
    if not handle then
      return
    end
    while true do
      local name, typ = uv.fs_scandir_next(handle)
      if not name then
        break
      end
      if name:sub(1, 1) ~= "." then
        local full = M.join(cur, name)
        if not typ then
          local st = uv.fs_stat(full)
          typ = st and st.type or nil
        end
        if typ == "directory" then
          if depth < max_depth then
            walk(full, depth + 1)
          end
        elseif typ == "file" or typ == "link" then
          on_file(full, name)
        end
      end
    end
  end
  walk(dir, 1)
end

---Atomically write `content` to `path` via a PID-scoped temporary file and rename.
---@param path string
---@param content string
---@return boolean, string|nil
function M.atomic_write(path, content)
  local temp_path = string.format("%s.tmp.%d", path, uv.os_getpid())
  local fd, open_err = uv.fs_open(temp_path, "w", 420)
  if not fd then
    return false, open_err
  end
  local written, write_err = uv.fs_write(fd, content, 0)
  local _, close_err = uv.fs_close(fd)
  if written ~= #content or close_err then
    uv.fs_unlink(temp_path)
    return false, write_err or close_err or "short write"
  end
  local ok, rename_err = uv.fs_rename(temp_path, path)
  if not ok then
    uv.fs_unlink(temp_path)
    return false, rename_err
  end
  return true, nil
end

return M
