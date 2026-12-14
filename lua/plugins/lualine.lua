return {
  "nvim-lualine/lualine.nvim",
  event = "VeryLazy",
  opts = function(_, opts)
    local emojis = {
      ["Monday"] = "😪",
      ["星期一"] = "😪",
      ["Tuesday"] = "😐",
      ["星期二"] = "😐",
      ["Wednesday"] = "🤔",
      ["星期三"] = "🤔",
      ["Thursday"] = "😊",
      ["星期四"] = "😊",
      ["Friday"] = "🥳",
      ["星期五"] = "🥳",
      ["Saturday"] = "🎉",
      ["星期六"] = "🎉",
      ["Sunday"] = "😌",
      ["星期日"] = "😌",
    }

    -- Compute once per session (weekday rarely changes during a single Neovim run)
    local weekday_emoji = emojis[os.date("%A")] or "😄"

    table.insert(opts.sections.lualine_x, {
      function()
        return weekday_emoji
      end,
    })
  end,
}
