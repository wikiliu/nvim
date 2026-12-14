return {
  {
    "neovim/nvim-lspconfig",
    opts = {
      diagnostics = {
        float = {
          border = "rounded",
        },
      },
      servers = {
        ts_ls = {},
      },
      setup = {
        clangd = function(_, opts)
          opts.capabilities.offsetEncoding = { "utf-16" }
          if not opts.cmd then
            opts.cmd = { "clangd" }
          end
          if vim.fs.root(0, ".git") ~= nil then
            table.insert(opts.cmd, "--function-arg-placeholders=0")
          end
        end,
      },
    },
  },
}
