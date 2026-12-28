local gh = function(repo)
  return "https://github.com/" .. repo
end

-- Register PackChanged hooks before vim.pack.add()
vim.api.nvim_create_autocmd("PackChanged", {
  group = vim.api.nvim_create_augroup("nvs_pack_hooks", { clear = true }),
  callback = function(ev)
    local name, kind = ev.data.spec.name, ev.data.kind
    if name == "nvim-treesitter" and (kind == "install" or kind == "update") then
      if not ev.data.active then
        vim.cmd.packadd("nvim-treesitter")
      end
      vim.cmd("TSUpdate")
    end
  end,
})

-- Plugins loaded lazily via vim.cmd.packadd() in lua/plugins/*.lua
local deferred = {
  ["blink.cmp"] = true,
  ["bufferline.nvim"] = true,
  ["friendly-snippets"] = true,
  ["conform.nvim"] = true,
  ["diffview-plus.nvim"] = true,
  ["gitsigns.nvim"] = true,
  ["markview.nvim"] = true,
  ["mason.nvim"] = true,
  ["nvim-treesitter"] = true,
  ["nvim-ts-autotag"] = true,
  ["todo-comments.nvim"] = true,
  ["trouble.nvim"] = true,
}

-- Single parallel vim.pack.add() call; only eager plugins are packadd'd at startup
vim.pack.add({
  gh("folke/tokyonight.nvim"),
  gh("folke/snacks.nvim"),
  gh("folke/todo-comments.nvim"),
  gh("folke/trouble.nvim"),
  gh("akinsho/bufferline.nvim"),
  gh("nvim-lualine/lualine.nvim"),
  gh("folke/which-key.nvim"),
  gh("folke/flash.nvim"),
  gh("nvim-mini/mini.icons"),
  gh("nvim-mini/mini.ai"),
  gh("nvim-mini/mini.surround"),
  gh("nvim-mini/mini.pairs"),
  { src = gh("saghen/blink.cmp"), version = vim.version.range("1.*") },
  gh("rafamadriz/friendly-snippets"),
  { src = gh("nvim-treesitter/nvim-treesitter"), version = "main" },
  gh("windwp/nvim-ts-autotag"),
  gh("b0o/SchemaStore.nvim"),
  gh("stevearc/conform.nvim"),
  gh("lewis6991/gitsigns.nvim"),
  gh("dlyongemallo/diffview-plus.nvim"),
  gh("mason-org/mason.nvim"),
  gh("OXY2DEV/markview.nvim"),
}, {
  load = function(plug)
    if not deferred[plug.spec.name] then
      vim.cmd.packadd(plug.spec.name)
    end
  end,
})
