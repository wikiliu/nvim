-- Example spec file — disabled. To enable, comment out the early return below.
if true then return {} end

-- every spec file under the "plugins" directory will be loaded automatically by lazy.nvim
--
-- In your plugin files, you can:
-- * add extra plugins
-- * disable/enabled LazyVim plugins
-- * override the configuration of LazyVim plugins
return {
  {
    "lewis6991/gitsigns.nvim",
    enabled = true,
  },
  { "kkharji/sqlite.lua" },
  { "nvim-lua/plenary.nvim", branch = "master" },
  {
    "princejoogie/dir-telescope.nvim",
    -- telescope.nvim is a required dependency
    dependencies = { "nvim-telescope/telescope.nvim" },
    cmd = { "FileInDirectory", "DirGrep" },
    config = function()
      require("dir-telescope").setup({
        hidden = true,
        no_ignore = false,
        show_preview = true,
      })
    end,
  },
}
