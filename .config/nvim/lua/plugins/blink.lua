-- Defer blink.cmp until a file is opened (before LSP attach) or insert/cmdline starts
vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile", "InsertEnter", "CmdlineEnter" }, {
  once = true,
  callback = function()
    vim.cmd.packadd("friendly-snippets")
    vim.cmd.packadd("blink.cmp")
    local blink = require("blink.cmp")

    local function scroll_docs(delta)
      return function(cmp)
        local win = require("blink.cmp.completion.windows.documentation").win:get_win()
        if win and vim.fn.getmousepos().winid == win then
          return delta > 0 and cmp.scroll_documentation_down(delta) or cmp.scroll_documentation_up(-delta)
        end
      end
    end

    blink.setup({
      keymap = {
        preset = "enter",
        ["<C-y>"] = { "select_and_accept" },
        ["<ScrollWheelUp>"] = { scroll_docs(-3), "fallback" },
        ["<ScrollWheelDown>"] = { scroll_docs(3), "fallback" },
      },
      appearance = {
        nerd_font_variant = "mono",
        -- LazyVim completion kind icons
        kind_icons = {
          Array = " ",
          Boolean = "󰨙 ",
          Class = " ",
          Color = " ",
          Control = " ",
          Collapsed = " ",
          Constant = "󰏿 ",
          Constructor = " ",
          Enum = " ",
          EnumMember = " ",
          Event = " ",
          Field = " ",
          File = " ",
          Folder = " ",
          Function = "󰊕 ",
          Interface = " ",
          Key = " ",
          Keyword = " ",
          Method = "󰊕 ",
          Module = " ",
          Namespace = "󰦮 ",
          Null = " ",
          Number = "󰎠 ",
          Object = " ",
          Operator = " ",
          Package = " ",
          Property = " ",
          Reference = " ",
          Snippet = "󱄽 ",
          String = " ",
          Struct = "󰆼 ",
          Text = " ",
          TypeParameter = " ",
          Unit = " ",
          Value = " ",
          Variable = "󰀫 ",
        },
      },
      completion = {
        accept = {
          auto_brackets = { enabled = true },
        },
        menu = {
          border = "rounded",
          draw = {
            treesitter = { "lsp" },
          },
        },
        documentation = {
          auto_show = true,
          auto_show_delay_ms = 200,
          window = { border = "rounded" },
        },
      },
      cmdline = {
        enabled = true,
        keymap = {
          preset = "cmdline",
          ["<Right>"] = false,
          ["<Left>"] = false,
        },
        completion = {
          list = { selection = { preselect = false } },
          menu = {
            auto_show = function()
              return vim.fn.getcmdtype() == ":"
            end,
          },
          ghost_text = { enabled = true },
        },
      },
      signature = {
        enabled = true,
        window = {
          border = "rounded",
          show_documentation = false,
        },
      },
      sources = {
        default = { "lsp", "path", "snippets", "buffer" },
        providers = {
          snippets = {
            opts = {
              friendly_snippets = true,
              search_paths = { vim.fn.stdpath("config") .. "/snippets" },
              extended_filetypes = {
                javascriptreact = { "html" },
                typescriptreact = { "html" },
              },
            },
          },
        },
      },
      fuzzy = { implementation = "prefer_rust_with_warning" },
    })

    vim.lsp.config("*", {
      capabilities = blink.get_lsp_capabilities(),
      root_markers = { ".git" },
    })
  end,
})
