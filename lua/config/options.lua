-- Options are automatically loaded before lazy.nvim startup
-- Default options that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua
-- Add any additional options here

vim.opt.hidden = false
vim.g.lazyvim_picker = "telescope"
vim.g.lazyvim_cmp = "nvim-cmp"
vim.g.clipboard = {
  name = "lemonade",
  copy = {
    ["+"] = { "lemonade", "copy" },
    ["*"] = { "lemonade", "copy" },
  },
  paste = {
    ["+"] = { "lemonade", "paste" },
    ["*"] = { "lemonade", "paste" },
  },
  cache_enabled = 0,
}

vim.opt.shiftwidth = 4
vim.o.pumblend = 0
vim.g.autoformat = false
vim.o.clipboard = "unnamedplus"
vim.opt.signcolumn = "yes"
