return {
  {
    "LazyVim/LazyVim",
    opts = {
      colorscheme = "murphy",
    },
  },

  {
    "folke/snacks.nvim",
    keys = {
      {
        "<leader>uC",
        function()
          Snacks.picker.colorschemes({
            confirm = function(picker, item)
              if item then
                picker:close()
                if picker.preview and picker.preview.state then
                  picker.preview.state.colorscheme = nil
                end
                vim.cmd.colorscheme(item.text)

                -- Save to colorscheme.lua
                local config_file = vim.fn.stdpath("config") .. "/lua/plugins/colorscheme.lua"
                local lines = vim.fn.readfile(config_file)

                for i, line in ipairs(lines) do
                  if line:match("colorscheme%s*=") then
                    lines[i] = string.format('      colorscheme = "%s",', item.text)
                    break
                  end
                end

                vim.fn.writefile(lines, config_file)
                vim.notify("Colorscheme set to: " .. item.text .. "\nand saved to colorscheme.lua", vim.log.levels.INFO)
              end
            end,
          })
        end,
        desc = "Colorscheme with preview",
      },
    },
  },
}
