local M = {}

local uv = vim.uv or vim.loop
local config = require("make_target.config")
local fs = require("make_target.fs")

local cache = {} -- key: root -> { mtime_sec, mtime_nsec, data }

local function mtime_matches(st, entry)
  if not st or not entry then
    return false
  end
  local mt = st.mtime or {}
  return mt.sec == entry.mtime_sec and mt.nsec == entry.mtime_nsec
end

local function empty_history()
  return { build = {}, targets = {}, artifacts = {} }
end

---Return the history JSON file path for `root` without creating `.vscode/`.
---@param root string
---@return string
function M.path(root)
  return fs.join(root, ".vscode", "make_target_history.json")
end

---Check whether the project history file exists on disk.
---@param root string
---@return boolean
function M.exists(root)
  return fs.exists(M.path(root))
end

---Save `data` to `<root>/.vscode/make_target_history.json` atomically.
---@param root string
---@param data table
function M.save(root, data)
  local cfg = config.get()
  if cfg.history and cfg.history.persist == false then
    cache[root] = { mtime_sec = nil, mtime_nsec = nil, data = data }
    return
  end

  local vscode_dir = fs.join(root, ".vscode")
  if not fs.is_dir(vscode_dir) then
    vim.fn.mkdir(vscode_dir, "p")
  end

  local ok, encoded = pcall(vim.json.encode, data)
  if not ok or not encoded then
    return
  end

  local p = M.path(root)
  if fs.atomic_write(p, encoded) then
    local st = uv.fs_stat(p)
    local mt = st and st.mtime or {}
    cache[root] = {
      mtime_sec = mt.sec,
      mtime_nsec = mt.nsec,
      data = data,
    }
  end
end

---Load project history from cache or disk, reloading if file mtime changed.
---Preserves `data.scp` (`nil` vs `{}` distinction) while ensuring `build`, `targets`, and `artifacts` tables exist.
---@param root string
---@return table
function M.load(root)
  local p = M.path(root)
  local st = uv.fs_stat(p)
  if not st then
    if not cache[root] then
      cache[root] = { mtime_sec = nil, mtime_nsec = nil, data = empty_history() }
    end
    return cache[root].data
  end

  if cache[root] and mtime_matches(st, cache[root]) then
    return cache[root].data
  end

  local f = io.open(p, "r")
  if not f then
    cache[root] = { mtime_sec = nil, mtime_nsec = nil, data = empty_history() }
    return cache[root].data
  end
  local raw = f:read("*a")
  f:close()

  local ok, obj = pcall(vim.json.decode, raw)
  if not ok or type(obj) ~= "table" then
    local data = empty_history()
    local mt = st.mtime or {}
    cache[root] = { mtime_sec = mt.sec, mtime_nsec = mt.nsec, data = data }
    return data
  end

  obj.build = type(obj.build) == "table" and obj.build or {}
  obj.targets = type(obj.targets) == "table" and obj.targets or {}
  obj.artifacts = type(obj.artifacts) == "table" and obj.artifacts or {}

  -- Prune missing artifact entries silently
  local valid_artifacts = {}
  for _, item in ipairs(obj.artifacts) do
    local ap = type(item) == "table" and item.path or nil
    if ap and (fs.exists(ap) or fs.exists(fs.join(root, ap))) then
      table.insert(valid_artifacts, item)
    end
  end

  local pruned = (#valid_artifacts ~= #obj.artifacts)
  obj.artifacts = valid_artifacts

  local mt = st.mtime or {}
  cache[root] = { mtime_sec = mt.sec, mtime_nsec = mt.nsec, data = obj }
  if pruned then
    M.save(root, obj)
  end

  return obj
end

---Record a build directory in the project's LRU history.
---@param root string
---@param dir string
function M.touch_build_dir(root, dir)
  if not dir or dir == "" or dir == "[New build dir]" then
    return
  end
  local H = M.load(root)
  local cfg = config.get()
  local keep = (cfg.history and cfg.history.keep_builds) or 3
  local rp = fs.realpath(dir)
  local arr = { { path = rp, ts = os.time() } }
  for _, it in ipairs(H.build or {}) do
    if it.path and fs.realpath(it.path) ~= rp then
      table.insert(arr, it)
    end
  end
  while #arr > keep do
    table.remove(arr)
  end
  H.build = arr
  M.save(root, H)
end

---Return recent build directories ordered from most recent to oldest.
---@param root string
---@return string[]
function M.recent_build_dirs(root)
  local H = M.load(root)
  local cfg = config.get()
  local keep = (cfg.history and cfg.history.keep_builds) or 3
  local arr = vim.deepcopy(H.build or {})
  table.sort(arr, function(a, b)
    return (a.ts or 0) > (b.ts or 0)
  end)
  local out = {}
  for i, it in ipairs(arr) do
    if i > keep then
      break
    end
    local p = it.path and fs.realpath(it.path) or ""
    if p ~= "" and not p:find("%[New build dir%]") then
      table.insert(out, p)
    end
  end
  return out
end

---Record a built target in the project's LRU history for `build_dir`.
---@param root string|nil
---@param build_dir string
---@param target string
function M.touch_target(root, build_dir, target)
  if not root or not target or target == "" then
    return
  end
  local H = M.load(root)
  local cfg = config.get()
  local keep = (cfg.history and cfg.history.keep_targets) or 3
  local key = fs.realpath(build_dir)
  local prev = (H.targets or {})[key] or {}
  local arr = { { name = target, ts = os.time() } }
  for _, it in ipairs(prev) do
    if it.name ~= target then
      table.insert(arr, it)
    end
  end
  while #arr > keep do
    table.remove(arr)
  end
  H.targets = H.targets or {}
  H.targets[key] = arr
  M.save(root, H)
end

---Return recent targets for `build_dir` ordered from most recent to oldest.
---@param root string|nil
---@param build_dir string
---@return string[]
function M.recent_targets(root, build_dir)
  if not root then
    return {}
  end
  local H = M.load(root)
  local cfg = config.get()
  local keep = (cfg.history and cfg.history.keep_targets) or 3
  local key = fs.realpath(build_dir)
  local arr = vim.deepcopy((H.targets or {})[key] or {})
  table.sort(arr, function(a, b)
    return (a.ts or 0) > (b.ts or 0)
  end)
  local out = {}
  for i, it in ipairs(arr) do
    if i > keep then
      break
    end
    if it.name and it.name ~= "" and not it.name:find("%[New build dir%]") then
      table.insert(out, it.name)
    end
  end
  return out
end

---Record an SCP artifact path in the project's LRU history.
---@param root string
---@param relfile string
function M.touch_artifact(root, relfile)
  local H = M.load(root)
  local cfg = config.get()
  local keep = (cfg.scp and cfg.scp.keep_artifacts) or 5
  local arr = { { path = relfile, ts = os.time() } }
  for _, it in ipairs(H.artifacts or {}) do
    if it.path ~= relfile then
      table.insert(arr, it)
    end
  end
  while #arr > keep do
    table.remove(arr)
  end
  H.artifacts = arr
  M.save(root, H)
end

---Return recent SCP artifact paths ordered from most recent to oldest.
---@param root string
---@return string[]
function M.recent_artifacts(root)
  local H = M.load(root)
  local cfg = config.get()
  local keep = (cfg.scp and cfg.scp.keep_artifacts) or 5
  local arr = vim.deepcopy(H.artifacts or {})
  table.sort(arr, function(a, b)
    return (a.ts or 0) > (b.ts or 0)
  end)
  local out = {}
  for i, it in ipairs(arr) do
    if i > keep then
      break
    end
    if it.path and it.path ~= "" then
      table.insert(out, it.path)
    end
  end
  return out
end

---Return the most recently saved SCP entry for `root`, or nil.
---@param root string
---@return table|nil
function M.get_last_scp(root)
  if not M.exists(root) then
    return nil
  end
  local H = M.load(root)
  if H.scp and #H.scp > 0 then
    return H.scp[#H.scp]
  end
  return nil
end

---Persist an SCP configuration entry for `root`.
---@param root string
---@param entry table
function M.set_scp(root, entry)
  local H = M.load(root)
  H.scp = { vim.tbl_extend("force", { ts = os.time() }, entry) }
  M.save(root, H)
end

return M
