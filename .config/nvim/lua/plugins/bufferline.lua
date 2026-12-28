local loaded = false
local function load_bufferline()
  if loaded then
    return
  end
  loaded = true
  vim.cmd.packadd("bufferline.nvim")
  local bufferline = require("bufferline")
  bufferline.setup({
    options = {
      style_preset = bufferline.style_preset.minimal,
      close_command = function(n)
        Snacks.bufdelete(n)
      end,
      right_mouse_command = function(n)
        Snacks.bufdelete(n)
      end,
      diagnostics = "nvim_lsp",
      always_show_bufferline = false,
      show_tab_indicators = false,
      show_close_icon = false,
      diagnostics_indicator = function(_, _, diag)
        local ret = (diag.error and " " .. diag.error .. " " or "")
          .. (diag.warning and " " .. diag.warning or "")
        return vim.trim(ret)
      end,
      offsets = {
        { filetype = "snacks_layout_box" },
        { filetype = "DiffviewFiles", text = "Diffview", highlight = "Directory" },
        { filetype = "DiffviewFileHistory", text = "Diffview History", highlight = "Directory" },
      },
      custom_filter = function(buf_number)
        return not vim.b[buf_number].diffview_ephemeral
      end,
    },
  })

  vim.api.nvim_create_autocmd({ "BufAdd", "BufDelete" }, {
    callback = function()
      vim.schedule(function()
        pcall(_G.nvim_bufferline)
      end)
    end,
  })
end

vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile" }, {
  once = true,
  callback = load_bufferline,
})

local function bl_cmd(cmd)
  return function()
    load_bufferline()
    vim.cmd(cmd)
  end
end

local map = vim.keymap.set
map("n", "<leader>bp", bl_cmd("BufferLineTogglePin"), { desc = "Toggle Pin" })
map("n", "<leader>bP", bl_cmd("BufferLineGroupClose ungrouped"), { desc = "Delete Non-Pinned Buffers" })
map("n", "<leader>br", bl_cmd("BufferLineCloseRight"), { desc = "Delete Buffers to the Right" })
map("n", "<leader>bl", bl_cmd("BufferLineCloseLeft"), { desc = "Delete Buffers to the Left" })
map("n", "<leader>bj", bl_cmd("BufferLinePick"), { desc = "Pick Buffer" })
map("n", "<S-h>", bl_cmd("BufferLineCyclePrev"), { desc = "Prev Buffer" })
map("n", "<S-l>", bl_cmd("BufferLineCycleNext"), { desc = "Next Buffer" })
map("n", "[b", bl_cmd("BufferLineCyclePrev"), { desc = "Prev Buffer" })
map("n", "]b", bl_cmd("BufferLineCycleNext"), { desc = "Next Buffer" })
map("n", "[B", bl_cmd("BufferLineMovePrev"), { desc = "Move Buffer Prev" })
map("n", "]B", bl_cmd("BufferLineMoveNext"), { desc = "Move Buffer Next" })
