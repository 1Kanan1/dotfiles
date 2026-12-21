-- Relative path with dimmed directory and highlighted filename (matches LazyVim's pretty_path)
local function pretty_path()
  local path = vim.fn.expand("%:~:.")
  if path == "" then
    return ""
  end
  local dir = vim.fn.fnamemodify(path, ":h")
  local file = vim.fn.fnamemodify(path, ":t")
  local mod = vim.bo.modified and " ●" or (vim.bo.readonly and " " or "")
  if dir == "." then
    return "%#Special#" .. file .. mod .. "%*"
  end
  return "%#Comment#" .. dir .. "/%*%#Special#" .. file .. mod .. "%*"
end

local disabled_winbar = {
  "checkhealth",
  "dashboard",
  "trouble",
  "snacks_dashboard",
  "snacks_terminal",
  "snacks_picker_list",
}

require("lualine").setup({
  options = {
    theme = "auto",
    globalstatus = true,
    disabled_filetypes = {
      statusline = { "dashboard", "snacks_dashboard" },
      winbar = disabled_winbar,
    },
  },
  sections = {
    lualine_a = { "mode" },
    lualine_b = { "branch" },
    lualine_c = {
      {
        "diagnostics",
        symbols = {
          error = " ",
          warn = " ",
          info = " ",
          hint = " ",
        },
      },
      { "filetype", icon_only = true, separator = "", padding = { left = 1, right = 0 } },
      { pretty_path, padding = { left = 0, right = 1 } },
    },
    lualine_x = {
      {
        function()
          return require("noice").api.status.command.get()
        end,
        cond = function()
          return package.loaded["noice"] and require("noice").api.status.command.has()
        end,
        color = function()
          return { fg = Snacks.util.color("Statement") }
        end,
      },
      {
        function()
          return require("noice").api.status.mode.get()
        end,
        cond = function()
          return package.loaded["noice"] and require("noice").api.status.mode.has()
        end,
        color = function()
          return { fg = Snacks.util.color("Constant") }
        end,
      },
      {
        "diff",
        symbols = { added = " ", modified = " ", removed = " " },
        source = function()
          local gs = vim.b.gitsigns_status_dict
          if gs then
            return { added = gs.added, modified = gs.changed, removed = gs.removed }
          end
        end,
      },
    },
    lualine_y = {
      { "progress", separator = " ", padding = { left = 1, right = 0 } },
      { "location", padding = { left = 0, right = 1 } },
    },
    lualine_z = {},
  },
  winbar = {
    lualine_c = {
      {
        "filename",
        cond = function()
          return vim.bo.buftype == ""
        end,
      },
    },
  },
  inactive_winbar = {
    lualine_c = {
      {
        "filename",
        cond = function()
          return vim.bo.buftype == ""
        end,
      },
    },
  },
})
