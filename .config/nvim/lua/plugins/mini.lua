local mini_icons = require("mini.icons")
mini_icons.setup(require("config.icons"))
mini_icons.mock_nvim_web_devicons()

vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile", "InsertEnter" }, {
  once = true,
  callback = function()
    require("mini.ai").setup({ n_lines = 500 })
    require("mini.pairs").setup()
    require("mini.surround").setup({
      -- Use gs* prefix (LazyVim style) to avoid colliding with flash.nvim on `s`
      mappings = {
        add = "gsa",
        delete = "gsd",
        find = "gsf",
        find_left = "gsF",
        highlight = "gsh",
        replace = "gsr",
        update_n_lines = "gsn",
      },
    })
  end,
})
