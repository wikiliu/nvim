local M = {}

local function get_picker_preference()
  local ok, pick = pcall(require, "lazyvim.util.pick")
  if ok and pick.picker and pick.picker.name then
    return pick.picker.name
  end
  return vim.g.lazyvim_picker or "auto"
end

local function try_snacks()
  local ok, snacks = pcall(require, "snacks")
  if ok and snacks and snacks.picker then
    return snacks
  end
  return nil
end

local function try_telescope()
  local ok, telescope = pcall(require, "telescope")
  if ok and telescope then
    return telescope
  end
  return nil
end

local function try_fzf()
  local ok, fzf = pcall(require, "fzf-lua")
  if ok and fzf then
    return fzf
  end
  return nil
end

local function resolve_backend()
  local pref = get_picker_preference()
  local order
  if pref == "telescope" then
    order = { "telescope", "snacks", "fzf", "ui" }
  elseif pref == "fzf" then
    order = { "fzf", "snacks", "telescope", "ui" }
  else
    order = { "snacks", "telescope", "fzf", "ui" }
  end

  for _, name in ipairs(order) do
    if name == "snacks" and try_snacks() then
      return "snacks"
    elseif name == "telescope" and try_telescope() then
      return "telescope"
    elseif name == "fzf" and try_fzf() then
      return "fzf"
    elseif name == "ui" then
      return "ui"
    end
  end
  return "ui"
end

local function pick_with_snacks(snacks, opts)
  local picker_items = {}
  for _, text in ipairs(opts.items) do
    table.insert(picker_items, { text = text })
  end

  local focus_list = (opts.initial_focus == "list")
  local actions = {}
  local input_keys = {}
  local list_keys = {}

  for lhs, spec in pairs(opts.actions or {}) do
    local action_name = spec.name
    actions[action_name] = function(picker, item)
      local selected = item or (picker and picker:selected({ fallback = true })[1])
      local choice = selected and selected.text or nil
      local function close_fn()
        if picker then
          picker:close()
        end
      end
      if spec.close_first then
        close_fn()
      end
      spec.fn(choice, close_fn)
    end
    input_keys[lhs] = { action_name, mode = { "i", "n" } }
    list_keys[lhs] = { action_name, mode = { "i", "n" } }
  end

  if opts.disable_alt_t then
    input_keys["<M-t>"] = false
    list_keys["<M-t>"] = false
  end

  local pick_cfg = {
    title = opts.title,
    items = picker_items,
    format = "text",
    focus = focus_list and "list" or "input",
    enter = not focus_list,
    initial_mode = focus_list and "normal" or "insert",
    integrations = { trouble = false },
    layout = { hidden = { "preview" } },
    win = {
      position = "float",
      input = { focus = not focus_list, keys = input_keys },
      list = { focus = focus_list, keys = list_keys },
    },
    actions = actions,
    confirm = function(picker, item)
      local choice = item and item.text or nil
      picker:close()
      if choice and choice ~= "" then
        opts.on_confirm(choice)
      end
    end,
  }

  if opts.schedule then
    vim.schedule(function()
      snacks.picker.pick(pick_cfg)
    end)
  else
    snacks.picker.pick(pick_cfg)
  end
end

local function pick_with_telescope(opts)
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local t_actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")

  local picker = pickers.new({}, {
    prompt_title = opts.title,
    finder = finders.new_table({ results = opts.items }),
    sorter = conf.generic_sorter({}),
    attach_mappings = function(prompt_bufnr, map)
      t_actions.select_default:replace(function()
        local selection = action_state.get_selected_entry()
        t_actions.close(prompt_bufnr)
        if selection and selection[1] and selection[1] ~= "" then
          opts.on_confirm(selection[1])
        end
      end)

      for lhs, spec in pairs(opts.actions or {}) do
        local handler = function()
          local selection = action_state.get_selected_entry()
          local choice = selection and selection[1] or nil
          local function close_fn()
            pcall(t_actions.close, prompt_bufnr)
          end
          if spec.close_first then
            close_fn()
          end
          spec.fn(choice, close_fn)
        end
        map("i", lhs, handler)
        if spec.normal_mode ~= false then
          map("n", lhs, handler)
        end
      end

      return true
    end,
  })
  picker:find()
end

local function pick_with_fzf(fzf, opts)
  fzf.fzf_exec(opts.items, {
    prompt = (opts.prompt or opts.title) .. "> ",
    actions = {
      ["default"] = function(selected)
        if selected and #selected > 0 and selected[1] ~= "" then
          opts.on_confirm(selected[1])
        end
      end,
    },
  })
end

---Open a picker over string items using the active LazyVim picker backend.
---@param opts { title: string, prompt?: string, items: string[], initial_focus?: "input"|"list", schedule?: boolean, disable_alt_t?: boolean, actions?: table<string, { name: string, close_first?: boolean, normal_mode?: boolean, fn: fun(choice: string|nil, close: fun()) }>, on_confirm: fun(choice: string) }
function M.pick(opts)
  local backend = resolve_backend()
  if backend == "snacks" then
    return pick_with_snacks(try_snacks(), opts)
  elseif backend == "telescope" then
    return pick_with_telescope(opts)
  elseif backend == "fzf" then
    return pick_with_fzf(try_fzf(), opts)
  end

  vim.ui.select(opts.items, { prompt = opts.title }, function(choice)
    if choice and choice ~= "" then
      opts.on_confirm(choice)
    end
  end)
end

return M
