vim.loader.enable()
vim.g.nvs_start_time = vim.uv.hrtime()
vim.g.mapleader = " "
vim.g.maplocalleader = "\\"
vim.g.autoformat = true

require("config.options")
require("config.keymaps")
require("config.autocmds")
require("config.pack")

-- Load colorscheme, icons, and snacks first, then every remaining module under lua/plugins/
local priority = { "tokyonight", "mini", "snacks" }
local loaded = {}
for _, name in ipairs(priority) do
  require("plugins." .. name)
  loaded[name] = true
end

local plugin_dir = vim.fn.stdpath("config") .. "/lua/plugins"
local files = vim.fn.globpath(plugin_dir, "*.lua", false, true)
table.sort(files)
for _, file in ipairs(files) do
  local name = vim.fn.fnamemodify(file, ":t:r")
  if not loaded[name] then
    require("plugins." .. name)
  end
end

-- Enable native Neovim 0.12 LSPs (configs live in lsp/*.lua)
vim.lsp.enable({
  "clangd",
  "dockerls",
  "gopls",
  "jsonls",
  "lua_ls",
  "oxlint",
  "phpantom_lsp",
  "ruff",
  "tailwindcss",
  "taplo",
  "tsc",
  "ty",
  "yamlls",
})
