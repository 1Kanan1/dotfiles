-- Declarative parser list: adding installs, removing uninstalls after startup
local ensure_installed = {
  "bash",
  "c",
  "cpp",
  "css",
  "dockerfile",
  "go",
  "gomod",
  "gosum",
  "gowork",
  "html",
  "javascript",
  "json",
  "lua",
  "markdown",
  "markdown_inline",
  "php",
  "python",
  "sql",
  "toml",
  "tsx",
  "typescript",
  "yaml",
}

local loaded = false
local function load_ts()
  if loaded then
    return
  end
  loaded = true
  vim.cmd.packadd("nvim-treesitter")
  vim.cmd.packadd("nvim-ts-autotag")
  require("nvim-treesitter").setup()
  require("nvim-ts-autotag").setup()
end

vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile" }, {
  once = true,
  callback = load_ts,
})

vim.api.nvim_create_autocmd("UIEnter", {
  once = true,
  callback = function()
    vim.schedule(function()
      if vim.fn.executable("tree-sitter") == 0 then
        return
      end

      load_ts()
      local ts = require("nvim-treesitter")
      local parsers = require("nvim-treesitter.parsers")

      -- Expand ensure_installed with transitive parser/query dependencies (e.g. php -> php_only, tsx -> ecma, jsx)
      local want = {}
      local function add_with_deps(lang)
        if want[lang] then
          return
        end
        want[lang] = true
        local spec = parsers[lang]
        if spec and spec.requires then
          for _, dep in ipairs(spec.requires) do
            add_with_deps(dep)
          end
        end
      end
      for _, lang in ipairs(ensure_installed) do
        add_with_deps(lang)
      end

      local installed = {}
      for _, lang in ipairs(ts.get_installed()) do
        installed[lang] = true
      end

      local to_install = {}
      for lang in pairs(want) do
        if not installed[lang] then
          table.insert(to_install, lang)
        end
      end
      table.sort(to_install)

      local to_uninstall = {}
      for lang in pairs(installed) do
        if not want[lang] then
          table.insert(to_uninstall, lang)
        end
      end

      if #to_install > 0 then
        vim.notify(
          "Installing parsers: " .. table.concat(to_install, ", "),
          vim.log.levels.INFO,
          { title = "Treesitter" }
        )
        ts.install(to_install)
      end

      if #to_uninstall > 0 then
        vim.notify(
          "Removing parsers: " .. table.concat(to_uninstall, ", "),
          vim.log.levels.INFO,
          { title = "Treesitter" }
        )
        ts.uninstall(to_uninstall)
      end
    end)
  end,
})
