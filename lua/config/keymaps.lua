-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

local function toggle_bottom_term(height)
  Snacks.terminal.toggle(nil, { win = { position = "bottom", height = height } })
end

vim.keymap.set({ "n", "t" }, "<F7>", function()
  toggle_bottom_term(12)
end, { desc = "Terminal bottom" })
vim.keymap.set("i", "<F7>", "<Esc>", { remap = true })
vim.keymap.set("n", "<leader><F7>", function()
  toggle_bottom_term(10)
end, { desc = "Term horizontal" })

-- Optional: Ctrl-/ to toggle terminal at bottom (some terminals map Ctrl-/ as <C-_>)
vim.keymap.set({ "n", "t" }, "<C-_>", function()
  toggle_bottom_term(12)
end, { desc = "Terminal bottom" })

vim.keymap.set("n", "<leader>or", "<cmd>OverseerRun<cr>", { desc = "Overseer Run Task" })
vim.keymap.set("n", "<leader>df", "<cmd>DiffFormatFile<cr>", { desc = "Diff format File" })

vim.keymap.set("n", "<leader>cp", function()
  vim.fn.setreg("+", vim.fn.expand("%:p"))
end, { desc = "Copy full path to clipboard" })

vim.keymap.set("n", "<leader>fi", function()
  Snacks.picker.grep({
    search = vim.fn.expand("<cword>"),
    cwd = require("utils.select-dir").get_base_dir(),
  })
end, { desc = "Find cursor word in path folder" })

vim.keymap.set("n", "<leader>fI", function()
  Snacks.picker.grep({
    cwd = require("utils.select-dir").get_base_dir(),
  })
end, { desc = "Find word in path folder" })

vim.keymap.set("n", "<leader>fg", function()
  Snacks.picker.grep()
end, { desc = "Grep args" })

vim.keymap.set("n", "<leader>fd", function()
  local dir = vim.fn.input("Grep in directory: ", vim.fn.getcwd() .. "/", "dir")
  if dir ~= "" then
    Snacks.picker.grep({ cwd = dir })
  end
end, { desc = "Grep in directory" })

vim.keymap.set("n", "<leader>fD", function()
  local dir = vim.fn.input("Directory: ", vim.fn.getcwd() .. "/", "dir")
  if dir ~= "" then
    Snacks.picker.files({ cwd = dir })
  end
end, { desc = "File in directory" })

vim.keymap.set("n", "<leader>fM", function()
  Snacks.picker.todo()
end, { desc = "List bookmarks" })

vim.keymap.set(
  "n",
  "mm",
  "<cmd>lua require('bookmarks').bookmark_toggle()<cr>",
  { desc = "add or remove bookmark at current line" }
)
vim.keymap.set(
  "n",
  "mc",
  "<cmd>lua require('bookmarks').bookmark_clean()<cr>",
  { desc = "clean all marks in local buffer" }
)
vim.keymap.set(
  "n",
  "mi",
  "<cmd>lua require('bookmarks').bookmark_ann()<cr>",
  { desc = "add or edit mark annotation at current line" }
)
vim.keymap.set(
  "n",
  "mn",
  "<cmd>lua require('bookmarks').bookmark_next()<cr>",
  { desc = "jump to next mark in local buffer" }
)
vim.keymap.set(
  "n",
  "mp",
  "<cmd>lua require('bookmarks').bookmark_prev()<cr>",
  { desc = "jump to previous mark in local buffer" }
)
vim.keymap.set(
  "n",
  "ml",
  "<cmd>lua require('bookmarks').bookmark_list()<cr>",
  { desc = "show marked file list in quickfix window" }
)

vim.keymap.set("n", "<F2>", function()
  local select_dir = require("utils.select-dir")
  local base_search_dir = select_dir.get_base_dir()
  local display = base_search_dir and select_dir.to_relative_path(base_search_dir) or "Null"
  vim.notify(display, vim.log.levels.INFO, { title = "Base Search Dir" })
end, { desc = "show search base directory" })

vim.keymap.set("n", "<leader><F2>", function()
  require("utils.select-dir").get_dirs()
end, { desc = "modified search base directory" })

vim.keymap.set("n", "[<F2>", function()
  require("utils.select-dir").move_prev()
end, { desc = "Prev of search directory" })

vim.keymap.set("n", "]<F2>", function()
  require("utils.select-dir").move_next()
end, { desc = "Next of search directory" })

vim.keymap.set("n", "<leader>f<F2>", function()
  require("utils.select-dir").dir_history()
end, { desc = "History of search directory" })

vim.keymap.set("v", "<C-f>", function()
  local _, ls, cs = unpack(vim.fn.getpos("v"))
  local _, le, ce = unpack(vim.fn.getpos("."))

  ls, le = math.min(ls, le), math.max(ls, le)
  cs, ce = math.min(cs, ce), math.max(cs, ce)
  local text = vim.api.nvim_buf_get_text(0, ls - 1, cs - 1, le - 1, ce, {})
  Snacks.picker.grep({
    search = text[1] or "",
    cwd = require("utils.select-dir").get_base_dir(),
  })
end, { desc = "Find visual word in path folder" })

vim.keymap.set("i", "jj", "<Esc>", { noremap = true })
vim.keymap.set("n", "<leader>f<CR>", function()
  Snacks.picker.resume()
end, { desc = "Resume previous search" })

vim.keymap.set({ "n", "i", "t" }, "<C-f>", function()
  Snacks.picker.grep({
    cwd = require("utils.select-dir").get_base_dir(),
  })
end, { desc = "Find word in path folder" })
