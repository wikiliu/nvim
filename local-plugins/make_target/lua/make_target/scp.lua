local config = require("make_target.config")
local history = require("make_target.history")
local util = require("make_target.util")

local M = {}

local uv = vim.uv or vim.loop

local DEPLOY_RULES = {
  { pattern = "dri", dest = "/usr/lib/x86_64-linux-gnu/dri/" },
  { pattern = "drm", dest = "/usr/lib/x86_64-linux-gnu/" },
  { pattern = "drv", dest = "/usr/lib/xorg/modules/drivers/" },
}

local function scan_artifacts_uv(dir, depth, max_depth, out, seen)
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
      local full = util.join(dir, name)
      if ftype == nil then
        local st = uv.fs_stat(full)
        ftype = st and st.type or nil
      end
      if ftype == "directory" then
        scan_artifacts_uv(full, depth + 1, max_depth, out, seen)
      elseif ftype == "file" or ftype == "link" then
        if name:match("%.deb$") or name:match("%.so") then
          local rp = util.realpath(full)
          if rp ~= "" and not seen[rp] then
            seen[rp] = true
            table.insert(out, rp)
          end
        end
      end
    end
  end
end

local function list_artifacts(root, eff_cfg)
  local build_dirs = util.find_build_dirs(root, { search_nested = false })
  local max_depth = eff_cfg.depth_files or 6
  local files, seen = {}, {}

  local fd_bin = (vim.fn.executable("fd") == 1 and "fd") or (vim.fn.executable("fdfind") == 1 and "fdfind") or nil
  if fd_bin and #build_dirs > 0 then
    local argv = {
      fd_bin,
      "--type",
      "f",
      "--type",
      "l",
      "--max-depth",
      tostring(max_depth),
      "--color",
      "never",
      "(\\.deb$|\\.so)",
    }
    vim.list_extend(argv, build_dirs)
    local res = vim.system(argv, { text = true }):wait()
    if res.code == 0 and res.stdout then
      for line in res.stdout:gmatch("[^\r\n]+") do
        local rp = util.realpath(line)
        if rp ~= "" and not seen[rp] then
          seen[rp] = true
          table.insert(files, rp)
        end
      end
    end
  else
    for _, bdir in ipairs(build_dirs) do
      scan_artifacts_uv(bdir, 1, max_depth, files, seen)
    end
  end

  table.sort(files)

  local root_prefix = util.realpath(root) .. "/"
  local rel = {}
  for _, p in ipairs(files) do
    local r = vim.startswith(p, root_prefix) and p:sub(#root_prefix + 1) or p
    table.insert(rel, r)
  end

  local rec = history.recent_artifacts(root, eff_cfg.keep_artifacts)
  return util.reorder_with_recent(rel, rec)
end

local function build_ssh_argv(user, eff_cfg, remote_cmd)
  local argv = {}
  if eff_cfg.password and eff_cfg.password ~= "" then
    vim.list_extend(argv, { "sshpass", "-p", eff_cfg.password, "ssh", "-o", "StrictHostKeyChecking=no" })
  else
    vim.list_extend(argv, { "ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no" })
  end
  vim.list_extend(argv, { string.format("%s@%s", user, eff_cfg.ip), remote_cmd })
  return argv
end

local function build_scp_argv(local_file, eff_cfg)
  local argv = {}
  if eff_cfg.password and eff_cfg.password ~= "" then
    vim.list_extend(argv, { "sshpass", "-p", eff_cfg.password, "scp", "-o", "StrictHostKeyChecking=no" })
  else
    vim.list_extend(argv, { "scp", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no" })
  end
  vim.list_extend(argv, { local_file, string.format("%s@%s:%s", eff_cfg.user, eff_cfg.ip, eff_cfg.remote_dir) })
  return argv
end

local function lemonade_copy(name, eff_cfg)
  if not eff_cfg.lemonade or vim.fn.executable("lemonade") == 0 then
    return
  end
  vim.system({ "lemonade", "copy", name })
end

local function open_status_float(text)
  local width = math.max(20, math.min(80, #text))
  local col = math.max(0, vim.o.columns - width - 2)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { text })
  local win = vim.api.nvim_open_win(buf, false, {
    relative = "editor",
    width = width,
    height = 1,
    row = 1,
    col = col,
    style = "minimal",
    border = "single",
  })
  return win
end

local function close_win_safe(win)
  if win and vim.api.nvim_win_is_valid(win) then
    pcall(vim.api.nvim_win_close, win, true)
  end
end

local function resolve_deploy_dest(filename)
  for _, rule in ipairs(DEPLOY_RULES) do
    if filename:find(rule.pattern) then
      return rule.dest
    end
  end
  return nil
end

local function perform_scp_async(root, rel, eff_cfg, deploy)
  local full = util.join(root, rel)
  local win = open_status_float("[make_target][scp] transferring: " .. rel .. " ...")

  local function finish_ok(deployed)
    lemonade_copy(vim.fn.fnamemodify(full, ":t"), eff_cfg)
    history.touch_artifact(root, rel, eff_cfg.keep_artifacts)
    local tag = deployed and "transferred & deployed" or "transferred"
    vim.notify(
      string.format("[make_target][scp] %s: %s -> %s@%s:%s", tag, rel, eff_cfg.user, eff_cfg.ip, eff_cfg.remote_dir)
    )
  end

  local mkdir_argv = build_ssh_argv(eff_cfg.user, eff_cfg, string.format("mkdir -p %q", eff_cfg.remote_dir))
  vim.system(mkdir_argv, { text = true }, function(mk_res)
    if mk_res.code ~= 0 then
      vim.schedule(function()
        close_win_safe(win)
        vim.notify(
          string.format("[make_target][scp] failed to create remote dir %s: %s", eff_cfg.remote_dir, mk_res.stderr or ""),
          vim.log.levels.ERROR
        )
      end)
      return
    end

    vim.system(build_scp_argv(full, eff_cfg), { text = true }, function(scp_res)
      vim.schedule(function()
        close_win_safe(win)
        if scp_res.code ~= 0 then
          vim.notify(
            string.format("[make_target][scp] failed: %s\n%s", rel, scp_res.stderr or ""),
            vim.log.levels.ERROR
          )
          return
        end

        if deploy then
          local filename = vim.fn.fnamemodify(full, ":t")
          local dest = resolve_deploy_dest(filename)
          if dest then
            local mv_cmd = string.format("mv %q %q", eff_cfg.remote_dir .. "/" .. filename, dest)
            vim.system(build_ssh_argv("root", eff_cfg, mv_cmd), { text = true }, function(mv_res)
              vim.schedule(function()
                if mv_res.code ~= 0 then
                  vim.notify(
                    string.format("[make_target][scp] deploy failed: %s\n%s", rel, mv_res.stderr or ""),
                    vim.log.levels.ERROR
                  )
                  return
                end
                finish_ok(true)
              end)
            end)
            return
          end
        end

        finish_ok(false)
      end)
    end)
  end)
end

local function prompt_scp_input(default, include_enable)
  default = default or {}
  local base = config.get_scp()
  local edited = {}

  edited.user = vim.fn.input("SCP user: ", default.user or base.user or "")
  edited.ip = vim.fn.input("SCP ip: ", default.ip or base.ip or "")
  edited.remote_dir = vim.fn.input("remote_dir: ", default.remote_dir or base.remote_dir or "")

  local pwd = vim.fn.input("password (empty=SSH key): ", default.password or "")
  edited.password = pwd ~= "" and pwd or nil

  local lem_default = (default.lemonade ~= nil and default.lemonade) or (default.lemonade == nil and base.lemonade)
  local lem = vim.fn.input("use lemonade (y/n): ", lem_default and "y" or "n") or "y"
  edited.lemonade = lem:lower():sub(1, 1) == "y"

  if include_enable then
    local en_default = (default.enable ~= nil and default.enable) or (default.enable == nil and base.enable)
    local en = vim.fn.input("enable (y/n): ", en_default and "y" or "n") or "y"
    edited.enable = en:lower():sub(1, 1) == "y"
  end

  edited.prefer = default.prefer or base.prefer or "auto"
  edited.depth_files = default.depth_files or base.depth_files or 6
  edited.keep_artifacts = default.keep_artifacts or base.keep_artifacts or 5

  return edited
end

local function edit_project(include_enable)
  local root = util.find_project_root(nil, config.get().root_strategy)
  if not root then
    vim.notify("[make_target][scp] project root not found", vim.log.levels.ERROR)
    return nil
  end

  local current = history.get_last_scp(root) or {}
  local edited = prompt_scp_input(current, include_enable)
  if not edited.user or edited.user == "" or not edited.ip or edited.ip == "" then
    vim.notify("[make_target][scp] User and IP are required", vim.log.levels.WARN)
    return nil
  end

  history.set_scp(root, edited)
  if include_enable then
    vim.notify(
      string.format(
        "[make_target][scp] Updated cfg: %s@%s:%s (enable=%s)",
        edited.user,
        edited.ip,
        edited.remote_dir,
        edited.enable and "yes" or "no"
      ),
      vim.log.levels.INFO
    )
  else
    vim.notify(
      string.format("[make_target][scp] Updated: %s@%s:%s", edited.user, edited.ip, edited.remote_dir),
      vim.log.levels.INFO
    )
  end
  return edited
end

function M.edit_project_scp()
  return edit_project(false)
end

function M.edit_project_cfg()
  return edit_project(true)
end

local function resolve_effective_cfg(root, override_opts)
  local base = vim.deepcopy(config.get_scp())
  local file_exists = history.exists(root)
  local H = history.load(root)

  if not file_exists then
    vim.notify("[make_target][scp] no ssh information found for this project; please create one", vim.log.levels.INFO)
    local created = prompt_scp_input(base, false)
    history.set_scp(root, created)
    base = vim.tbl_deep_extend("force", base, created)
  elseif type(H.scp) == "table" then
    if #H.scp == 0 then
      vim.notify("[make_target][scp] no ssh information found; please create one", vim.log.levels.INFO)
      local created = prompt_scp_input(base, false)
      history.set_scp(root, created)
      base = vim.tbl_deep_extend("force", base, created)
    else
      base = vim.tbl_deep_extend("force", base, H.scp[#H.scp])
    end
  end

  if override_opts then
    base = vim.tbl_deep_extend("force", base, override_opts)
  end
  return base
end

local function pick_telescope(root, items, eff_cfg, on_select)
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")

  pickers
    .new({}, {
      prompt_title = string.format(
        "SCP %s@%s:%s — pick file (<C-t> for actions)",
        eff_cfg.user,
        eff_cfg.ip,
        eff_cfg.remote_dir
      ),
      finder = finders.new_table(items),
      sorter = conf.generic_sorter({}),
      attach_mappings = function(prompt_bufnr, map)
        actions.select_default:replace(function()
          local entry = action_state.get_selected_entry()
          local line = action_state.get_current_line()
          actions.close(prompt_bufnr)
          local rel = (entry and entry[1]) or line
          if rel and rel ~= "" then
            on_select(rel)
          end
        end)

        local function reopen_after(fn)
          actions.close(prompt_bufnr)
          vim.schedule(function()
            fn()
            M.pick()
          end)
        end

        local function choose_action()
          local ans = vim.trim(vim.fn.input("Action: [1] Edit SSH  [2] Edit Config  [q] Cancel > ") or "")
          if ans == "" then
            return
          end
          local c = ans:sub(1, 1):lower()
          if c == "q" then
            return
          elseif c == "1" or c == "e" or ans:match("edit%s*ssh") then
            reopen_after(M.edit_project_scp)
          elseif c == "2" or c == "c" or ans:match("edit%s*config") or ans:match("edit%s*cfg") then
            reopen_after(M.edit_project_cfg)
          end
        end

        map("i", "<C-t>", choose_action)
        map("n", "<C-t>", choose_action)
        return true
      end,
    })
    :find()
end

local function pick_fzf(items, on_select)
  local ok, fzf = pcall(require, "fzf-lua")
  if not ok then
    return false
  end
  fzf.fzf_exec(items, {
    prompt = "Select File to SCP > ",
    actions = {
      ["default"] = function(selected)
        if selected and #selected > 0 then
          on_select(selected[1])
        end
      end,
    },
  })
  return true
end

function M.pick(opts)
  opts = opts or {}
  local root = util.find_project_root(nil, config.get().root_strategy)
  if not root then
    vim.notify("[make_target][scp] project root not found", vim.log.levels.ERROR)
    return
  end

  local deploy = opts.deploy == true or vim.g.deploy == true
  local override = vim.deepcopy(opts)
  override.deploy = nil

  local eff_cfg = resolve_effective_cfg(root, override)
  if eff_cfg.enable == false then
    vim.notify("[make_target][scp] disabled in config", vim.log.levels.WARN)
    return
  end

  local items = list_artifacts(root, eff_cfg)
  if #items == 0 then
    vim.notify("[make_target][scp] no .deb or .so found under build* dirs", vim.log.levels.WARN)
    return
  end

  local function on_select(rel)
    vim.g.deploy = false
    perform_scp_async(root, rel, eff_cfg, deploy)
  end

  if eff_cfg.prefer == "fzf" or (eff_cfg.prefer == "auto" and pcall(require, "fzf-lua")) then
    if pick_fzf(items, on_select) then
      return
    end
  end
  pick_telescope(root, items, eff_cfg, on_select)
end

function M.setup(opts)
  if opts then
    config.values.scp = vim.tbl_deep_extend("force", config.values.scp, opts)
  end
end

return M
