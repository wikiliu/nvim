local function get_node_dir(state)
  local node = state.tree:get_node()
  if node.type == "directory" then
    return node.path
  end
  return node:get_parent_id()
end

local function do_setcd(state)
  local p = get_node_dir(state)
  vim.cmd.lcd(p)
  return p
end

return {
  "nvim-neo-tree/neo-tree.nvim",
  cmd = "Neotree",
  keys = {
    { "<leader>e", "<cmd>Neotree toggle<cr>", desc = "Toggle Neo-tree" },
  },
  dependencies = {
    "nvim-lua/plenary.nvim",
    "MunifTanjim/nui.nvim",
    "miversen33/netman.nvim",
  },
  opts = function(_, opts)
    opts.commands = opts.commands or {}
    opts.window = opts.window or {}
    opts.window.mappings = opts.window.mappings or {}

    opts.commands.copy_locate_path = function(state)
      local node = state.tree:get_node()
      local path = node:get_id()
      path = node.type == "directory" and path or vim.fn.fnamemodify(path, ":h")
      path = path .. "/"

      vim.g.base_search_dir = path
      require("utils.select-dir").save_unique_string(path)
      vim.notify(path, vim.log.levels.INFO, { title = "base search dir" })

      local rel_path = vim.fn.fnamemodify(path, ":~:.:h")
      vim.fn.setreg("l", rel_path)
    end

    opts.commands.grep_in_path = function(state)
      local path = get_node_dir(state)
      require("telescope.builtin").live_grep({ search_dirs = { path } })
    end

    opts.commands.spectre = function(state)
      local p = do_setcd(state)
      require("grug-far").grug_far({ prefills = { paths = p } })
    end

    opts.commands.find_in_dir = function(state)
      local path = get_node_dir(state)
      require("telescope.builtin").find_files({ cwd = path })
    end

    opts.commands.parent_or_close = function(state)
      local node = state.tree:get_node()
      if (node.type == "directory" or node:has_children()) and node:is_expanded() then
        state.commands.toggle_node(state)
      else
        require("neo-tree.ui.renderer").focus_node(state, node:get_parent_id())
      end
    end

    local function toggleterm_in_direction(state, direction)
      local path = get_node_dir(state)
      require("toggleterm.terminal").Terminal:new({ dir = path, direction = direction }):toggle()
    end

    local mappings = opts.window.mappings
    mappings.L = "copy_locate_path"
    mappings.P = "toggle_preview"
    mappings.G = "grep_in_path"
    mappings.F = "find_in_dir"
    mappings.h = "parent_or_close"
    mappings["<leader>r"] = "spectre"
    mappings["<tab>"] = "preview"
    mappings["<cr>"] = "open"

    mappings.uu = {
      function(state)
        vim.cmd("TransferUpload " .. vim.fn.fnameescape(state.tree:get_node().path))
      end,
      desc = "upload file or directory",
      nowait = true,
    }

    mappings.ud = {
      function(state)
        vim.cmd("TransferDownload " .. vim.fn.fnameescape(state.tree:get_node().path))
      end,
      desc = "download file or directory",
      nowait = true,
    }

    mappings.uf = {
      function(state)
        local context_dir = get_node_dir(state)
        vim.cmd("TransferDirDiff " .. vim.fn.fnameescape(context_dir))
        vim.cmd("Neotree close")
      end,
      desc = "diff with remote",
    }

    local prefix = "T"
    ---@diagnostic disable-next-line: assign-type-mismatch
    mappings[prefix] = { "show_help", nowait = false, config = { title = "New Terminal", prefix_key = prefix } }
    for suffix, direction in pairs({ f = "float", h = "horizontal", v = "vertical" }) do
      local command = "toggleterm_" .. direction
      opts.commands[command] = function(state)
        toggleterm_in_direction(state, direction)
      end
      mappings[prefix .. suffix] = command
    end

    opts.window.width = 30
  end,
}
