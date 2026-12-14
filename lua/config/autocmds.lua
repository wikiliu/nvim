-- Autocmds are automatically loaded on the VeryLazy event
-- Default autocmds that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua
--
-- Add any additional autocmds here
-- with `vim.api.nvim_create_autocmd`
--
-- Or remove existing autocmds by their group name (which is prefixed with `lazyvim_` for the defaults)
-- e.g. vim.api.nvim_del_augroup_by_name("lazyvim_wrap_spell")

local lua_format_group = vim.api.nvim_create_augroup("user_lua_autoformat", { clear = true })
-- Enable autoformat for lua files
vim.api.nvim_create_autocmd("FileType", {
  group = lua_format_group,
  pattern = { "lua" },
  callback = function()
    vim.b.autoformat = true
  end,
})

local select_dir_group = vim.api.nvim_create_augroup("user_select_dir_history", { clear = true })
vim.api.nvim_create_autocmd("User", {
  group = select_dir_group,
  pattern = "VeryLazy",
  once = true,
  callback = function()
    require("utils.select-dir").load_dir()
  end,
})
vim.api.nvim_create_autocmd("VimLeavePre", {
  group = select_dir_group,
  callback = function()
    require("utils.select-dir").save_dir()
  end,
})

vim.api.nvim_create_user_command("DiffFormatFile", function()
  local filepath = vim.api.nvim_buf_get_name(0)
  if filepath == "" then
    return vim.notify("Current buffer has no file path", vim.log.levels.WARN)
  end

  local diff_lines = vim.fn.systemlist({ "git", "diff", "--unified=0", "--", filepath })
  if vim.v.shell_error ~= 0 then
    return vim.notify("git diff failed for current file", vim.log.levels.ERROR)
  end

  local line_count = vim.api.nvim_buf_line_count(0)
  local ranges = {}
  for _, line in ipairs(diff_lines) do
    local header = line:match("^@@ [^@]+ %+([^ ]+) @@")
    if header then
      local start_str, count_str = header:match("^(%d+),(%d+)$")
      local first = tonumber(start_str or header:match("^(%d+)$"))
      local count = count_str and tonumber(count_str) or 1
      if first and count > 0 then
        local start_line = math.max(1, math.min(first, line_count))
        local end_line = math.max(start_line, math.min(first + count - 1, line_count))
        table.insert(ranges, {
          start = { start_line, 0 },
          ["end"] = { end_line, 0 },
        })
      end
    end
  end

  if #ranges == 0 then
    return vim.notify("No changed lines to format", vim.log.levels.INFO)
  end

  -- Format from bottom to top so earlier edits do not shift later hunk line numbers.
  local format = require("conform").format
  for i = #ranges, 1, -1 do
    format({ bufnr = 0, range = ranges[i] })
  end
end, { desc = "Format changed lines in current file" })

-- Safely load project-local config if present
local local_config = (vim.uv or vim.loop).cwd() .. "/.vscode/.nvim.lua"
if vim.fn.filereadable(local_config) == 1 then
  local ok, err = pcall(dofile, local_config)
  if not ok then
    vim.notify("Failed to load " .. local_config .. ": " .. tostring(err), vim.log.levels.ERROR)
  end
end

-- Fix low-contrast ANSI terminal colors and float background under murphy
local murphy_terminal_palette = {
  [0] = "#1c1c1c",
  [1] = "#ff6b6b",
  [2] = "#2dd4bf",
  [3] = "#ffd43b",
  [4] = "#74c0fc",
  [5] = "#da77f2",
  [6] = "#66d9e8",
  [7] = "#dee2e6",
  [8] = "#9099a6",
  [9] = "#ff8787",
  [10] = "#5eead4",
  [11] = "#ffe066",
  [12] = "#91a7ff",
  [13] = "#e599f7",
  [14] = "#99e9f2",
  [15] = "#ffffff",
}

local function apply_murphy_terminal_winhighlight(win)
  if not vim.api.nvim_win_is_valid(win) then
    return
  end
  local buf = vim.api.nvim_win_get_buf(win)
  if vim.bo[buf].buftype ~= "terminal" then
    return
  end
  vim.api.nvim_win_call(win, function()
    vim.opt_local.winhighlight:append({
      Normal = "MurphyTermNormal",
      NormalFloat = "MurphyTermNormal",
      NormalNC = "MurphyTermNormal",
    })
  end)
end

local function apply_murphy_terminal_colors()
  if vim.g.colors_name ~= "murphy" then
    return
  end
  for i = 0, 15 do
    vim.g["terminal_color_" .. i] = murphy_terminal_palette[i]
  end
  vim.api.nvim_set_hl(0, "MurphyTermNormal", { bg = "#1c1c1c", fg = "#e6e6e6" })
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    apply_murphy_terminal_winhighlight(win)
  end
end

local murphy_term_group = vim.api.nvim_create_augroup("murphy_terminal_colors", { clear = true })

vim.api.nvim_create_autocmd("ColorScheme", {
  group = murphy_term_group,
  pattern = "murphy",
  callback = apply_murphy_terminal_colors,
})

vim.api.nvim_create_autocmd({ "TermOpen", "BufWinEnter" }, {
  group = murphy_term_group,
  callback = function()
    if vim.g.colors_name ~= "murphy" then
      return
    end
    apply_murphy_terminal_winhighlight(vim.api.nvim_get_current_win())
  end,
})

apply_murphy_terminal_colors()
