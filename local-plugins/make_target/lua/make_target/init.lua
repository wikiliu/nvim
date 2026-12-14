local config = require("make_target.config")
local docker = require("make_target.docker")
local history = require("make_target.history")
local scp = require("make_target.scp")
local targets = require("make_target.targets")
local terminal = require("make_target.terminal")
local util = require("make_target.util")

local M = {}

M.state = {
  last_build_dir_by_root = {},
}

local function load_telescope()
  return {
    pickers = require("telescope.pickers"),
    finders = require("telescope.finders"),
    conf = require("telescope.config").values,
    actions = require("telescope.actions"),
    action_state = require("telescope.actions.state"),
  }
end

local function prompt_scp_after_build()
  local cfg = config.get()
  local scp_cfg = cfg.scp or {}
  if scp_cfg.enable == false then
    return
  end

  local default_ip, default_user, remote_dir
  local root = util.find_project_root(nil, cfg.root_strategy)
  if root and history.exists(root) then
    local last = history.get_last_scp(root)
    if last then
      default_ip = last.ip or last.remote_ip
      default_user = last.user
      remote_dir = last.remote_dir
    end
  end

  default_ip = default_ip or scp_cfg.default_ip or scp_cfg.ip
  default_user = default_user or scp_cfg.user or "rickliu"
  remote_dir = remote_dir or scp_cfg.remote_dir or "/tmp"

  local target_label = (default_ip and (default_user .. "@" .. default_ip .. ":" .. remote_dir)) or "<no IP address>"
  local ans = vim.fn.input(string.format("SCP and deploy to %s? [y/N/o]: ", target_label))
  if ans == "y" or ans == "Y" then
    if not default_ip or default_ip == "" then
      vim.notify("[make_target] Default SCP IP not set", vim.log.levels.WARN)
      return
    end
    scp.pick({ user = default_user, ip = default_ip, remote_dir = remote_dir, deploy = true })
  elseif ans == "o" or ans == "O" then
    local ip = vim.fn.input("Enter target IP: ")
    if ip and ip ~= "" then
      scp.pick({ user = default_user, ip = ip, remote_dir = remote_dir, deploy = false })
    end
  end
end

local function clean_build_dir(dir, root)
  local abs_dir = util.realpath(dir)
  local abs_root = util.realpath(root or dir)
  local base = vim.fn.fnamemodify(abs_dir, ":t")
  if not base:match("^build") then
    vim.notify(string.format("[make_target] refuse to clean non-build dir: %s", abs_dir), vim.log.levels.ERROR)
    return
  end
  if abs_dir:sub(1, #abs_root) ~= abs_root then
    vim.notify(string.format("[make_target] refuse to clean outside project: %s", abs_dir), vim.log.levels.ERROR)
    return
  end

  local answer = vim.fn.input(string.format("Clean (rm -rf) %s ? [y/N]: ", abs_dir))
  if answer ~= "y" and answer ~= "Y" then
    return
  end

  local ok_del = vim.fn.delete(abs_dir, "rf") == 0
  local ok_mk = vim.fn.mkdir(abs_dir, "p") == 1 or util.is_dir(abs_dir)
  if ok_del and ok_mk then
    vim.notify(string.format("[make_target] cleaned: %s", abs_dir))
  else
    vim.notify(string.format("[make_target] failed to clean: %s", abs_dir), vim.log.levels.ERROR)
  end
end

local function pick_targets_and_run(build_dir)
  local cfg = config.get()
  local root = util.find_project_root(build_dir, cfg.root_strategy)
  local container = cfg.container_name or "container"
  local dirbase = vim.fn.fnamemodify(build_dir, ":t")
  local prompt_base = string.format("%s · %s — pick target", container, dirbase)

  targets.discover_targets(build_dir, function(list, tool, source_name)
    if not list or #list == 0 then
      vim.notify(
        string.format("[make_target] no targets parsed from %s; opening shell", source_name),
        vim.log.levels.WARN
      )
      docker.open_shell(build_dir)
      return
    end

    if root then
      list = util.reorder_with_recent(list, history.recent_targets(root, build_dir))
    end

    local t = load_telescope()
    t.pickers
      .new({}, {
        prompt_title = prompt_base,
        finder = t.finders.new_table(list),
        sorter = t.conf.generic_sorter({}),
        attach_mappings = function(prompt_bufnr)
          t.actions.select_default:replace(function()
            local entry = t.action_state.get_selected_entry()
            local line = t.action_state.get_current_line()
            t.actions.close(prompt_bufnr)
            local target = (entry and entry[1]) or line
            if not target or target == "" then
              return
            end
            targets.run_target(tool, build_dir, target, prompt_scp_after_build)
          end)
          return true
        end,
      })
      :find()
  end)
end

local function pick_build_dir(start_dir)
  local cfg = config.get()
  local root = util.find_project_root(start_dir, cfg.root_strategy)
  if not root then
    vim.notify("[make_target] project root not found", vim.log.levels.ERROR)
    return
  end

  local existing = util.find_build_dirs(root, cfg)
  local default_new = util.join(root, "build")

  local items = {}
  vim.list_extend(items, history.recent_build_dirs(root))
  if not util.is_dir(default_new) then
    table.insert(items, default_new)
  end
  vim.list_extend(items, existing)
  items = util.dedupe_keep_order(items)

  local legend = "[Enter] select | [C-t] terminal | [C-c] clean | [C-d] delete | [C-x] make clean | [C-h] help"
  local t = load_telescope()

  t.pickers
    .new({}, {
      prompt_title = "Pick or create build dir (type new name and <CR>)",
      results_title = legend,
      finder = t.finders.new_table(items),
      sorter = t.conf.generic_sorter({}),
      attach_mappings = function(prompt_bufnr, map)
        local function current_choice()
          local entry = t.action_state.get_selected_entry()
          local line = t.action_state.get_current_line()
          local choice = (entry and entry[1]) or line
          if choice:sub(1, 1) ~= "/" then
            return util.join(root, choice)
          end
          return choice
        end

        t.actions.select_default:replace(function()
          local dir = current_choice()
          t.actions.close(prompt_bufnr)
          if util.ensure_dir(dir) then
            local rp = util.realpath(dir)
            M.state.last_build_dir_by_root[root] = rp
            history.touch_build_dir(root, rp)
            pick_targets_and_run(rp)
          end
        end)

        local function do_help()
          local lines = {
            "Build dir actions",
            "  Enter   : select/create and then pick targets",
            "  Ctrl-T  : open interactive terminal in this dir (docker)",
            "  Ctrl-C  : clean directory (rm -rf && mkdir -p)",
            "  Ctrl-D  : delete directory",
            "  Ctrl-X  : run 'make clean' if Makefile exists",
            "  Esc     : cancel",
          }
          vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO, { title = "Shortcuts" })
        end

        local function do_terminal()
          local dir = current_choice()
          t.actions.close(prompt_bufnr)
          docker.open_shell(dir)
        end

        local function do_clean()
          local dir = current_choice()
          t.actions.close(prompt_bufnr)
          clean_build_dir(dir, root)
        end

        local function do_delete_dir()
          local dir = current_choice()
          local base = vim.fn.fnamemodify(dir, ":t")
          if not base:match("^build") then
            vim.notify("[make_target] refuse to delete non-build dir", vim.log.levels.ERROR)
            return
          end
          local ans = vim.fn.input(string.format("Delete directory %s ? [y/N]: ", dir))
          if ans ~= "y" and ans ~= "Y" then
            return
          end
          t.actions.close(prompt_bufnr)
          if vim.fn.delete(dir, "rf") == 0 then
            vim.notify(string.format("[make_target] deleted: %s", dir))
          else
            vim.notify(string.format("[make_target] failed to delete: %s", dir), vim.log.levels.ERROR)
          end
        end

        local function do_make_clean()
          local dir = current_choice()
          t.actions.close(prompt_bufnr)
          if not util.exists(util.join(dir, "Makefile")) then
            vim.notify("[make_target] Makefile not found in this dir", vim.log.levels.WARN)
            return
          end
          if not docker.ensure_container() then
            return
          end
          local target_dir = cfg.run_in_docker and docker.container_path(dir) or dir
          local shell_cmd = string.format("cd %q && make clean", target_dir)
          terminal.open(docker.build_shell_cmd(dir, shell_cmd), dir, {
            title = string.format("%s:make clean", vim.fn.fnamemodify(dir, ":t")),
          })
        end

        for _, mode in ipairs({ "i", "n" }) do
          map(mode, "<C-h>", do_help)
          map(mode, "<C-t>", do_terminal)
          map(mode, "<C-c>", do_clean)
          map(mode, "<C-d>", do_delete_dir)
          map(mode, "<C-x>", do_make_clean)
        end

        return true
      end,
    })
    :find()
end

local function resolve_last_build_dir(start_dir)
  local cfg = config.get()
  local root = util.find_project_root(start_dir, cfg.root_strategy)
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

-- ===== Public API =====

function M.pick_build()
  pick_build_dir(util.current_start_dir())
end

function M.pick_target_in_last_build()
  local start = util.current_start_dir()
  local root, dir = resolve_last_build_dir(start)
  if not root then
    vim.notify("[make_target] project root not found", vim.log.levels.ERROR)
    return
  end
  if not dir then
    pick_build_dir(start)
    return
  end
  pick_targets_and_run(dir)
end

function M.configure_here()
  local start = util.current_start_dir()
  local root, dir = resolve_last_build_dir(start)
  if not root then
    vim.notify("[make_target] project root not found", vim.log.levels.ERROR)
    return
  end
  if not dir then
    pick_build_dir(start)
    return
  end
  docker.open_shell(dir)
end

function M.probe_targets()
  local _, dir, err = resolve_last_build_dir(util.current_start_dir())
  if not dir then
    vim.notify("[make_target] " .. (err or "build dir not found"), vim.log.levels.ERROR)
    return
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

function M.print_root()
  local root = util.find_project_root(util.current_start_dir(), config.get().root_strategy)
  vim.notify(root or "(none)", vim.log.levels.INFO, { title = "make_target root" })
end

function M.lazydocker_quick()
  docker.lazydocker_quick()
end

function M.setup(opts)
  config.setup(opts)
  docker.invalidate_cache()
  scp.setup(opts and opts.scp or nil)

  vim.api.nvim_create_user_command("CMakePickBuild", M.pick_build, { desc = "Pick or create CMake build dir" })
  vim.api.nvim_create_user_command("CMakePickTarget", M.pick_target_in_last_build, { desc = "Pick build target" })
  vim.api.nvim_create_user_command("CMakeConfigure", M.configure_here, { desc = "Open shell in build dir" })
  vim.api.nvim_create_user_command("CMakePrintRoot", M.print_root, { desc = "Print detected project root" })
  vim.api.nvim_create_user_command("CMakeProbeTargets", M.probe_targets, { desc = "Probe build targets in terminal" })
  vim.api.nvim_create_user_command("MakeTargetScp", function()
    scp.pick()
  end, { desc = "SCP build artifact" })
  vim.api.nvim_create_user_command("MakeTargetEditScp", scp.edit_project_scp, { desc = "Edit project SCP target" })
  vim.api.nvim_create_user_command("MakeTargetEditCfg", scp.edit_project_cfg, { desc = "Edit project SCP config" })
  vim.api.nvim_create_user_command("MakeTargetLazyDocker", M.lazydocker_quick, { desc = "Open lazydocker" })
end

return M
