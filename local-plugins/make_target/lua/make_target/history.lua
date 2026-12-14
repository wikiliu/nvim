local config = require("make_target.config")
local util = require("make_target.util")

local M = {}

-- Cache keyed by realpath(root): { mtime = number|nil, data = table }
local cache = {}

local function default_history()
  return { build = {}, targets = {}, artifacts = {}, scp = nil }
end

local function ensure_vscode_dir(root)
  local vs = util.join(root, ".vscode")
  if not util.is_dir(vs) then
    vim.fn.mkdir(vs, "p")
  end
  return vs
end

function M.hist_path(root)
  return util.join(root, ".vscode", "make_target_history.json")
end

function M.exists(root)
  return util.exists(M.hist_path(root))
end

local function file_mtime(path)
  local st = util.stat(path)
  return st and st.mtime and st.mtime.sec or nil
end

function M.save(root)
  local cfg = config.get()
  if cfg.history and cfg.history.persist == false then
    return
  end
  local key = util.realpath(root)
  local entry = cache[key]
  if not entry then
    return
  end

  ensure_vscode_dir(root)
  local p = M.hist_path(root)
  local ok, encoded = pcall(vim.json.encode, entry.data)
  if not ok then
    return
  end
  local f = io.open(p, "w")
  if not f then
    return
  end
  f:write(encoded)
  f:close()
  entry.mtime = file_mtime(p)
end

function M.load(root)
  local key = util.realpath(root)
  local p = M.hist_path(root)
  local mtime = file_mtime(p)

  local cached = cache[key]
  if cached and cached.mtime == mtime then
    return cached.data
  end

  local f = io.open(p, "r")
  if not f then
    local data = default_history()
    cache[key] = { mtime = nil, data = data }
    return data
  end

  local content = f:read("*a")
  f:close()

  local ok, obj = pcall(vim.json.decode, content)
  if not ok or type(obj) ~= "table" then
    local data = default_history()
    cache[key] = { mtime = mtime, data = data }
    return data
  end

  obj.build = type(obj.build) == "table" and obj.build or {}
  obj.targets = type(obj.targets) == "table" and obj.targets or {}
  obj.artifacts = type(obj.artifacts) == "table" and obj.artifacts or {}

  -- Prune missing artifacts automatically
  local valid_artifacts = {}
  for _, item in ipairs(obj.artifacts) do
    if item.path and (util.exists(item.path) or util.exists(util.join(root, item.path))) then
      table.insert(valid_artifacts, item)
    end
  end

  local pruned = #valid_artifacts ~= #obj.artifacts
  obj.artifacts = valid_artifacts

  cache[key] = { mtime = mtime, data = obj }
  if pruned then
    M.save(root)
  end
  return obj
end

function M.touch_build_dir(root, dir)
  local H = M.load(root)
  local keep = (config.get().history and config.get().history.keep_builds) or 3
  local rp = util.realpath(dir)
  local arr = { { path = rp, ts = os.time() } }
  for _, it in ipairs(H.build or {}) do
    if it.path and util.realpath(it.path) ~= rp then
      table.insert(arr, it)
    end
  end
  while #arr > keep do
    table.remove(arr)
  end
  H.build = arr
  M.save(root)
end

function M.recent_build_dirs(root)
  local H = M.load(root)
  local arr = vim.deepcopy(H.build or {})
  table.sort(arr, function(a, b)
    return (a.ts or 0) > (b.ts or 0)
  end)
  local out = {}
  local keep = (config.get().history and config.get().history.keep_builds) or 3
  for i, it in ipairs(arr) do
    if i > keep then
      break
    end
    if it.path then
      table.insert(out, util.realpath(it.path))
    end
  end
  return out
end

function M.touch_target(root, build_dir, target)
  local H = M.load(root)
  local keep = (config.get().history and config.get().history.keep_targets) or 3
  H.targets = H.targets or {}
  local bkey = util.realpath(build_dir)
  local arr = { { name = target, ts = os.time() } }
  for _, it in ipairs(H.targets[bkey] or {}) do
    if it.name ~= target then
      table.insert(arr, it)
    end
  end
  while #arr > keep do
    table.remove(arr)
  end
  H.targets[bkey] = arr
  M.save(root)
end

function M.recent_targets(root, build_dir)
  local H = M.load(root)
  local bkey = util.realpath(build_dir)
  local arr = vim.deepcopy((H.targets or {})[bkey] or {})
  table.sort(arr, function(a, b)
    return (a.ts or 0) > (b.ts or 0)
  end)
  local out = {}
  local keep = (config.get().history and config.get().history.keep_targets) or 3
  for i, it in ipairs(arr) do
    if i > keep then
      break
    end
    table.insert(out, it.name)
  end
  return out
end

function M.touch_artifact(root, relfile, keep)
  local H = M.load(root)
  keep = keep or (config.get_scp().keep_artifacts or 5)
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
  M.save(root)
end

function M.recent_artifacts(root, keep)
  local H = M.load(root)
  keep = keep or (config.get_scp().keep_artifacts or 5)
  local arr = vim.deepcopy(H.artifacts or {})
  table.sort(arr, function(a, b)
    return (a.ts or 0) > (b.ts or 0)
  end)
  local out = {}
  for i, it in ipairs(arr) do
    if i > keep then
      break
    end
    table.insert(out, it.path)
  end
  return out
end

function M.get_last_scp(root)
  local H = M.load(root)
  if type(H.scp) == "table" and #H.scp > 0 then
    return H.scp[#H.scp]
  end
  return nil
end

function M.set_scp(root, entry)
  local H = M.load(root)
  H.scp = { vim.tbl_extend("force", { ts = os.time() }, entry) }
  M.save(root)
end

return M
