local M = {}

M.defaults = {
  container_name = "source_gfx",
  run_in_docker = true,
  container_shell = "bash",
  host_to_container_path = nil,
  search_depth = 2,
  search_nested = false,
  jobs = 16,
  terminal = {
    provider = "toggleterm",
    float = { width = 0.5, height = 0.5, row = 0.1 },
    title = nil, -- default: "in_docker_" .. container_name:gsub("_", "")
  },
  root_strategy = "outermost_git", -- "outermost_git" | "nearest_git"
  history = {
    keep_builds = 3,
    keep_targets = 3,
    persist = true,
  },
  scp = {
    enable = true,
    user = "rickliu",
    ip = "127.0.0.1",
    default_ip = nil,
    remote_dir = "/tmp",
    password = nil, -- nil/empty => SSH key
    prefer = "auto", -- "fzf" | "telescope" | "auto"
    depth_files = 6,
    keep_artifacts = 5,
    lemonade = true,
  },
}

M.values = vim.deepcopy(M.defaults)

function M.setup(opts)
  M.values = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  return M.values
end

function M.get()
  return M.values
end

function M.get_scp()
  return M.values.scp
end

return M
