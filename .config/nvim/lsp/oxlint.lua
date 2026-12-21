---@type vim.lsp.Config
return {
  cmd = { "oxlint", "--lsp" },
  filetypes = {
    "javascript",
    "javascriptreact",
    "typescript",
    "typescriptreact",
    "vue",
    "svelte",
    "astro",
  },
  root_markers = { ".oxlintrc.json", "oxlint.config.ts", "package.json", ".git" },
}
