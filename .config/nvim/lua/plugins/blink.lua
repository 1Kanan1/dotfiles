return {
  "saghen/blink.cmp",
  opts = {
    sources = {
      per_filetype = {
        sql = { inherit_defaults = true, "dadbod" },
      },
      providers = {
        dadbod = {
          name = "LuaDadbod",
          module = "lua-dadbod.completion_blink",
          min_keyword_length = function(ctx)
            -- Allow `alias.`, `schema.`, and an empty keyword right after
            -- FROM/JOIN so <C-space> can list tables there.
            return require("lua-dadbod.completion").min_keyword_length(ctx)
          end,
        },
      },
    },
    completion = {
      documentation = {
        window = {
          border = "rounded",
        },
      },
      menu = {
        border = "rounded",
      },
    },
  },
}
