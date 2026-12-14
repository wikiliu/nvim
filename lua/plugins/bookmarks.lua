return {
  "ten3roberts/bookmarks.nvim",
  branch = "feat-scoped-bookmarks",
  event = "VeryLazy",
  config = function()
    require("bookmarks").setup({
      sign_priority = 8,
      save_file = ".bookmarks",
      scoped = true,
      keywords = {
        ["@t"] = "☑️ ",
        ["@w"] = "⚠️ ",
        ["@f"] = "⛏ ",
        ["@n"] = " ",
      },
    })
    if package.loaded["telescope"] then
      pcall(require("telescope").load_extension, "bookmarks")
    end
  end,
}
