return {
  "chipsenkbeil/distant.nvim",
  branch = "v0.3",
  lazy = true,
  cmd = {
    "Distant",
    "DistantOpen",
    "DistantConnect",
    "DistantLaunch",
    "DistantInstall",
    "DistantMetadata",
    "DistantShell",
    "DistantSpawn",
    "DistantSearch",
    "DistantCancelSearch",
    "DistantCopy",
    "DistantMkdir",
    "DistantRemove",
    "DistantRename",
    "DistantSessionInfo",
    "DistantSystemInfo",
    "DistantClientVersion",
    "DistantCheckHealth",
  },
  config = function()
    require("distant"):setup({
      servers = {
        ["*"] = {},
        ["rickliu@10.30.160.6"] = {
          cwd = "/home/rickliu/ourSourceCode/source_gfx/",
          launch = {
            bin = "/home/rickliu/.local/bin/distant",
          },
        },
      },
    })
  end,
}
