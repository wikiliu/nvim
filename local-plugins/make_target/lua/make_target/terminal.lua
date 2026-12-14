local config = require("make_target.config")

local M = {}

local function ensure_toggleterm_loaded()
  local ok_lazy, lazy = pcall(require, "lazy")
  if ok_lazy then
    pcall(lazy.load, { plugins = { "toggleterm.nvim" } })
  end
  local ok, tt = pcall(require, "toggleterm.terminal")
  if not ok then
    return false, nil
  end
  return true, tt
end

function M.default_title()
  local cfg = config.get()
  local cname = (cfg.container_name or "container"):gsub("_", "")
  return "in_docker_" .. cname
end

local function float_geom(float_override)
  local cfg = config.get()
  local base = (cfg.terminal and cfg.terminal.float) or {}
  local f = float_override and vim.tbl_extend("force", base, float_override) or base

  local wr = f.width or 0.5
  local hr = f.height or 0.5
  local yr = f.row or 0.1
  local width = math.max(20, math.floor(vim.o.columns * wr))
  local height = math.max(5, math.floor(vim.o.lines * hr))
  local row = math.max(0, math.floor((vim.o.lines - height) * yr))
  local col = math.max(0, math.floor((vim.o.columns - width) / 2))
  return width, height, row, col
end

local function open_native(cmd, cwd, opts)
  local cfg = config.get()
  local width, height, row, col = float_geom(opts and opts.float)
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
    vim.fn.jobstart(cmd, {
      term = true,
      cwd = cwd,
      on_exit = function(_, code, _)
        if opts and type(opts.on_exit) == "function" then
          vim.schedule(function()
            pcall(opts.on_exit, code)
          end)
        end
      end,
    })
    vim.cmd("startinsert")
  end)

  vim.schedule(function()
    pcall(vim.cmd, "startinsert")
  end)
end

function M.open(cmd, cwd, opts)
  opts = opts or {}
  local cfg = config.get()
  local provider = opts.provider or (cfg.terminal and cfg.terminal.provider) or "toggleterm"

  if provider == "toggleterm" then
    local ok, tt = ensure_toggleterm_loaded()
    if ok then
      local width, height, row, col = float_geom(opts.float)
      local title = opts.title or (cfg.terminal and cfg.terminal.title) or M.default_title()
      local term = tt.Terminal:new({
        cmd = cmd,
        dir = cwd,
        direction = "float",
        close_on_exit = false,
        start_in_insert = true,
        hidden = false,
        float_opts = {
          border = "rounded",
          width = width,
          height = height,
          row = row,
          col = col,
          title = title,
          title_pos = "center",
        },
        on_open = function()
          pcall(vim.cmd, "startinsert")
          vim.schedule(function()
            pcall(vim.cmd, "startinsert")
          end)
        end,
      })
      term:open()

      if type(opts.on_exit) == "function" then
        local bufnr = term.bufnr
        if bufnr and vim.api.nvim_buf_is_valid(bufnr) then
          vim.api.nvim_create_autocmd("TermClose", {
            buffer = bufnr,
            once = true,
            callback = function()
              local code = tonumber(vim.v.event.status) or 0
              vim.schedule(function()
                pcall(opts.on_exit, code)
              end)
            end,
          })
        end
      end
      return
    else
      vim.notify("[make_target] toggleterm not available, falling back to native terminal", vim.log.levels.WARN)
    end
  end

  open_native(cmd, cwd, opts)
end

return M
