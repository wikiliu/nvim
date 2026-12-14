-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`

local user_augroup = vim.api.nvim_create_augroup("user_config_autocmds", { clear = true })

-- Enable autoformat for lua files
vim.api.nvim_create_autocmd("FileType", {
  group = user_augroup,
  pattern = { "lua" },
  callback = function()
    vim.b.autoformat = true
  end,
})

-- Restore per-project search directory history (autocmds.lua runs on VeryLazy, after VimEnter)
vim.schedule(function()
  require("utils.select-dir").load_dir()
end)

vim.api.nvim_create_autocmd("VimLeave", {
  group = user_augroup,
  callback = function()
    require("utils.select-dir").save_dir()
  end,
})

-- Format only git-changed hunks in the current buffer
vim.api.nvim_create_user_command("DiffFormatFile", function()
  local filepath = vim.fn.expand("%:p")
  if filepath == "" then
    vim.notify("DiffFormatFile: current buffer has no file path", vim.log.levels.WARN)
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  local diff_output = vim.fn.system({ "git", "diff", "--unified=0", "--", filepath })
  if vim.v.shell_error ~= 0 then
    vim.notify("DiffFormatFile: git diff failed", vim.log.levels.ERROR)
    return
  end

  local ranges = {}
  for line in diff_output:gmatch("[^\n\r]+") do
    if line:find("^@@") then
      local start_str, count_str = line:match("%+(%d+),?(%d*)")
      local first = tonumber(start_str)
      local count = count_str ~= "" and tonumber(count_str) or 1
      if first and count > 0 then
        table.insert(ranges, {
          start = { first, 0 },
          ["end"] = { first + count - 1, 0 },
        })
      end
    end
  end

  if #ranges == 0 then
    vim.notify("DiffFormatFile: no changed lines to format", vim.log.levels.INFO)
    return
  end

  local conform = require("conform")
  for i = #ranges, 1, -1 do
    conform.format({
      bufnr = bufnr,
      range = ranges[i],
    })
  end
end, { desc = "Format git-changed lines in current file" })

-- Load project-local Neovim config if present
local local_config = vim.fn.getcwd() .. "/.vscode/.nvim.lua"
if vim.fn.filereadable(local_config) == 1 then
  dofile(local_config)
end
