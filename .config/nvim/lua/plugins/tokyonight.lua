require("tokyonight").setup({
  style = "moon",
  on_highlights = function(hl, c)
    hl.WinBar = { fg = c.fg_dark, bg = c.bg }
    hl.WinBarNC = { fg = c.comment, bg = c.bg }
  end,
})
vim.cmd.colorscheme("tokyonight")
