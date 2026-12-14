return {
  "folke/snacks.nvim",
  opts = {
    picker = {
      enabled = true,
      win = {
        input = {
          keys = {
            ["<C-p>"] = { "history_back", mode = { "i", "n" } },
            ["<C-n>"] = { "history_forward", mode = { "i", "n" } },
          },
        },
      },
    },
    styles = {
      terminal = {
        keys = {
          term_quit = {
            "<C-q>",
            function(self)
              local alt_win = vim.fn.win_getid(vim.fn.winnr("#"))

              self:hide()

              vim.schedule(function()
                if alt_win and vim.api.nvim_win_is_valid(alt_win) then
                  vim.api.nvim_set_current_win(alt_win)
                end
              end)
            end,
            mode = "t",
            desc = "Close terminal and focus last window",
          },
        },
      },
    },
  },
}
