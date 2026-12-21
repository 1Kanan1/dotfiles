local configured = false
local function setup_conform()
  if configured then
    return
  end
  configured = true
  vim.cmd.packadd("conform.nvim")
  require("conform").setup({
    formatters_by_ft = {
      lua = { "stylua" },
      go = { "goimports", "gofumpt" },
      python = { "ruff_fix", "ruff_format" },
      sh = { "shfmt" },
      bash = { "shfmt" },
      sql = { "sqlfluff" },
      toml = { "taplo" },
      javascript = { "oxfmt" },
      javascriptreact = { "oxfmt" },
      typescript = { "oxfmt" },
      typescriptreact = { "oxfmt" },
      json = { "oxfmt" },
      jsonc = { "oxfmt" },
      css = { "oxfmt" },
      html = { "oxfmt" },
      yaml = { "oxfmt" },
      dockerfile = { "dockerfmt" },
    },
    format_on_save = function()
      if not vim.g.autoformat then
        return
      end
      return { timeout_ms = 2000, lsp_format = "fallback" }
    end,
  })
end

vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile" }, {
  once = true,
  callback = setup_conform,
})

vim.keymap.set({ "n", "x" }, "<leader>cf", function()
  setup_conform()
  require("conform").format({ async = true, lsp_format = "fallback" })
end, { desc = "Format" })
