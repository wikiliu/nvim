local M = {}

local config = require("make_target.config")
local docker = require("make_target.docker")
local fs = require("make_target.fs")
local history = require("make_target.history")
local picker = require("make_target.picker")
local terminal = require("make_target.terminal")

local function split_lines(text)
  if not text or text == "" then
    return {}
  end
  return vim.split(text, "\n", { trimempty = true })
end

---Parse target names from `make -qpRr` output lines.
---@param lines string[]
---@return string[]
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

---Parse target names from `cmake --build . --target help` output lines.
---@param lines string[]
---@return string[]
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

---Parse target names from `ninja -t targets all` output lines.
---@param lines string[]
---@return string[]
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

local function list_targets_async(build_dir, argv, parser, err_msg, cb)
  docker.check_container_async(function(ok, err)
    if not ok then
      if err then
        vim.notify(err, vim.log.levels.ERROR)
      end
      return cb(nil, err or err_msg)
    end

    local cfg = config.get()
    local cmd_argv = docker.build_exec_argv(build_dir, argv)
    local sys_opts = { text = true }
    if not cfg.run_in_docker then
      sys_opts.cwd = build_dir
    end

    vim.system(
      cmd_argv,
      sys_opts,
      vim.schedule_wrap(function(res)
        if res.code ~= 0 then
          return cb(nil, err_msg)
        end
        local lines = split_lines(res.stdout)
        local parsed = parser(lines)
        if #parsed == 0 and err_msg ~= "make -qpRr failed" then
          return cb(nil, err_msg)
        end
        cb(parsed)
      end)
    )
  end)
end

---Asynchronously list CMake targets in `build_dir`.
---@param build_dir string
---@param cb fun(targets: string[]|nil, err: string|nil)
function M.list_cmake_targets(build_dir, cb)
  list_targets_async(
    build_dir,
    { "cmake", "--build", ".", "--target", "help" },
    M.parse_cmake_help_targets,
    "cmake help failed",
    cb
  )
end

---Asynchronously list Makefile targets in `build_dir`.
---@param build_dir string
---@param cb fun(targets: string[]|nil, err: string|nil)
function M.list_make_targets(build_dir, cb)
  list_targets_async(
    build_dir,
    { "sh", "-lc", "make -qpRr 2>/dev/null" },
    M.parse_make_targets,
    "make -qpRr failed",
    cb
  )
end

---Asynchronously list Ninja targets in `build_dir`.
---@param build_dir string
---@param cb fun(targets: string[]|nil, err: string|nil)
function M.list_ninja_targets(build_dir, cb)
  list_targets_async(build_dir, { "ninja", "-t", "targets", "all" }, M.parse_ninja_targets, "ninja targets failed", cb)
end

local function reorder_with_recent(list, recents)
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

---Run a build target using `tool` (`"make"` or `"ninja"`) inside `build_dir`.
---@param tool "make"|"ninja"
---@param build_dir string
---@param target string
---@param opts { on_success?: fun() }|nil
function M.run_target(tool, build_dir, target, opts)
  if not docker.ensure_docker_or_lazydocker() then
    return
  end
  if not docker.ensure_container() then
    return
  end

  local cfg = config.get()
  local root = fs.find_project_root(build_dir, cfg.root_strategy)
  history.touch_target(root, build_dir, target)

  local title = string.format("%s:%s", vim.fn.fnamemodify(build_dir, ":t"), target)
  local jobs = cfg.jobs or 8
  local workdir = cfg.run_in_docker and docker.container_path(build_dir) or build_dir
  local shell_cmd = string.format("cd %q && %s -j%d %s", workdir, tool, jobs, target)

  terminal.open(docker.build_shell_cmd(build_dir, shell_cmd), build_dir, {
    title = title,
    on_exit = function(code)
      if tonumber(code) == 0 and opts and type(opts.on_success) == "function" then
        opts.on_success()
      end
    end,
  })
end

---Discover targets in `build_dir`, open a picker, and run the selected target.
---@param build_dir string
---@param opts { on_success?: fun() }|nil
function M.pick_and_run(build_dir, opts)
  local has_make = fs.exists(fs.join(build_dir, "Makefile"))
  local has_ninja = fs.exists(fs.join(build_dir, "build.ninja"))
  local has_cache = fs.exists(fs.join(build_dir, "CMakeCache.txt"))

  if not has_make and not has_ninja and not has_cache then
    vim.notify("[make_target] no Makefile/build.ninja/CMakeCache.txt in build dir, opening shell", vim.log.levels.INFO)
    return docker.open_shell(build_dir)
  end

  local cfg = config.get()
  local root = fs.find_project_root(build_dir, cfg.root_strategy)
  local container = cfg.container_name or "container"
  local dirbase = vim.fn.fnamemodify(build_dir, ":t")
  local prompt_base = string.format("%s · %s — pick target", container, dirbase)

  local function show_picker(list, tool, toolname)
    if not list or #list == 0 then
      vim.notify(string.format("[make_target] no targets parsed from %s; opening shell", toolname), vim.log.levels.WARN)
      return docker.open_shell(build_dir)
    end
    list = reorder_with_recent(list, history.recent_targets(root, build_dir))
    picker.pick({
      title = prompt_base,
      items = list,
      initial_focus = "input",
      schedule = true,
      on_confirm = function(target)
        M.run_target(tool, build_dir, target, opts)
      end,
    })
  end

  if has_cache then
    return M.list_cmake_targets(build_dir, function(ts)
      if ts and #ts > 0 then
        show_picker(ts, has_ninja and "ninja" or "make", "cmake")
      elseif has_ninja then
        M.list_ninja_targets(build_dir, function(ts2)
          show_picker(ts2, "ninja", "ninja")
        end)
      elseif has_make then
        M.list_make_targets(build_dir, function(ts2)
          show_picker(ts2, "make", "make")
        end)
      else
        docker.open_shell(build_dir)
      end
    end)
  end

  if has_make and has_ninja then
    local ans = vim.fn.input("Both Makefile and build.ninja found. Use [make|ninja] (default: make): ")
    if ans == "ninja" then
      M.list_ninja_targets(build_dir, function(ts)
        show_picker(ts, "ninja", "ninja")
      end)
    else
      M.list_make_targets(build_dir, function(ts)
        show_picker(ts, "make", "make")
      end)
    end
  elseif has_make then
    M.list_make_targets(build_dir, function(ts)
      show_picker(ts, "make", "make")
    end)
  else
    M.list_ninja_targets(build_dir, function(ts)
      show_picker(ts, "ninja", "ninja")
    end)
  end
end

return M
