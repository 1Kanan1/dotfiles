local loaded = false
local function load_todo()
  if loaded then
    return
  end
  loaded = true
  vim.cmd.packadd("todo-comments.nvim")
  require("todo-comments").setup()
end

vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile" }, {
  once = true,
  callback = load_todo,
})

local map = vim.keymap.set
map("n", "]t", function()
  load_todo()
  require("todo-comments").jump_next()
end, { desc = "Next Todo Comment" })
map("n", "[t", function()
  load_todo()
  require("todo-comments").jump_prev()
end, { desc = "Previous Todo Comment" })
map("n", "<leader>st", function()
  load_todo()
  Snacks.picker.todo_comments()
end, { desc = "Todo" })
map("n", "<leader>sT", function()
  load_todo()
  Snacks.picker.todo_comments({ keywords = { "TODO", "FIX", "FIXME" } })
end, { desc = "Todo/Fix/Fixme" })
map("n", "<leader>xt", function()
  load_todo()
  vim.cmd.packadd("trouble.nvim")
  vim.cmd("Trouble todo toggle")
end, { desc = "Todo (Trouble)" })
map("n", "<leader>xT", function()
  load_todo()
  vim.cmd.packadd("trouble.nvim")
  vim.cmd("Trouble todo toggle filter = {tag = {TODO,FIX,FIXME}}")
end, { desc = "Todo/Fix/Fixme (Trouble)" })
