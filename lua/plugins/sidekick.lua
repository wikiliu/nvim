return {
  "folke/sidekick.nvim",
  opts = {
    nes = { enabled = false },
    copilot = { status = { enabled = false } },
    cli = {
      tools = {
        agy = {
          cmd = { "agy" },
          is_proc = "\\<agy\\>",
          url = "https://antigravity.google/docs/cli/",
        },
      },
    },
  },
  config = function(_, opts)
    require("sidekick").setup(opts)
    -- Sidekick merges its built-in tools during setup; remove Copilot afterwards.
    require("sidekick.config").cli.tools.copilot = nil
  end,
  keys = {
    {
      "<leader>ag",
      function()
        require("sidekick.cli").toggle({ name = "agy", focus = true })
      end,
      desc = "Toggle Antigravity",
    },
  },
}
