return {
  {
    "neovim/nvim-lspconfig",
    dependencies = {
      "jose-elias-alvarez/typescript.nvim",
    },
    opts = {
      servers = {
        tsserver = {},
      },
      setup = {
        clangd = function(_, opts)
          opts.root_markers = {
            ".git",
            "compile_commands.json",
            "compile_flags.txt",
            "configure.ac",
            "Makefile",
            "configure.in",
            "config.h.in",
            "meson.build",
            "meson_options.txt",
            "build.ninja",
          }
          opts.capabilities = opts.capabilities or {}
          opts.capabilities.offsetEncoding = { "utf-16" }
          opts.cmd = opts.cmd or { "clangd" }

          local in_git_repo = vim.fs.find(".git", { upward = true, path = vim.fn.getcwd() })[1] ~= nil
          if in_git_repo and not vim.tbl_contains(opts.cmd, "--header-insertion=never") then
            table.insert(opts.cmd, "--header-insertion=never")
          end
        end,
        tsserver = function(_, opts)
          require("typescript").setup({ server = opts })
          return true
        end,
      },
    },
  },
}
