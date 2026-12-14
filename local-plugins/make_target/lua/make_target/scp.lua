local M = {}

local config = require("make_target.config")
local fs = require("make_target.fs")
local history = require("make_target.history")
local picker = require("make_target.picker")

local function scp_defaults()
  return config.get().scp or {}
end

---Build argv for executing a remote command over SSH (using sshpass if password is set).
---@param user string
---@param ip string
---@param password string|nil
---@param remote_cmd string
---@return string[]
function M.build_ssh_argv(user, ip, password, remote_cmd)
  local target = string.format("%s@%s", user, ip)
  if password and password ~= "" then
    return { "sshpass", "-p", password, "ssh", "-o", "StrictHostKeyChecking=no", target, remote_cmd }
  end
  return { "ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", target, remote_cmd }
end

---Build argv for copying a local file to remote directory via SCP.
---@param user string
---@param ip string
---@param password string|nil
---@param local_file string
---@param remote_dir string
---@return string[]
function M.build_scp_argv(user, ip, password, local_file, remote_dir)
  local dest = string.format("%s@%s:%s", user, ip, remote_dir)
  if password and password ~= "" then
    return { "sshpass", "-p", password, "scp", "-o", "StrictHostKeyChecking=no", local_file, dest }
  end
  return { "scp", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=no", local_file, dest }
end

---Return the system deploy directory for a library/driver filename, or nil if no auto-deploy rule matches.
---@param filename string
---@return string|nil
function M.deploy_dest_for(filename)
  if not filename or filename == "" then
    return nil
  end
  if filename:find("dri", 1, true) then
    return "/usr/lib/x86_64-linux-gnu/dri/"
  elseif filename:find("drm", 1, true) then
    return "/usr/lib/x86_64-linux-gnu/"
  elseif filename:find("drv", 1, true) then
    return "/usr/lib/xorg/modules/drivers/"
  end
  return nil
end

local function is_artifact(name)
  return name:match("%.deb$") ~= nil or name:match("%.so$") ~= nil or name:match("%.so%.[%d%.]+$") ~= nil
end

---List `.deb` and `.so*` artifacts inside `build*` directories under `root`, ordered with recent items first.
---@param root string
---@param depth_files integer|nil
---@return string[]
function M.list_artifacts(root, depth_files)
  local eff_depth = depth_files or scp_defaults().depth_files or 6
  local norm_root = fs.realpath(root):gsub("/+$", "")
  local files, seen = {}, {}

  for _, bdir in ipairs(fs.find_build_dirs(norm_root, { search_nested = false })) do
    fs.scan_files(bdir, eff_depth, function(full, name)
      if is_artifact(name) then
        local rp = fs.realpath(full)
        if not seen[rp] then
          seen[rp] = true
          table.insert(files, rp)
        end
      end
    end)
  end
  table.sort(files)

  local prefix = norm_root .. "/"
  local rel = {}
  for _, p in ipairs(files) do
    local r = (p:sub(1, #prefix) == prefix) and p:sub(#prefix + 1) or p
    table.insert(rel, r)
  end

  local rec = history.recent_artifacts(norm_root)
  if #rec > 0 then
    local rec_set, out = {}, {}
    for _, r in ipairs(rec) do
      rec_set[r] = true
      table.insert(out, r)
    end
    for _, r in ipairs(rel) do
      if not rec_set[r] then
        table.insert(out, r)
      end
    end
    return out
  end
  return rel
end

local function lemonade_copy_async(eff_cfg, name)
  if not eff_cfg.lemonade or not name or name == "" then
    return
  end
  if vim.fn.executable("lemonade") == 1 then
    vim.system({ "lemonade", "copy", name }, { detach = true })
  end
end

local function open_status_float(rel)
  local text = "[make_target][scp] transferring: " .. rel .. " ..."
  local width = math.min(80, #text)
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
  return function()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
    if vim.api.nvim_buf_is_valid(buf) then
      pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
  end
end

---Asynchronously create remote dir, transfer artifact via SCP, optionally deploy as root, and notify.
---@param root string
---@param rel string
---@param eff_cfg table
---@param deploy boolean|nil
function M.perform_async(root, rel, eff_cfg, deploy)
  local full = fs.join(root, rel)
  local filename = vim.fn.fnamemodify(full, ":t")
  local close_float = open_status_float(rel)

  local function finish_success(deployed)
    close_float()
    lemonade_copy_async(eff_cfg, filename)
    history.touch_artifact(root, rel)
    local action_label = deployed and "transferred & deployed" or "transferred"
    vim.notify(
      string.format(
        "[make_target][scp] %s: %s -> %s@%s:%s",
        action_label,
        rel,
        eff_cfg.user,
        eff_cfg.ip,
        eff_cfg.remote_dir
      )
    )
  end

  local function fail(msg)
    close_float()
    vim.notify(msg, vim.log.levels.ERROR)
  end

  local mkdir_argv =
    M.build_ssh_argv(eff_cfg.user, eff_cfg.ip, eff_cfg.password, string.format("mkdir -p %q", eff_cfg.remote_dir))

  vim.system(
    mkdir_argv,
    { text = true },
    vim.schedule_wrap(function()
      local scp_argv = M.build_scp_argv(eff_cfg.user, eff_cfg.ip, eff_cfg.password, full, eff_cfg.remote_dir)
      vim.system(
        scp_argv,
        { text = true },
        vim.schedule_wrap(function(scp_res)
          if scp_res.code ~= 0 then
            return fail(string.format("[make_target][scp] failed: %s", rel))
          end

          local dest = deploy and M.deploy_dest_for(filename) or nil
          if not dest then
            return finish_success(false)
          end

          local remote_file = string.format("%s/%s", eff_cfg.remote_dir, filename)
          local mv_argv =
            M.build_ssh_argv("root", eff_cfg.ip, eff_cfg.password, string.format("mv %q %q", remote_file, dest))
          vim.system(
            mv_argv,
            { text = true },
            vim.schedule_wrap(function(mv_res)
              if mv_res.code ~= 0 then
                return fail(string.format("[make_target][scp] deploy failed: %s", rel))
              end
              finish_success(true)
            end)
          )
        end)
      )
    end)
  )
end

local function prompt_scp_input(default)
  default = default or {}
  local d = scp_defaults()
  local entry = {}

  entry.user = vim.fn.input("SCP user: ", default.user or d.user or "")
  entry.ip = vim.fn.input("SCP ip: ", default.ip or d.ip or d.default_ip or "")
  entry.remote_dir = vim.fn.input("remote_dir: ", default.remote_dir or d.remote_dir or "")

  local pwd = vim.fn.input("password (empty=SSH key): ", default.password or "")
  entry.password = pwd ~= "" and pwd or nil

  local def_lemon = default.lemonade ~= nil and default.lemonade or d.lemonade
  local en = vim.fn.input("use lemonade (y/n): ", (def_lemon ~= false) and "y" or "n") or "y"
  entry.lemonade = en:lower():sub(1, 1) == "y"

  entry.prefer = default.prefer or d.prefer or "auto"
  entry.depth_files = default.depth_files or d.depth_files or 6
  entry.keep_artifacts = default.keep_artifacts or d.keep_artifacts or 5

  return entry
end

local function edit_project(include_enable)
  local cfg = config.get()
  local root = fs.find_project_root(vim.fn.expand("%:p:h"), cfg.root_strategy)
  if not root then
    return vim.notify("[make_target][scp] project root not found", vim.log.levels.ERROR)
  end

  local H = history.load(root)
  local current = (H.scp and H.scp[1]) or {}
  local edited = prompt_scp_input(current)
  if not edited.user or edited.user == "" or not edited.ip or edited.ip == "" then
    return vim.notify("[make_target][scp] User and IP are required", vim.log.levels.WARN)
  end

  if include_enable then
    local cur_en = (scp_defaults().enable ~= false) and "y" or "n"
    local en = vim.fn.input("enable (y/n): ", cur_en) or "y"
    edited.enable = en:lower():sub(1, 1) == "y"
  end

  history.set_scp(root, edited)
  config.setup_scp(edited)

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
end

---Interactively edit project-local SCP target settings.
function M.edit_project_scp()
  edit_project(false)
end

---Interactively edit project-local SCP target settings including enable flag.
function M.edit_project_cfg()
  edit_project(true)
end

local function resolve_effective_scp(root, overrides)
  local eff = vim.deepcopy(scp_defaults())
  local file_exists = history.exists(root)
  local H = history.load(root)

  if not file_exists then
    vim.notify("[make_target][scp] no ssh information found for this project; please create one", vim.log.levels.INFO)
    local created = prompt_scp_input()
    history.set_scp(root, created)
    eff = vim.tbl_deep_extend("force", eff, created)
  elseif H.scp ~= nil then
    if #H.scp == 0 then
      vim.notify("[make_target][scp] no ssh information found; please create one", vim.log.levels.INFO)
      local created = prompt_scp_input()
      history.set_scp(root, created)
      eff = vim.tbl_deep_extend("force", eff, created)
    else
      local last = H.scp[#H.scp]
      if last then
        eff = vim.tbl_deep_extend("force", eff, last)
      end
    end
  end

  for k, v in pairs(overrides or {}) do
    if k ~= "deploy" and v ~= nil then
      eff[k] = v
    end
  end
  eff.ip = eff.ip or eff.default_ip
  return eff
end

---Open an artifact picker and transfer the chosen build artifact via SCP.
---@param overrides { user?: string, ip?: string, remote_dir?: string, password?: string, deploy?: boolean }|nil
function M.pick(overrides)
  local d = scp_defaults()
  if d.enable == false then
    return vim.notify("[make_target][scp] disabled in config", vim.log.levels.WARN)
  end

  local cfg = config.get()
  local root = fs.find_project_root(vim.fn.expand("%:p:h"), cfg.root_strategy)
  if not root then
    return vim.notify("[make_target][scp] project root not found", vim.log.levels.ERROR)
  end

  local eff = resolve_effective_scp(root, overrides)
  if not eff.ip or eff.ip == "" then
    return vim.notify("[make_target][scp] SCP target IP is not set", vim.log.levels.WARN)
  end

  local items = M.list_artifacts(root, eff.depth_files)
  if #items == 0 then
    return vim.notify("[make_target][scp] no .deb or .so found under build* dirs", vim.log.levels.WARN)
  end

  local deploy = overrides and overrides.deploy == true or false
  picker.pick({
    title = string.format("SCP %s@%s:%s  [Enter] select | [C-t] edit", eff.user, eff.ip, eff.remote_dir),
    prompt = "Select File to SCP",
    items = items,
    initial_focus = "input",
    disable_alt_t = true,
    actions = {
      ["<C-t>"] = {
        name = "edit_config",
        close_first = true,
        fn = function()
          M.edit_project_scp()
        end,
      },
    },
    on_confirm = function(rel)
      M.perform_async(root, rel, eff, deploy)
    end,
  })
end

---Configure SCP defaults.
---@param opts table|nil
function M.setup(opts)
  config.setup_scp(opts)
end

return M
