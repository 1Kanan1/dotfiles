---@type vim.lsp.Config
return {
  cmd = { "tailwindcss-language-server", "--stdio" },
  filetypes = {
    "astro",
    "css",
    "html",
    "javascript",
    "javascriptreact",
    "php",
    "svelte",
    "typescript",
    "typescriptreact",
    "vue",
  },
  root_markers = {
    "tailwind.config.js",
    "tailwind.config.cjs",
    "tailwind.config.mjs",
    "tailwind.config.ts",
    "postcss.config.js",
    "postcss.config.cjs",
    "postcss.config.mjs",
    "postcss.config.ts",
    "package.json",
  },
  settings = {
    tailwindCSS = {
      files = {
        exclude = { "**/node_modules/**", "**/.git/**", "**/.next/**", "**/dist/**" },
      },
      validate = true,
      lint = {
        cssConflict = "warning",
        invalidApply = "error",
        invalidScreen = "error",
        invalidVariant = "error",
        invalidConfigPath = "error",
        invalidTailwindDirective = "error",
        recommendedVariantOrder = "warning",
      },
      classAttributes = { "class", "className", "class:list", "classList", "ngClass" },
    },
  },
}
