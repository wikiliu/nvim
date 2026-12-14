local M = {}

local defaults = {
  container_name = "source_gfx",
  run_in_docker = true,
  container_shell = "bash",
  host_to_container_path = nil,
  search_depth = 2,
  search_nested = false,
  jobs = 16,
  terminal = {
    provider = "snacks",
    float = { width = 0.5, height = 0.5, row = 0.1 },
    win = { height = 12 },
    title = nil,
  },
  root_strategy = "outermost_git",
  history = { keep_builds = 3, keep_targets = 3, persist = true },
  scp = {
    enable = true,
    user = "rickliu",
    ip = nil,
    default_ip = nil,
    remote_dir = "/tmp",
    password = nil,
    prefer = "auto",
    depth_files = 6,
    keep_artifacts = 5,
    lemonade = true,
  },
}

local state = vim.deepcopy(defaults)

---Merge top-level plugin options into configuration state.
---@param opts table|nil
function M.setup(opts)
  state = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
  return state
end

---Merge SCP-specific options into configuration state without discarding user/ip/remote_dir/password.
---@param opts table|nil
function M.setup_scp(opts)
  if type(opts) ~= "table" then
    return state.scp
  end
  state.scp = vim.tbl_deep_extend("force", state.scp or vim.deepcopy(defaults.scp), opts)
  return state.scp
end

---Return the active configuration table.
---@return table
function M.get()
  return state
end

return M
