---@type vim.lsp.Config
return {
  cmd = { "phpantom_lsp" },
  filetypes = { "php" },
  root_markers = { { ".phpantom.toml", "composer.json" }, ".git" },
  -- Workaround for Neovim 0.12.6 stale pull diagnostics (PHPantom-dev/phpantom_lsp#562)
  on_init = function(client)
    local dp = client.server_capabilities.diagnosticProvider
    if dp then
      dp.workspaceDiagnostics = false
    end
  end,
}
