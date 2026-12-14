-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

local map = vim.keymap.set

local function get_base_search_dir()
  local dir = vim.g.base_search_dir
  if dir == nil or dir == "" then
    dir = require("utils.select-dir").load_dir()
  end
  return dir
end

-- Terminal
map("n", "<F7>", '<Cmd>execute v:count . "ToggleTerm"<CR>', { desc = "Term with border" })
map("t", "<F7>", "<Cmd>ToggleTerm<CR>", { desc = "Term with border" })
map("i", "<F7>", "<Esc><Cmd>ToggleTerm<CR>", { desc = "Term with border" })
map("n", "<leader><F7>", "<cmd>ToggleTerm size=10 direction=horizontal<cr>", { desc = "Term horizontal" })

-- Tasks & Formatting
map("n", "<leader>or", "<cmd>OverseerRun<cr>", { desc = "Overseer Run Task" })
map("n", "<leader>df", "<cmd>DiffFormatFile<cr>", { desc = "Diff format file" })

-- Clipboard & Editing
map("n", "<leader>cp", function()
  vim.fn.setreg("+", vim.fn.expand("%:p"))
end, { desc = "Copy full path to clipboard" })
map("i", "jj", "<Esc>", { desc = "Exit insert mode" })

-- Telescope & Directory Search
map("n", "<leader>fi", function()
  local dir = get_base_search_dir()
  local word_under_cursor = vim.fn.expand("<cword>")
  require("telescope").extensions.live_grep_args.live_grep_args({
    default_text = word_under_cursor,
    search_dirs = dir and { dir } or nil,
    postfix = "--fixed-strings",
  })
end, { desc = "Find cursor word in path folder" })

map("n", "<leader>fI", function()
  local dir = get_base_search_dir()
  require("telescope").extensions.live_grep_args.live_grep_args({
    search_dirs = dir and { dir } or nil,
    postfix = "--fixed-strings",
  })
end, { desc = "Find word in path folder" })

map("n", "<leader>fg", function()
  require("telescope").extensions.live_grep_args.live_grep_args()
end, { desc = "Grep args" })
map("n", "<leader>fd", "<cmd>Telescope dir live_grep<CR>", { desc = "Grep in directory" })
map("n", "<leader>fD", "<cmd>FileInDirectory<CR>", { desc = "File in directory" })
map("n", "<leader>fM", "<cmd>Telescope bookmarks list<CR>", { desc = "List bookmarks" })
map("n", "<leader>f<CR>", function()
  require("telescope.builtin").resume()
end, { desc = "Resume previous search" })

map("v", "<C-f>", function()
  local dir = get_base_search_dir()
  local _, ls, cs = unpack(vim.fn.getpos("v"))
  local _, le, ce = unpack(vim.fn.getpos("."))

  ls, le = math.min(ls, le), math.max(ls, le)
  cs, ce = math.min(cs, ce), math.max(cs, ce)
  local word_under_cursor = vim.api.nvim_buf_get_text(0, ls - 1, cs - 1, le - 1, ce, {})
  word_under_cursor = word_under_cursor[1] or ""
  require("telescope.builtin").live_grep({
    postfix = "  --regexp ",
    default_text = word_under_cursor,
    search_dirs = dir and { dir } or nil,
  })
end, { desc = "Find visual word in path folder" })

map({ "n", "i", "t" }, "<C-f>", function()
  local dir = get_base_search_dir()
  require("telescope").extensions.live_grep_args.live_grep_args({
    search_dirs = dir and { dir } or nil,
    postfix = "--fixed-strings",
  })
end, { desc = "Find word in path folder" })

-- Search Base Directory Management
map("n", "<F2>", function()
  local dir = get_base_search_dir()
  vim.notify(dir or "Null", vim.log.levels.INFO, { title = "base search dir" })
end, { desc = "Show search base directory" })

map("n", "<leader><F2>", function()
  require("utils.select-dir").get_dirs()
end, { desc = "Modify search base directory" })

map("n", "[<F2>", function()
  require("utils.select-dir").move_prev()
end, { desc = "Prev search directory" })

map("n", "]<F2>", function()
  require("utils.select-dir").move_next()
end, { desc = "Next search directory" })

map("n", "<leader>f<F2>", function()
  require("utils.select-dir").dir_history()
end, { desc = "History of search directory" })

-- Bookmarks
map("n", "mm", function()
  require("bookmarks").bookmark_toggle()
end, { desc = "Add or remove bookmark at current line" })
map("n", "mc", function()
  require("bookmarks").bookmark_clean()
end, { desc = "Clean all marks in local buffer" })
map("n", "mi", function()
  require("bookmarks").bookmark_ann()
end, { desc = "Add or edit mark annotation at current line" })
map("n", "mn", function()
  require("bookmarks").bookmark_next()
end, { desc = "Jump to next mark in local buffer" })
map("n", "mp", function()
  require("bookmarks").bookmark_prev()
end, { desc = "Jump to previous mark in local buffer" })
map("n", "ml", function()
  require("bookmarks").bookmark_list()
end, { desc = "Show marked file list in quickfix window" })

-- Copilot
map("n", "<leader>ch", "<cmd>Copilot panel hide<CR>", { desc = "Copilot panel hide" })
map("n", "<leader>co", "<cmd>Copilot panel<CR>", { desc = "Copilot panel" })
