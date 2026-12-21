vim.api.nvim_create_autocmd("FileType", {
  pattern = { "markdown", "html", "latex", "typst", "yaml" },
  once = true,
  callback = function()
    vim.cmd.packadd("markview.nvim")
    require("markview").setup({
      preview = {
        icon_provider = "mini",
      },
    })
  end,
})
