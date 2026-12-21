-- Add mason/bin to PATH immediately (0ms) so LSPs and formatters work before mason.nvim loads
local mason_bin = vim.fn.stdpath("data") .. "/mason/bin"
if not vim.env.PATH:find(mason_bin, 1, true) then
  vim.env.PATH = mason_bin .. ":" .. vim.env.PATH
end

local loaded = false
local function load_mason()
  if loaded then
    return
  end
  loaded = true
  vim.cmd.packadd("mason.nvim")
  require("mason").setup()
end

vim.keymap.set("n", "<leader>cm", function()
  load_mason()
  vim.cmd("Mason")
end, { desc = "Mason" })

-- Declarative Mason tool list: adding installs, removing uninstalls after startup
local ensure_installed = {
  "clangd",
  "dockerfile-language-server",
  "dockerfmt",
  "gofumpt",
  "goimports",
  "golangci-lint",
  "gopls",
  "json-lsp",
  "lua-language-server",
  "oxfmt",
  "oxlint",
  "phpantom_lsp",
  "ruff",
  "shfmt",
  "sqlfluff",
  "stylua",
  "tailwindcss-language-server",
  "taplo",
  "tree-sitter-cli",
  "tsc",
  "ty",
  "yaml-language-server",
}

vim.api.nvim_create_autocmd("UIEnter", {
  once = true,
  callback = function()
    vim.schedule(function()
      load_mason()
      local mr = require("mason-registry")
      mr.refresh(function()
        local want = {}
        for _, name in ipairs(ensure_installed) do
          want[name] = true
        end

        local installing = {}
        for _, name in ipairs(ensure_installed) do
          local ok, pkg = pcall(mr.get_package, name)
          if ok and not pkg:is_installed() and not pkg:is_installing() then
            table.insert(installing, name)
            pkg:install()
          end
        end

        local removing = {}
        if #ensure_installed > 0 then
          for _, pkg in ipairs(mr.get_installed_packages()) do
            if not want[pkg.name] then
              table.insert(removing, pkg.name)
              pkg:uninstall()
            end
          end
        end

        if #installing > 0 then
          vim.notify("Installing: " .. table.concat(installing, ", "), vim.log.levels.INFO, { title = "Mason" })
        end
        if #removing > 0 then
          vim.notify("Removing: " .. table.concat(removing, ", "), vim.log.levels.INFO, { title = "Mason" })
        end
      end)
    end)
  end,
})
