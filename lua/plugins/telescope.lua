return {
  {
    "nvim-telescope/telescope.nvim",
    cmd = "Telescope",
    dependencies = {
      "nvim-telescope/telescope-live-grep-args.nvim",
      { "nvim-telescope/telescope-fzf-native.nvim", enabled = vim.fn.executable("make") == 1, build = "make" },
      "princejoogie/dir-telescope.nvim",
    },
    keys = {
      {
        "<leader>fp",
        function()
          require("telescope.builtin").find_files({ cwd = require("lazy.core.config").options.root })
        end,
        desc = "Find Plugin File",
      },
    },
    opts = function(_, opts)
      local actions = require("telescope.actions")
      local lga_actions = require("telescope-live-grep-args.actions")

      opts.defaults = vim.tbl_deep_extend("force", opts.defaults or {}, {
        git_worktrees = vim.g.git_worktrees,
        path_display = { "truncate" },
        layout_strategy = "horizontal",
        sorting_strategy = "ascending",
        winblend = 0,
        layout_config = {
          horizontal = { prompt_position = "top", preview_width = 0.55 },
          vertical = { mirror = false },
          width = 0.87,
          height = 0.80,
          preview_cutoff = 120,
        },
        mappings = {
          i = {
            ["<C-n>"] = actions.cycle_history_next,
            ["<C-p>"] = actions.cycle_history_prev,
            ["<C-j>"] = actions.move_selection_next,
            ["<C-k>"] = actions.move_selection_previous,
            ["<A-g>"] = lga_actions.quote_prompt(),
            ["<A-i>"] = lga_actions.quote_prompt({ postfix = " --iglob " }),
          },
          n = {
            q = actions.close,
          },
        },
      })

      local telescope = require("telescope")
      pcall(telescope.load_extension, "live_grep_args")
      pcall(telescope.load_extension, "bookmarks")
      pcall(telescope.load_extension, "dir")
      return opts
    end,
  },
}
