local config = require("make_target.config")
local terminal = require("make_target.terminal")

local M = {}

local uv = vim.uv or vim.loop
local CHECK_TTL_MS = 5000

local state = {
  container_ok_at = 0,
  container_name = nil,
  mounts_cache = nil,
  mounts_container = nil,
}

function M.invalidate_cache()
  state.container_ok_at = 0
  state.container_name = nil
  state.mounts_cache = nil
  state.mounts_container = nil
end

function M.is_daemon_up()
  if vim.fn.executable("docker") == 0 then
    return false
  end
  local res = vim.system({ "docker", "info", "--format", "{{.ServerVersion}}" }, { text = true }):wait()
  return res.code == 0 and res.stdout ~= nil and vim.trim(res.stdout) ~= ""
end

function M.ensure_daemon_or_lazydocker()
  local cfg = config.get()
  if not cfg.run_in_docker then
    return true
  end

  local now = uv.now()
  if state.container_name == cfg.container_name and (now - state.container_ok_at) < CHECK_TTL_MS then
    return true
  end

  if M.is_daemon_up() then
    return true
  end

  if vim.fn.executable("lazydocker") == 1 then
    vim.notify(
      "[make_target] Docker not running; opened lazydocker — please start Docker manually",
      vim.log.levels.WARN
    )
    terminal.open("lazydocker", uv.cwd() or "~", {
      title = "lazydocker",
      provider = "toggleterm",
      float = { width = 0.98, height = 0.96, row = 0.02 },
    })
  else
    vim.notify(
      "[make_target] Docker not running and lazydocker not found (https://github.com/jesseduffield/lazydocker)",
      vim.log.levels.ERROR
    )
  end
  return false
end

function M.ensure_container()
  local cfg = config.get()
  if not cfg.run_in_docker then
    return true
  end

  local now = uv.now()
  if state.container_name == cfg.container_name and (now - state.container_ok_at) < CHECK_TTL_MS then
    return true
  end

  local res = vim.system({ "docker", "ps", "--format", "{{.Names}}" }, { text = true }):wait()
  if res.code ~= 0 then
    vim.notify("[make_target] docker not available", vim.log.levels.ERROR)
    return false
  end

  for name in (res.stdout or ""):gmatch("[^\r\n]+") do
    if name == cfg.container_name then
      state.container_name = cfg.container_name
      state.container_ok_at = now
      return true
    end
  end

  vim.notify(string.format("[make_target] container '%s' not running", cfg.container_name), vim.log.levels.ERROR)
  return false
end

function M.load_mounts()
  local cfg = config.get()
  if not cfg.run_in_docker then
    return {}
  end

  if state.mounts_cache ~= nil and state.mounts_container == cfg.container_name then
    return state.mounts_cache
  end

  local res = vim.system({ "docker", "inspect", "-f", "{{json .Mounts}}", cfg.container_name }, { text = true }):wait()
  if res.code ~= 0 or not res.stdout or res.stdout == "" then
    state.mounts_cache = {}
    state.mounts_container = cfg.container_name
    return state.mounts_cache
  end

  local ok, mounts = pcall(vim.json.decode, res.stdout)
  if not ok or type(mounts) ~= "table" then
    state.mounts_cache = {}
    state.mounts_container = cfg.container_name
    return state.mounts_cache
  end

  table.sort(mounts, function(a, b)
    return #(a.Source or "") > #(b.Source or "")
  end)

  state.mounts_cache = mounts
  state.mounts_container = cfg.container_name
  return mounts
end

local function auto_map_path(host)
  for _, m in ipairs(M.load_mounts()) do
    local src = m.Source or ""
    local dst = m.Destination or ""
    if src ~= "" and dst ~= "" and host:sub(1, #src) == src then
      local sub = host:sub(#src + 1)
      if sub == "" then
        return dst
      end
      if dst:sub(-1) == "/" then
        return dst .. sub:gsub("^/", "")
      end
      return dst .. sub
    end
  end
  return host
end

function M.container_path(host_path)
  local cfg = config.get()
  if type(cfg.host_to_container_path) == "function" then
    local ok, mapped = pcall(cfg.host_to_container_path, host_path)
    if ok and mapped and mapped ~= "" then
      return mapped
    end
  end
  return auto_map_path(host_path)
end

function M.build_shell_cmd(workdir, shell_cmd)
  local cfg = config.get()
  if cfg.run_in_docker then
    local in_container = M.container_path(workdir)
    local shell = cfg.container_shell or "bash"
    return string.format("docker exec -it -w %q %s %s -lc %q", in_container, cfg.container_name, shell, shell_cmd)
  end
  return shell_cmd
end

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

function M.lazydocker_quick()
  if vim.fn.executable("lazydocker") == 0 then
    vim.notify("[make_target] lazydocker not found; please install it first", vim.log.levels.ERROR)
    return
  end

  local cfg = config.get()
  terminal.open("lazydocker", uv.cwd() or "~", {
    title = "lazydocker",
    provider = (cfg.terminal and cfg.terminal.provider) or "toggleterm",
  })

  if vim.fn.executable("docker") == 1 then
    vim.system({ "docker", "info", "--format", "{{.ServerVersion}}" }, { text = true }, function(res)
      if res.code ~= 0 or not res.stdout or vim.trim(res.stdout) == "" then
        vim.schedule(function()
          vim.notify("[make_target] reminder: Docker does not appear to be running", vim.log.levels.WARN)
        end)
      end
    end)
  end
end

return M
