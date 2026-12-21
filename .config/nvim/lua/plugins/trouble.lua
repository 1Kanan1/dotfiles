local loaded = false
local function load_trouble()
  if loaded then
    return
  end
  loaded = true
  vim.cmd.packadd("trouble.nvim")
  require("trouble").setup({
    modes = {
      lsp = {
        win = { position = "right" },
      },
    },
  })
end

local function trouble_cmd(cmd)
  return function()
    load_trouble()
    vim.cmd(cmd)
  end
end

local map = vim.keymap.set
map("n", "<leader>xx", trouble_cmd("Trouble diagnostics toggle"), { desc = "Diagnostics (Trouble)" })
map(
  "n",
  "<leader>xX",
  trouble_cmd("Trouble diagnostics toggle filter.buf=0"),
  { desc = "Buffer Diagnostics (Trouble)" }
)
map("n", "<leader>cs", trouble_cmd("Trouble symbols toggle"), { desc = "Symbols (Trouble)" })
map("n", "<leader>cS", trouble_cmd("Trouble lsp toggle"), { desc = "LSP references/definitions/... (Trouble)" })
map("n", "<leader>xL", trouble_cmd("Trouble loclist toggle"), { desc = "Location List (Trouble)" })
map("n", "<leader>xQ", trouble_cmd("Trouble qflist toggle"), { desc = "Quickfix List (Trouble)" })

map("n", "[q", function()
  if loaded and require("trouble").is_open() then
    require("trouble").prev({ skip_groups = true, jump = true })
  else
    local ok, err = pcall(vim.cmd.cprev)
    if not ok then
      vim.notify(err, vim.log.levels.ERROR, { title = "Quickfix" })
    end
  end
end, { desc = "Previous Trouble/Quickfix Item" })

map("n", "]q", function()
  if loaded and require("trouble").is_open() then
    require("trouble").next({ skip_groups = true, jump = true })
  else
    local ok, err = pcall(vim.cmd.cnext)
    if not ok then
      vim.notify(err, vim.log.levels.ERROR, { title = "Quickfix" })
    end
  end
end, { desc = "Next Trouble/Quickfix Item" })
