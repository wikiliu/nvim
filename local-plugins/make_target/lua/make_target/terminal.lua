local M = {}

local config = require("make_target.config")

local function get_snacks()
  local ok, snacks = pcall(require, "snacks")
  if ok and snacks and snacks.terminal then
    return snacks
  end
  return nil
end

---Return the default terminal title derived from the configured container name.
---@return string
function M.default_title()
  local cfg = config.get()
  local cname = (cfg.container_name or "container"):gsub("_", "")
  return "in_docker_" .. cname
end

local function float_geom()
  local cfg = config.get()
  local f = (cfg.terminal and cfg.terminal.float) or {}
  local wr = f.width or 0.5
  local hr = f.height or 0.5
  local yr = f.row or 0.1
  local width = math.max(20, math.floor(vim.o.columns * wr))
  local height = math.max(5, math.floor(vim.o.lines * hr))
  local row = math.max(0, math.floor((vim.o.lines - height) * yr))
  local col = math.max(0, math.floor((vim.o.columns - width) / 2))
  return width, height, row, col
end

local function attach_on_exit(bufnr, on_exit)
  if type(on_exit) ~= "function" then
    return
  end
  if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
    vim.api.nvim_create_autocmd("TermClose", {
      buffer = bufnr,
      once = true,
      callback = function()
        local code = tonumber(vim.v.event.status) or 0
        pcall(on_exit, code)
      end,
    })
  end
end

---Open a native floating terminal running `cmd` in `cwd`.
---@param cmd string
---@param cwd string
---@param opts table|nil
function M.open_native(cmd, cwd, opts)
  local cfg = config.get()
  local width, height, row, col = float_geom()
  if opts and opts.width then
    width = math.max(20, math.floor(vim.o.columns * opts.width))
    col = math.max(0, math.floor((vim.o.columns - width) / 2))
  end
  if opts and opts.height then
    height = math.max(5, math.floor(vim.o.lines * opts.height))
    row = math.max(0, math.floor((vim.o.lines - height) / 2))
  end

  local title = (opts and opts.title) or (cfg.terminal and cfg.terminal.title) or M.default_title()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = row,
    col = col,
    border = "rounded",
    title = title,
    title_pos = "center",
  })

  vim.api.nvim_buf_call(buf, function()
    vim.fn.termopen(cmd, {
      cwd = cwd,
      on_exit = function(_, code, _)
        if opts and type(opts.on_exit) == "function" then
          pcall(opts.on_exit, code)
        end
      end,
    })
    vim.cmd("startinsert")
  end)

  vim.schedule(function()
    pcall(vim.cmd, "startinsert")
  end)
end

---Open a terminal (Snacks bottom split by default, or native fallback) running `cmd`.
---@param cmd string
---@param cwd string
---@param opts table|nil
function M.open(cmd, cwd, opts)
  local cfg = config.get()
  local provider = (cfg.terminal and cfg.terminal.provider) or "snacks"
  local snacks = (provider == "snacks") and get_snacks() or nil

  if snacks then
    local title = (opts and opts.title) or (cfg.terminal and cfg.terminal.title) or M.default_title()
    local term = snacks.terminal.open(cmd, {
      cwd = cwd,
      win = {
        position = "bottom",
        height = (cfg.terminal and cfg.terminal.win and cfg.terminal.win.height) or 12,
        border = "rounded",
        title = title,
        title_pos = "center",
      },
      start_insert = true,
      auto_insert = true,
      auto_close = false,
    })

    if term and term.win and vim.api.nvim_win_is_valid(term.win) then
      vim.schedule(function()
        if vim.api.nvim_win_is_valid(term.win) then
          vim.api.nvim_set_current_win(term.win)
          pcall(vim.cmd, "startinsert")
        end
      end)
    end

    if opts and opts.on_exit and term then
      attach_on_exit(term.buf or term.bufnr, opts.on_exit)
    end
    return
  end

  if provider ~= "native" then
    vim.notify("[make_target] snacks terminal unavailable, using native terminal", vim.log.levels.WARN)
  end
  M.open_native(cmd, cwd, opts)
end

---Open a floating terminal (Snacks float if available, else native float).
---@param cmd string
---@param cwd string
---@param opts table|nil
function M.open_float(cmd, cwd, opts)
  opts = opts or {}
  local snacks = get_snacks()
  if snacks then
    snacks.terminal.open(cmd, {
      cwd = cwd,
      win = {
        position = "float",
        width = opts.width or 0.98,
        height = opts.height or 0.96,
        border = "rounded",
        title = opts.title or M.default_title(),
        title_pos = "center",
      },
    })
    return
  end
  M.open_native(cmd, cwd, opts)
end

return M
