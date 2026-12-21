local opt = vim.opt

-- Disable unused built-in Vim plugins (snacks.explorer replaces netrw)
for _, plugin in ipairs({ "gzip", "tarPlugin", "tohtml", "tutor", "zipPlugin", "netrwPlugin" }) do
  vim.g["loaded_" .. plugin] = 1
end

-- UI
opt.number = true
opt.relativenumber = true
opt.cursorline = true
opt.signcolumn = "yes"
opt.termguicolors = true
opt.showmode = false
opt.ruler = false
opt.laststatus = 3
opt.cmdheight = 0
opt.pumblend = 10
opt.pumheight = 10
opt.scrolloff = 4
opt.sidescrolloff = 8
opt.smoothscroll = true
opt.wrap = false
opt.linebreak = true
opt.list = true
opt.listchars = { tab = "» ", trail = "·", nbsp = "␣" }
opt.fillchars = { foldopen = "", foldclose = "", fold = " ", foldsep = " ", diff = "╱", eob = " " }
opt.conceallevel = 2
opt.winborder = "rounded"
opt.winminwidth = 5
vim.api.nvim_create_autocmd("UIEnter", {
  once = true,
  callback = function()
    require("vim._core.ui2").enable({ msg = { targets = "msg" } })
  end,
})

-- Editing & indentation
opt.autowrite = true
opt.expandtab = true
opt.shiftwidth = 2
opt.tabstop = 2
opt.shiftround = true
opt.smartindent = true
opt.undofile = true
opt.undolevels = 10000
opt.confirm = true
opt.clipboard = vim.env.SSH_CONNECTION and "" or "unnamedplus"
opt.virtualedit = "block"
opt.formatoptions = "jcroqlnt"
vim.g.markdown_recommended_style = 0

-- Search
opt.ignorecase = true
opt.smartcase = true
opt.inccommand = "nosplit"
opt.grepformat = "%f:%l:%c:%m"
opt.grepprg = "rg --vimgrep"

-- Splits & timing (300ms triggers which-key quickly)
opt.splitbelow = true
opt.splitright = true
opt.splitkeep = "screen"
opt.updatetime = 200
opt.timeoutlen = 300
opt.shortmess:append({ W = true, I = true, c = true, C = true })

-- Folding (treesitter-backed, open by default)
opt.foldlevel = 99
opt.foldlevelstart = 99
opt.foldenable = true
opt.foldtext = ""

-- Diagnostics
vim.diagnostic.config({
  underline = true,
  update_in_insert = false,
  virtual_text = { spacing = 4, source = "if_many", prefix = "●" },
  severity_sort = true,
  signs = {
    text = {
      [vim.diagnostic.severity.ERROR] = " ",
      [vim.diagnostic.severity.WARN] = " ",
      [vim.diagnostic.severity.HINT] = " ",
      [vim.diagnostic.severity.INFO] = " ",
    },
  },
})
