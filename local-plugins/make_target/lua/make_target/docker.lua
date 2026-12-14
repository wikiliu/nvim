local M = {}

local uv = vim.uv or vim.loop
local config = require("make_target.config")
local terminal = require("make_target.terminal")

local CONTAINER_TTL_SEC = 5
local container_cache = { name = nil, ok = nil, ts = 0 }
local mounts_cache = { name = nil, mounts = nil }

local function reset_caches_if_needed(cname)
  if container_cache.name ~= cname then
    container_cache = { name = cname, ok = nil, ts = 0 }
  end
  if mounts_cache.name ~= cname then
    mounts_cache = { name = cname, mounts = nil }
  end
end

---Invalidate cached container status and mount mappings.
function M.invalidate_cache()
  container_cache = { name = nil, ok = nil, ts = 0 }
  mounts_cache = { name = nil, mounts = nil }
end

---Check asynchronously whether the configured Docker container is running.
---@param cb fun(running: boolean, err: string|nil)
function M.check_container_async(cb)
  local cfg = config.get()
  if not cfg.run_in_docker then
    return cb(true, nil)
  end
  local cname = cfg.container_name
  reset_caches_if_needed(cname)

  local now = os.time()
  if container_cache.ok == true and (now - container_cache.ts) < CONTAINER_TTL_SEC then
    return cb(true, nil)
  end

  if vim.fn.executable("docker") == 0 then
    return cb(false, "[make_target] docker not available")
  end

  vim.system(
    { "docker", "inspect", "-f", "{{.State.Running}}", cname },
    { text = true },
    vim.schedule_wrap(function(res)
      local running = (res.code == 0 and vim.trim(res.stdout or "") == "true")
      container_cache = { name = cname, ok = running, ts = os.time() }
      if running then
        cb(true, nil)
      else
        cb(false, string.format("[make_target] container '%s' not running", tostring(cname)))
      end
    end)
  )
end

---Ensure the configured Docker container is running (with short-TTL cache).
---@return boolean
function M.ensure_container()
  local cfg = config.get()
  if not cfg.run_in_docker then
    return true
  end
  local cname = cfg.container_name
  reset_caches_if_needed(cname)

  local now = os.time()
  if container_cache.ok == true and (now - container_cache.ts) < CONTAINER_TTL_SEC then
    return true
  end

  if vim.fn.executable("docker") == 0 then
    vim.notify("[make_target] docker not available", vim.log.levels.ERROR)
    return false
  end

  local res = vim.system({ "docker", "inspect", "-f", "{{.State.Running}}", cname }, { text = true }):wait()
  local running = (res.code == 0 and vim.trim(res.stdout or "") == "true")
  container_cache = { name = cname, ok = running, ts = os.time() }
  if not running then
    vim.notify(string.format("[make_target] container '%s' not running", tostring(cname)), vim.log.levels.ERROR)
    return false
  end
  return true
end

---Load and cache Docker bind mounts for the configured container, longest Source first.
---@return table[]
function M.load_mounts()
  local cfg = config.get()
  if not cfg.run_in_docker then
    return {}
  end
  local cname = cfg.container_name
  reset_caches_if_needed(cname)

  if mounts_cache.mounts ~= nil then
    return mounts_cache.mounts
  end

  local res = vim.system({ "docker", "inspect", "-f", "{{json .Mounts}}", cname }, { text = true }):wait()
  if res.code ~= 0 or not res.stdout or vim.trim(res.stdout) == "" then
    mounts_cache = { name = cname, mounts = {} }
    return mounts_cache.mounts
  end

  local ok, mounts = pcall(vim.json.decode, vim.trim(res.stdout))
  if not ok or type(mounts) ~= "table" then
    mounts_cache = { name = cname, mounts = {} }
    return mounts_cache.mounts
  end

  table.sort(mounts, function(a, b)
    return #(a.Source or "") > #(b.Source or "")
  end)
  mounts_cache = { name = cname, mounts = mounts }
  return mounts_cache.mounts
end

---Map a host path to its corresponding container path.
---@param host_path string
---@return string
function M.container_path(host_path)
  local cfg = config.get()
  if type(cfg.host_to_container_path) == "function" then
    local ok, mapped = pcall(cfg.host_to_container_path, host_path)
    if ok and mapped and mapped ~= "" then
      return mapped
    end
  end

  for _, m in ipairs(M.load_mounts()) do
    local src = m.Source or ""
    local dst = m.Destination or ""
    if src ~= "" and dst ~= "" and host_path:sub(1, #src) == src then
      local sub = host_path:sub(#src + 1)
      if sub == "" then
        return dst
      end
      if dst:sub(-1) == "/" then
        return dst .. sub:gsub("^/", "")
      end
      return dst .. sub
    end
  end
  return host_path
end

---Build a shell command string wrapped in `docker exec` when `run_in_docker` is enabled.
---@param workdir string
---@param shell_cmd string
---@return string
function M.build_shell_cmd(workdir, shell_cmd)
  local cfg = config.get()
  if not cfg.run_in_docker then
    return shell_cmd
  end
  local in_container = M.container_path(workdir)
  local shell = cfg.container_shell or "bash"
  return string.format("docker exec -it -w %q %s %s -lc %q", in_container, cfg.container_name, shell, shell_cmd)
end

---Build an argv list wrapped in `docker exec -i` when `run_in_docker` is enabled.
---@param workdir string
---@param argv string[]
---@return string[]
function M.build_exec_argv(workdir, argv)
  local cfg = config.get()
  if not cfg.run_in_docker then
    return argv
  end
  local out = { "docker", "exec", "-i", "-w", M.container_path(workdir), cfg.container_name }
  vim.list_extend(out, argv)
  return out
end

---Open an interactive shell inside `build_dir` (in container if `run_in_docker` is true).
---@param build_dir string
function M.open_shell(build_dir)
  if not M.ensure_container() then
    return
  end
  local cfg = config.get()
  local cmd
  if cfg.run_in_docker then
    cmd = string.format(
      "docker exec -it -w %q %s %s",
      M.container_path(build_dir),
      cfg.container_name,
      cfg.container_shell or "bash"
    )
  else
    cmd = vim.o.shell
  end
  terminal.open(cmd, build_dir, { title = terminal.default_title() })
end

---Ensure the Docker daemon is running, or launch lazydocker if available.
---@return boolean
function M.ensure_docker_or_lazydocker()
  local cfg = config.get()
  if not cfg.run_in_docker then
    return true
  end

  if vim.fn.executable("docker") == 1 then
    local res = vim.system({ "docker", "info", "--format", "{{.ServerVersion}}" }, { text = true }):wait()
    if res.code == 0 and res.stdout and vim.trim(res.stdout) ~= "" then
      return true
    end
  end

  if vim.fn.executable("lazydocker") == 1 then
    vim.notify("[make_target] Docker not running; opened lazydocker, please start Docker manually", vim.log.levels.WARN)
    terminal.open_float("lazydocker", uv.cwd() or vim.fn.expand("~"), { title = "lazydocker" })
  else
    vim.notify(
      "[make_target] Docker not running and lazydocker not detected; please install lazydocker (https://github.com/jesseduffield/lazydocker)",
      vim.log.levels.ERROR
    )
  end
  return false
end

---Open lazydocker in a floating terminal and asynchronously warn if Docker daemon is down.
function M.lazydocker_quick()
  if vim.fn.executable("lazydocker") == 0 then
    return vim.notify("[make_target] lazydocker not detected; please install it first", vim.log.levels.ERROR)
  end

  terminal.open_float("lazydocker", uv.cwd() or vim.fn.expand("~"), { title = "lazydocker" })

  if vim.fn.executable("docker") == 1 then
    vim.system(
      { "docker", "info", "--format", "{{.ServerVersion}}" },
      { text = true },
      vim.schedule_wrap(function(res)
        if res.code ~= 0 or not res.stdout or vim.trim(res.stdout) == "" then
          vim.notify("[make_target] Reminder: Docker daemon does not appear to be running", vim.log.levels.WARN)
        end
      end)
    )
  end
end

return M
