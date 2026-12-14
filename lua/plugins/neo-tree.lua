local function get_node_dir(state)
  local node = state.tree:get_node()
  if node.type == "directory" then
    return node:get_id()
  end
  return node:get_parent_id()
end

local function do_setcd(state)
  local p = get_node_dir(state)
  vim.cmd.lcd(p)
  return p
end

local function get_snacks()
  local ok, snacks = pcall(require, "snacks")
  if ok and snacks then
    return snacks
  end
  return nil
end

return {
  "nvim-neo-tree/neo-tree.nvim",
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
      local path = get_node_dir(state) .. "/"
      vim.g.base_search_dir = path
      require("utils.select-dir").save_unique_string(path)
      vim.notify(path, vim.log.levels.INFO, { title = "Base Search Dir" })
      vim.fn.setreg("l", vim.fn.fnamemodify(path, ":~:.:h"))
    end

    opts.commands.grep_in_path = function(state)
      local snacks = get_snacks()
      if snacks and snacks.picker then
        snacks.picker.grep({ cwd = get_node_dir(state) })
      else
        vim.notify("Snacks picker not available", vim.log.levels.WARN)
      end
    end

    opts.commands.find_in_dir = function(state)
      local snacks = get_snacks()
      if snacks and snacks.picker then
        snacks.picker.files({ cwd = get_node_dir(state) })
      else
        vim.notify("Snacks picker not available", vim.log.levels.WARN)
      end
    end

    opts.commands.spectre = function(state)
      local p = do_setcd(state)
      require("grug-far").grug_far({ prefills = { paths = p } })
    end

    opts.window.mappings.L = "copy_locate_path"
    opts.window.mappings.P = "toggle_preview"
    opts.window.mappings.G = "grep_in_path"
    opts.window.mappings.F = "find_in_dir"
    opts.window.mappings["<leader>r"] = "spectre"
    opts.window.mappings["<tab>"] = "preview"
    opts.window.mappings["<cr>"] = "open"

    opts.window.mappings.uu = {
      function(state)
        vim.cmd("TransferUpload " .. vim.fn.fnameescape(state.tree:get_node().path))
      end,
      desc = "upload file or directory",
      nowait = true,
    }

    opts.window.mappings.ud = {
      function(state)
        vim.cmd("TransferDownload " .. vim.fn.fnameescape(state.tree:get_node().path))
      end,
      desc = "download file or directory",
      nowait = true,
    }

    opts.window.mappings.uf = {
      function(state)
        local context_dir = get_node_dir(state)
        vim.cmd("TransferDirDiff " .. vim.fn.fnameescape(context_dir))
        vim.cmd("Neotree close")
      end,
      desc = "diff with remote",
    }

    local function open_terminal(state, direction)
      local snacks = get_snacks()
      if not (snacks and snacks.terminal) then
        return vim.notify("Snacks terminal not available", vim.log.levels.WARN)
      end
      local win_opts
      if direction == "float" then
        win_opts = { style = "float", border = "rounded" }
      elseif direction == "horizontal" then
        win_opts = { position = "bottom", height = 0.3 }
      else
        win_opts = { position = "right", width = 0.4 }
      end
      snacks.terminal.toggle(nil, { cwd = get_node_dir(state), win = win_opts })
    end

    local prefix = "T"
    ---@diagnostic disable-next-line: assign-type-mismatch
    opts.window.mappings[prefix] =
      { "show_help", nowait = false, config = { title = "New Terminal", prefix_key = prefix } }
    for suffix, direction in pairs({ f = "float", h = "horizontal", v = "vertical" }) do
      local command = "terminal_" .. direction
      opts.commands[command] = function(state)
        open_terminal(state, direction)
      end
      opts.window.mappings[prefix .. suffix] = command
    end

    opts.commands.parent_or_close = function(state)
      local node = state.tree:get_node()
      if (node.type == "directory" or node:has_children()) and node:is_expanded() then
        state.commands.toggle_node(state)
      else
        require("neo-tree.ui.renderer").focus_node(state, node:get_parent_id())
      end
    end
    opts.window.mappings.h = "parent_or_close"
    opts.window.width = 30
  end,
}
