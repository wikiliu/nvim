local M = {}

local uv = vim.uv or vim.loop
local config = require("make_target.config")
local docker = require("make_target.docker")
local fs = require("make_target.fs")
local history = require("make_target.history")
local picker = require("make_target.picker")
local scp = require("make_target.scp")
local targets = require("make_target.targets")
local terminal = require("make_target.terminal")

M.state = { last_build_dir_by_root = {} }

local function prompt_scp_after_build()
  local cfg = config.get()
  local scp_cfg = cfg.scp or {}
  if scp_cfg.enable == false then
    return
  end

  local root = fs.find_project_root(uv.cwd() or vim.fn.expand("%:p:h"), cfg.root_strategy)
  local last = root and history.get_last_scp(root) or nil
  local default_ip = (last and (last.ip or last.remote_ip)) or scp_cfg.default_ip or scp_cfg.ip
  local default_user = (last and last.user) or scp_cfg.user or "rickliu"
  local remote_dir = (last and last.remote_dir) or scp_cfg.remote_dir or "/tmp"

  local target_label = (default_ip and (default_user .. "@" .. default_ip .. ":" .. remote_dir)) or "<no IP address>"
  local ans = vim.fn.input(string.format("SCP and deploy to %s? [y/N/o]: ", target_label))

  if ans == "y" or ans == "Y" then
    if not default_ip or default_ip == "" then
      return vim.notify("[make_target] Default SCP IP not set", vim.log.levels.WARN)
    end
    scp.pick({
      user = default_user,
      ip = default_ip,
      remote_dir = remote_dir,
      deploy = true,
    })
  elseif ans == "o" or ans == "O" then
    local ip = vim.fn.input("Enter target IP: ")
    if ip and ip ~= "" then
      scp.pick({
        user = default_user,
        ip = ip,
        remote_dir = remote_dir,
        deploy = true,
      })
    end
  end
end

local function build_target_opts()
  return { on_success = prompt_scp_after_build }
end

local function ensure_dir(dir)
  if fs.is_dir(dir) then
    return true
  end
  local answer = vim.fn.input(string.format("Directory does not exist: %s. Create? [y/N]: ", dir))
  if answer == "y" or answer == "Y" then
    vim.fn.mkdir(dir, "p")
    return true
  end
  return false
end

local function validate_build_dir_removal(dir, root)
  local abs_dir = fs.realpath(dir)
  local base = vim.fn.fnamemodify(abs_dir, ":t")
  if not base:match("^build") then
    vim.notify(string.format("[make_target] refuse to clean/delete non-build dir: %s", abs_dir), vim.log.levels.ERROR)
    return nil
  end
  if not fs.is_subpath(abs_dir, root) then
    vim.notify(string.format("[make_target] refuse to clean/delete outside project: %s", abs_dir), vim.log.levels.ERROR)
    return nil
  end
  return abs_dir
end

local function clean_build_dir(dir, root)
  local abs_dir = validate_build_dir_removal(dir, root)
  if not abs_dir then
    return
  end
  local answer = vim.fn.input(string.format("Clean (rm -rf) %s ? [y/N]: ", abs_dir))
  if answer ~= "y" and answer ~= "Y" then
    return
  end
  local ok_del = (vim.fn.delete(abs_dir, "rf") == 0)
  local ok_mk = (vim.fn.mkdir(abs_dir, "p") == 1 or fs.is_dir(abs_dir))
  if ok_del and ok_mk then
    vim.notify(string.format("[make_target] cleaned: %s", abs_dir))
  else
    vim.notify(string.format("[make_target] failed to clean: %s", abs_dir), vim.log.levels.ERROR)
  end
end

local function pick_build_dir(start_dir)
  local cfg = config.get()
  local root = fs.find_project_root(start_dir, cfg.root_strategy)
  if not root then
    return vim.notify("[make_target] project root not found", vim.log.levels.ERROR)
  end

  local existing = fs.find_build_dirs(root, cfg)
  local default_new = fs.join(root, "build")

  local candidates = {}
  for _, r in ipairs(history.recent_build_dirs(root)) do
    table.insert(candidates, r)
  end
  if not fs.is_dir(default_new) then
    table.insert(candidates, default_new)
  end
  for _, x in ipairs(existing) do
    table.insert(candidates, x)
  end
  candidates = fs.dedupe_keep_order(candidates)

  local items = { "[New build dir]" }
  for _, dir in ipairs(candidates) do
    if not dir:find("%[New build dir%]") then
      table.insert(items, dir)
    end
  end

  local function resolve_choice(choice)
    if choice == "[New build dir]" then
      choice = vim.fn.input("New build dir: ", default_new, "dir")
    end
    if not choice or choice == "" then
      return nil
    end
    if not vim.startswith(choice, "/") then
      choice = fs.join(root, choice)
    end
    return choice
  end

  picker.pick({
    title = "Pick or create build dir  [Enter] select | [C-t] terminal | [C-c] clean | [C-d] del | [C-x] make clean",
    prompt = "Build Dir",
    items = items,
    initial_focus = "list",
    actions = {
      ["<C-t>"] = {
        name = "terminal",
        close_first = true,
        fn = function(choice)
          local dir = resolve_choice(choice)
          if dir then
            docker.open_shell(dir)
          end
        end,
      },
      ["<C-c>"] = {
        name = "clean",
        close_first = true,
        fn = function(choice)
          local dir = resolve_choice(choice)
          if dir then
            clean_build_dir(dir, root)
          end
        end,
      },
      ["<C-d>"] = {
        name = "delete_dir",
        close_first = false,
        fn = function(choice, close_fn)
          local dir = resolve_choice(choice)
          if not dir then
            return
          end
          local abs_dir = validate_build_dir_removal(dir, root)
          if not abs_dir then
            return
          end
          local ans = vim.fn.input(string.format("Delete directory %s ? [y/N]: ", abs_dir))
          if ans ~= "y" and ans ~= "Y" then
            return
          end
          close_fn()
          if vim.fn.delete(abs_dir, "rf") == 0 then
            vim.notify(string.format("[make_target] deleted: %s", abs_dir))
          else
            vim.notify(string.format("[make_target] failed to delete: %s", abs_dir), vim.log.levels.ERROR)
          end
        end,
      },
      ["<C-x>"] = {
        name = "make_clean",
        close_first = true,
        fn = function(choice)
          local dir = resolve_choice(choice)
          if dir and fs.exists(fs.join(dir, "Makefile")) then
            local workdir = cfg.run_in_docker and docker.container_path(dir) or dir
            local shell_cmd = string.format("cd %q && make clean", workdir)
            terminal.open(docker.build_shell_cmd(dir, shell_cmd), dir, {
              title = string.format("%s:make clean", vim.fn.fnamemodify(dir, ":t")),
            })
          elseif dir then
            vim.notify("[make_target] Makefile not found in this dir", vim.log.levels.WARN)
          end
        end,
      },
    },
    on_confirm = function(choice)
      local dir = resolve_choice(choice)
      if dir and ensure_dir(dir) then
        local rp = fs.realpath(dir)
        M.state.last_build_dir_by_root[root] = rp
        history.touch_build_dir(root, rp)
        targets.pick_and_run(rp, build_target_opts())
      end
    end,
  })
end

local function resolve_last_build_dir(start)
  local cfg = config.get()
  local root = fs.find_project_root(start, cfg.root_strategy)
  if not root then
    return nil, nil, "project root not found"
  end
  local dir = M.state.last_build_dir_by_root[root]
  if not dir or dir == "" then
    local rec = history.recent_build_dirs(root)
    if rec and rec[1] then
      dir = rec[1]
      M.state.last_build_dir_by_root[root] = dir
    end
  end
  if not dir or dir == "" then
    return root, nil, "no last build dir; run :CMakePickBuild first"
  end
  return root, dir, nil
end

---Open the build directory picker and run a target.
function M.pick_build()
  pick_build_dir(vim.fn.expand("%:p:h"))
end

---Pick and run a target in the most recently used build directory (or open build picker if none).
function M.pick_target_in_last_build()
  local start = vim.fn.expand("%:p:h")
  local root, dir, err = resolve_last_build_dir(start)
  if not root then
    return vim.notify("[make_target] " .. err, vim.log.levels.ERROR)
  end
  if not dir then
    return pick_build_dir(start)
  end
  targets.pick_and_run(dir, build_target_opts())
end

---Open an interactive shell inside the most recently used build directory (or open build picker if none).
function M.configure_here()
  local start = vim.fn.expand("%:p:h")
  local root, dir, err = resolve_last_build_dir(start)
  if not root then
    return vim.notify("[make_target] " .. err, vim.log.levels.ERROR)
  end
  if not dir then
    return pick_build_dir(start)
  end
  docker.open_shell(dir)
end

---Probe available CMake/Make targets in the last build directory inside an interactive terminal.
function M.probe_targets()
  local _, dir, err = resolve_last_build_dir(vim.fn.expand("%:p:h"))
  if not dir then
    return vim.notify("[make_target] " .. err, vim.log.levels.ERROR)
  end
  if not docker.ensure_container() then
    return
  end
  local cfg = config.get()
  local shell = cfg.container_shell or "bash"
  local script = table.concat({
    "set -e",
    "echo '=== pwd ==='; pwd",
    "echo '=== cmake --build . --target help | head ==='; cmake --build . --target help 2>/dev/null | sed -n '1,120p' || true",
    "echo '=== make -qpRr | head ==='; make -qpRr 2>/dev/null | sed -n '1,120p' || true",
    "echo '=== done; interactive shell ==='",
    "exec " .. shell,
  }, " && ")
  terminal.open(docker.build_shell_cmd(dir, script), dir, { title = terminal.default_title() })
end

---Print the detected project root for the current buffer.
function M.print_root()
  local cfg = config.get()
  local root = fs.find_project_root(vim.fn.expand("%:p:h"), cfg.root_strategy)
  print(root or "(none)")
end

---Open lazydocker in a floating terminal.
function M.lazydocker_quick()
  docker.lazydocker_quick()
end

---Initialize make_target configuration and register user commands.
---@param opts table|nil
function M.setup(opts)
  config.setup(opts)

  local commands = {
    CMakePickBuild = M.pick_build,
    CMakePickTarget = M.pick_target_in_last_build,
    CMakeConfigure = M.configure_here,
    CMakePrintRoot = M.print_root,
    CMakeProbeTargets = M.probe_targets,
    MakeTargetScp = function()
      scp.pick()
    end,
    MakeTargetEditScp = scp.edit_project_scp,
    MakeTargetEditCfg = scp.edit_project_cfg,
    MakeTargetLazyDocker = M.lazydocker_quick,
  }

  for name, fn in pairs(commands) do
    vim.api.nvim_create_user_command(name, fn, {})
  end
end

return M
