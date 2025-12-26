return {
  {
    "nvim-treesitter/nvim-treesitter",
    opts = function(_, opts)
      opts.ensure_installed = opts.ensure_installed or {}
      vim.list_extend(opts.ensure_installed, {
        "bash",
        "cpp",
        "html",
        "javascript",
        "json",
        "lua",
        "markdown",
        "markdown_inline",
        "python",
        "query",
        "regex",
        "tsx",
        "typescript",
        "vim",
        "yaml",
      })

      opts.highlight = opts.highlight or {}
      opts.highlight.enable = (opts.highlight.enable ~= false) -- 默认启用，除非你已经设为 false
      local prev_disable = opts.highlight.disable

      -- 兼容已有 disable：如果之前是数组或函数都能并存
      opts.highlight.disable = function(lang, buf)
        if type(prev_disable) == "function" then
          if prev_disable(lang, buf) then
            return true
          end
        elseif type(prev_disable) == "table" then
          for _, ft in ipairs(prev_disable) do
            if ft == lang then
              return true
            end
          end
        end
        return vim.bo[buf].filetype == ""
      end
    end,
  },
}
