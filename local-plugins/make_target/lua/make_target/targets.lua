local config = require("make_target.config")
local docker = require("make_target.docker")
local history = require("make_target.history")
local terminal = require("make_target.terminal")
local util = require("make_target.util")

local M = {}

local function split_lines(str)
  if not str or str == "" then
    return {}
  end
  return vim.split(str, "\r?\n", { trimempty = true })
end

function M.parse_make_targets(lines)
  local targets, seen = {}, {}
  for _, line in ipairs(lines or {}) do
    local name = line:match("^%s*([%w%._%+%-/]+)%s*:%s*[^=]")
    if name and not name:match("^%.[A-Z]") and not name:match("%%") and not seen[name] then
      seen[name] = true
      table.insert(targets, name)
    end
  end
  table.sort(targets)
  return targets
end

function M.parse_cmake_help_targets(lines)
  local targets, seen = {}, {}
  for _, line in ipairs(lines or {}) do
    local name = line:match("^%s*%.%.%.%s*([%w%._%+%-%/]+)")
    if name and name ~= "" and not seen[name] then
      seen[name] = true
      table.insert(targets, name)
    end
  end
  table.sort(targets)
  return targets
end

function M.parse_ninja_targets(lines)
  local targets, seen = {}, {}
  for _, line in ipairs(lines or {}) do
    local name = line:match("^([^:]+):")
    if name and not seen[name] then
      seen[name] = true
      table.insert(targets, name)
    end
  end
  table.sort(targets)
  return targets
end

local function run_discovery_cmd(build_dir, argv, parser, err_label, cb)
  local cfg = config.get()
  local full_cmd
  local sys_opts = { text = true }

  if cfg.run_in_docker then
    if not docker.ensure_container() then
      return
    end
    full_cmd = { "docker", "exec", "-i", "-w", docker.container_path(build_dir), cfg.container_name }
    vim.list_extend(full_cmd, argv)
  else
    full_cmd = argv
    sys_opts.cwd = build_dir
  end

  vim.system(full_cmd, sys_opts, function(res)
    vim.schedule(function()
      if res.code ~= 0 then
        cb(nil, err_label)
        return
      end
      local list = parser(split_lines(res.stdout))
      if #list == 0 then
        cb(nil, err_label)
        return
      end
      cb(list)
    end)
  end)
end

function M.list_cmake_targets(build_dir, cb)
  run_discovery_cmd(
    build_dir,
    { "cmake", "--build", ".", "--target", "help" },
    M.parse_cmake_help_targets,
    "cmake help failed",
    cb
  )
end

function M.list_make_targets(build_dir, cb)
  run_discovery_cmd(
    build_dir,
    { "sh", "-lc", "make -qpRr 2>/dev/null" },
    M.parse_make_targets,
    "make -qpRr failed",
    cb
  )
end

function M.list_ninja_targets(build_dir, cb)
  run_discovery_cmd(build_dir, { "ninja", "-t", "targets", "all" }, M.parse_ninja_targets, "ninja targets failed", cb)
end

function M.run_target(tool, build_dir, target, on_success)
  if not docker.ensure_daemon_or_lazydocker() then
    return
  end
  if not docker.ensure_container() then
    return
  end

  local cfg = config.get()
  local root = util.find_project_root(build_dir, cfg.root_strategy)
  if root then
    history.touch_target(root, build_dir, target)
  end

  local title = string.format("%s:%s", vim.fn.fnamemodify(build_dir, ":t"), target)
  local jobs = cfg.jobs or 8
  local target_dir = cfg.run_in_docker and docker.container_path(build_dir) or build_dir
  local shell_cmd = string.format("cd %q && %s -j%d %s", target_dir, tool, jobs, target)

  terminal.open(docker.build_shell_cmd(build_dir, shell_cmd), build_dir, {
    title = title,
    on_exit = function(code)
      if tonumber(code) == 0 and type(on_success) == "function" then
        on_success()
      end
    end,
  })
end

function M.discover_targets(build_dir, on_ready)
  local has_make = util.exists(util.join(build_dir, "Makefile"))
  local has_ninja = util.exists(util.join(build_dir, "build.ninja"))
  local has_cache = util.exists(util.join(build_dir, "CMakeCache.txt"))

  if not has_make and not has_ninja and not has_cache then
    vim.notify("[make_target] no Makefile/build.ninja/CMakeCache.txt in build dir, opening shell", vim.log.levels.INFO)
    docker.open_shell(build_dir)
    return
  end

  if has_cache then
    M.list_cmake_targets(build_dir, function(ts)
      if ts and #ts > 0 then
        on_ready(ts, has_ninja and "ninja" or "make", "cmake")
      elseif has_ninja then
        M.list_ninja_targets(build_dir, function(ts2)
          on_ready(ts2, "ninja", "ninja")
        end)
      elseif has_make then
        M.list_make_targets(build_dir, function(ts2)
          on_ready(ts2, "make", "make")
        end)
      else
        docker.open_shell(build_dir)
      end
    end)
    return
  end

  if has_make and has_ninja then
    local ans = vim.fn.input("Both Makefile and build.ninja found. Use [make|ninja] (default: make): ")
    if ans == "ninja" then
      M.list_ninja_targets(build_dir, function(ts)
        on_ready(ts, "ninja", "ninja")
      end)
    else
      M.list_make_targets(build_dir, function(ts)
        on_ready(ts, "make", "make")
      end)
    end
  elseif has_make then
    M.list_make_targets(build_dir, function(ts)
      on_ready(ts, "make", "make")
    end)
  else
    M.list_ninja_targets(build_dir, function(ts)
      on_ready(ts, "ninja", "ninja")
    end)
  end
end

return M
