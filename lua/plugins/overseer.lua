return {
  "stevearc/overseer.nvim",
  -- commit = "b6ab6960a36b5ab8ae70eb0bc9f1a883d6d99a3f",
  dependencies = {
    "akinsho/toggleterm.nvim",
  },
  cmd = "OverseerRun",
  lazy = true,
  opts = {
    component_aliases = {
      default = {
        "on_exit_set_status",
        "on_complete_notify",
        { "open_output", on_start = "always", direction = "dock", focus = false },
        { "on_complete_dispose", require_view = { "SUCCESS", "FAILURE" } },
      },
      default_vscode = {
        "default",
        "on_result_diagnostics",
      },
      default_builtin = {
        "on_exit_set_status",
        "on_complete_dispose",
        { "unique", soft = true },
      },
    },
  },
}
