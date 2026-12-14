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

local cached_emoji = nil
local cached_check_ts = 0

local function get_weekday_emoji()
  local now = os.time()
  if not cached_emoji or (now - cached_check_ts) >= 60 then
    cached_check_ts = now
    cached_emoji = emojis[os.date("%A")] or "😄"
  end
  return cached_emoji
end

return {
  "nvim-lualine/lualine.nvim",
  event = "VeryLazy",
  opts = function(_, opts)
    table.insert(opts.sections.lualine_x, { get_weekday_emoji })
  end,
}
