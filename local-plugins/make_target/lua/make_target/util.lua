local M = {}

local uv = vim.uv or vim.loop

function M.join(...)
  return vim.fs.joinpath(...)
end

function M.stat(path)
  if not path or path == "" then
    return nil
  end
  return uv.fs_stat(path)
end

function M.exists(path)
  return M.stat(path) ~= nil
end

function M.is_dir(path)
  local st = M.stat(path)
  return st ~= nil and st.type == "directory"
end

function M.realpath(path)
  if not path or path == "" then
    return ""
  end
  local rp = uv.fs_realpath(path)
  if rp and rp ~= "" then
    return rp
  end
  return vim.fs.normalize(vim.fn.fnamemodify(path, ":p")):gsub("/$", "")
end

function M.current_start_dir()
  local buf_dir = vim.fn.expand("%:p:h")
  if buf_dir and buf_dir ~= "" and M.is_dir(buf_dir) then
    return buf_dir
  end
  return uv.cwd() or vim.fn.getcwd()
end

local function has_git(dir)
  return M.exists(M.join(dir, ".git"))
end

--- Find project root using strategy: "outermost_git" (default) or "nearest_git".
function M.find_project_root(start, strategy)
  local start_dir = (start and start ~= "") and start or M.current_start_dir()
  local dir = M.realpath(start_dir)

  if strategy == "nearest_git" then
    local d = dir
    while d and d ~= "" do
      local p = vim.fs.dirname(d)
      if has_git(d) and (p == d or not has_git(p)) then
        return d
      end
      if p == d then
        break
      end
      d = p
    end
  else
    local last_git = nil
    local d = dir
    while d and d ~= "" do
      if has_git(d) then
        last_git = d
      end
      local p = vim.fs.dirname(d)
      if p == d then
        break
      end
      d = p
    end
    if last_git then
      return last_git
    end
  end

  local res = vim.system({ "git", "-C", start_dir, "rev-parse", "--show-toplevel" }, { text = true }):wait()
  if res.code == 0 and res.stdout then
    local top = vim.trim(res.stdout)
    if top ~= "" then
      return top
    end
  end
  return nil
end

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

function M.reorder_with_recent(list, recents)
  if not recents or #recents == 0 then
    return list
  end
  local set, out = {}, {}
  for _, v in ipairs(list) do
    set[v] = true
  end
  for _, r in ipairs(recents) do
    if set[r] then
      table.insert(out, r)
      set[r] = nil
    end
  end
  for _, v in ipairs(list) do
    if set[v] then
      table.insert(out, v)
    end
  end
  return out
end

local function scan_build_dirs_rec(dir, depth, max_depth, out)
  if depth > max_depth then
    return
  end
  local handle = uv.fs_scandir(dir)
  if not handle then
    return
  end
  while true do
    local name, ftype = uv.fs_scandir_next(handle)
    if not name then
      break
    end
    if name:sub(1, 1) ~= "." then
      local full = M.join(dir, name)
      if ftype == nil then
        local st = uv.fs_stat(full)
        ftype = st and st.type or nil
      end
      if ftype == "directory" then
        if name:match("^build") then
          table.insert(out, full)
        elseif depth < max_depth then
          scan_build_dirs_rec(full, depth + 1, max_depth, out)
        end
      end
    end
  end
end

function M.find_build_dirs(root, opts)
  opts = opts or {}
  local max_depth = opts.search_nested and (opts.search_depth or 2) or 1
  local results = {}
  scan_build_dirs_rec(root, 1, max_depth, results)
  results = M.dedupe_keep_order(results)
  table.sort(results)
  return results
end

function M.ensure_dir(dir)
  if M.is_dir(dir) then
    return true
  end
  local answer = vim.fn.input(string.format("Directory does not exist: %s. Create? [y/N]: ", dir))
  if answer == "y" or answer == "Y" then
    vim.fn.mkdir(dir, "p")
    return true
  end
  return false
end

return M
