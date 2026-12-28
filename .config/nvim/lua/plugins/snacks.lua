local Snacks = require("snacks")

Snacks.setup({
  bigfile = { enabled = true },
  dashboard = {
    enabled = true,
    preset = {
      header = [[
███╗   ██╗███████╗ ██████╗ ██╗   ██╗██╗███╗   ███╗
████╗  ██║██╔════╝██╔═══██╗██║   ██║██║████╗ ████║
██╔██╗ ██║█████╗  ██║   ██║██║   ██║██║██╔████╔██║
██║╚██╗██║██╔══╝  ██║   ██║╚██╗ ██╔╝██║██║╚██╔╝██║
██║ ╚████║███████╗╚██████╔╝ ╚████╔╝ ██║██║ ╚═╝ ██║
╚═╝  ╚═══╝╚══════╝ ╚═════╝   ╚═══╝  ╚═╝╚═╝     ╚═╝]],
      keys = {
        { icon = " ", key = "f", desc = "Find File", action = ":lua Snacks.picker.files()" },
        { icon = " ", key = "n", desc = "New File", action = ":ene | startinsert" },
        { icon = " ", key = "g", desc = "Find Text", action = ":lua Snacks.picker.grep()" },
        { icon = " ", key = "r", desc = "Recent Files", action = ":lua Snacks.picker.recent()" },
        { icon = " ", key = "p", desc = "Projects", action = ":lua Snacks.picker.projects()" },
        {
          icon = " ",
          key = "c",
          desc = "Config",
          action = ':lua Snacks.picker.files({ cwd = vim.fn.stdpath("config") })',
        },
        { icon = "󰒲 ", key = "u", desc = "Update Plugins", action = ":lua vim.pack.update()" },
        { icon = " ", key = "q", desc = "Quit", action = ":qa" },
      },
    },
    sections = {
      { section = "header" },
      { pane = 1, icon = " ", title = "Keymaps", section = "keys", indent = 2, padding = 1 },
      {
        pane = 1,
        icon = " ",
        title = "Recent Files",
        section = "recent_files",
        cwd = true,
        indent = 2,
        padding = 1,
      },
      { pane = 1, icon = " ", title = "Projects", section = "projects", indent = 2, padding = 1 },
      function()
        vim.g.nvs_startup_ms = vim.g.nvs_startup_ms
          or ((vim.uv.hrtime() - (vim.g.nvs_start_time or vim.uv.hrtime())) / 1e6)
        local count = #vim.pack.get(nil, { info = false })
        return {
          align = "center",
          text = {
            { "⚡ Neovim loaded ", hl = "footer" },
            { count .. " plugins", hl = "special" },
            { string.format(" in %.2fms", vim.g.nvs_startup_ms), hl = "footer" },
          },
        }
      end,
    },
  },
  explorer = { enabled = true },
  gitbrowse = { enabled = true },
  image = { enabled = true },
  indent = {
    enabled = true,
    animate = { enabled = false },
    chunk = { enabled = true },
  },
  input = { enabled = true },
  lazygit = {
    config = {
      os = {
        edit = 'nvim --server "$NVIM" --remote-send \'<C-\\><C-n>:close<CR>\' && nvim --server "$NVIM" --remote {{filename}}',
        editAtLine = 'nvim --server "$NVIM" --remote-send \'<C-\\><C-n>:close<CR>\' && nvim --server "$NVIM" --remote {{filename}} && nvim --server "$NVIM" --remote-send \':{{line}}<CR>\'',
      },
    },
  },
  notifier = {
    enabled = true,
    timeout = 3000,
    -- Always render a text label next to the icon (falls back to "Notify")
    style = function(buf, notif, ctx)
      local title = (notif.title and notif.title ~= "") and notif.title or "Notify"
      ctx.opts.title = { { " " .. vim.trim(notif.icon .. " " .. title) .. " ", ctx.hl.title } }
      ctx.opts.title_pos = "center"
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(notif.msg, "\n"))
    end,
  },
  picker = {
    enabled = true,
    sources = {
      explorer = {
        layout = { layout = { position = "right" } },
      },
    },
  },
  quickfile = { enabled = true },
  scope = { enabled = true },
  statuscolumn = {
    enabled = true,
    folds = { open = true, git_hl = true },
  },
  terminal = {
    win = {
      position = "float",
      border = "rounded",
      width = 0.8,
      height = 0.8,
      on_win = function(self)
        require("config.terminal").on_win(self)
      end,
    },
  },
  words = { enabled = true },
})

local map = vim.keymap.set

-- Top-level
map("n", "<leader><space>", function()
  Snacks.picker.files()
end, { desc = "Find Files" })
map("n", "<leader>,", function()
  Snacks.picker.buffers()
end, { desc = "Buffers" })
map("n", "<leader>/", function()
  Snacks.picker.grep()
end, { desc = "Grep" })
map("n", "<leader>:", function()
  Snacks.picker.command_history()
end, { desc = "Command History" })
map("n", "<leader>e", function()
  Snacks.explorer()
end, { desc = "Explorer" })

-- Find (<leader>f)
map("n", "<leader>fb", function()
  Snacks.picker.buffers()
end, { desc = "Buffers" })
map("n", "<leader>fB", function()
  Snacks.picker.buffers({ hidden = true, nofile = true })
end, { desc = "Buffers (all)" })
map("n", "<leader>fc", function()
  Snacks.picker.files({ cwd = vim.fn.stdpath("config") })
end, { desc = "Find Config File" })
map("n", "<leader>ff", function()
  Snacks.picker.files()
end, { desc = "Find Files" })
map("n", "<leader>fg", function()
  Snacks.picker.git_files()
end, { desc = "Find Files (git-files)" })
map("n", "<leader>fp", function()
  Snacks.picker.projects()
end, { desc = "Projects" })
map("n", "<leader>fr", function()
  Snacks.picker.recent()
end, { desc = "Recent" })
map("n", "<leader>fR", function()
  Snacks.picker.recent({ filter = { cwd = true } })
end, { desc = "Recent (cwd)" })

-- Git (<leader>g)
map("n", "<leader>gg", function()
  Snacks.lazygit()
end, { desc = "Lazygit" })
map("n", "<leader>gb", function()
  Snacks.picker.git_branches({
    actions = {
      diffview = function(picker, item)
        if not item then
          return
        end
        local ref = (item.branch and item.branch:gsub("^remotes/", "")) or item.commit
        if not ref then
          return
        end
        picker:close()
        vim.schedule(function()
          vim.cmd("DiffviewOpen --merge-base " .. vim.fn.fnameescape(ref))
        end)
      end,
    },
    win = {
      input = {
        keys = {
          ["<c-o>"] = { "diffview", mode = { "n", "i" }, desc = "Diffview Current vs Branch" },
        },
      },
      list = {
        keys = {
          ["<c-o>"] = { "diffview", desc = "Diffview Current vs Branch" },
        },
      },
    },
  })
end, { desc = "Git Branches" })
map("n", "<leader>gl", function()
  Snacks.picker.git_log()
end, { desc = "Git Log" })
map("n", "<leader>gf", function()
  Snacks.picker.git_log_file()
end, { desc = "Git Log File" })
map("n", "<leader>gL", function()
  Snacks.picker.git_log_line()
end, { desc = "Git Log Line" })
map("n", "<leader>gs", function()
  Snacks.picker.git_status()
end, { desc = "Git Status" })
map("n", "<leader>gS", function()
  Snacks.picker.git_stash()
end, { desc = "Git Stash" })
map({ "n", "x" }, "<leader>gB", function()
  Snacks.gitbrowse()
end, { desc = "Git Browse" })
map({ "n", "x" }, "<leader>gY", function()
  Snacks.gitbrowse({
    open = function(url)
      vim.fn.setreg("+", url)
      vim.notify("Copied " .. url, vim.log.levels.INFO, { title = "Git" })
    end,
  })
end, { desc = "Copy Git URL" })

-- Git Hunks (<leader>gh)
local function git_base_ref(root)
  for _, ref in ipairs({ "origin/HEAD", "@{upstream}", "origin/main", "origin/master" }) do
    local res = vim.system({ "git", "-C", root, "merge-base", ref, "HEAD" }):wait()
    if res.code == 0 then
      return ref
    end
  end
end

map("n", "<leader>ghd", function()
  Snacks.picker.git_diff()
end, { desc = "Git Diff Hunks" })
map("n", "<leader>ghD", function()
  local root = Snacks.git.get_root()
  if not root then
    vim.notify("Not inside a git repository", vim.log.levels.WARN, { title = "Git" })
    return
  end
  local base = git_base_ref(root)
  if not base then
    vim.notify("No origin or upstream base branch found", vim.log.levels.WARN, { title = "Git" })
    return
  end
  Snacks.picker.git_diff({ cwd = root, base = base, group = true })
end, { desc = "Git Diff Origin" })

-- Search (<leader>s)
map("n", '<leader>s"', function()
  Snacks.picker.registers()
end, { desc = "Registers" })
map("n", "<leader>s/", function()
  Snacks.picker.search_history()
end, { desc = "Search History" })
map("n", "<leader>sa", function()
  Snacks.picker.autocmds()
end, { desc = "Autocmds" })
map("n", "<leader>sb", function()
  Snacks.picker.lines()
end, { desc = "Buffer Lines" })
map("n", "<leader>sB", function()
  Snacks.picker.grep_buffers()
end, { desc = "Grep Open Buffers" })
map("n", "<leader>sc", function()
  Snacks.picker.command_history()
end, { desc = "Command History" })
map("n", "<leader>sC", function()
  Snacks.picker.commands()
end, { desc = "Commands" })
map("n", "<leader>sd", function()
  Snacks.picker.diagnostics()
end, { desc = "Diagnostics" })
map("n", "<leader>sD", function()
  Snacks.picker.diagnostics_buffer()
end, { desc = "Buffer Diagnostics" })
map("n", "<leader>sg", function()
  Snacks.picker.grep()
end, { desc = "Grep" })
map("n", "<leader>sh", function()
  Snacks.picker.help()
end, { desc = "Help Pages" })
map("n", "<leader>sH", function()
  Snacks.picker.highlights()
end, { desc = "Highlights" })
map("n", "<leader>si", function()
  Snacks.picker.icons()
end, { desc = "Icons" })
map("n", "<leader>sj", function()
  Snacks.picker.jumps()
end, { desc = "Jumps" })
map("n", "<leader>sk", function()
  Snacks.picker.keymaps()
end, { desc = "Keymaps" })
map("n", "<leader>sl", function()
  Snacks.picker.loclist()
end, { desc = "Location List" })
map("n", "<leader>sm", function()
  Snacks.picker.marks()
end, { desc = "Marks" })
map("n", "<leader>sM", function()
  Snacks.picker.man()
end, { desc = "Man Pages" })
map("n", "<leader>sq", function()
  Snacks.picker.qflist()
end, { desc = "Quickfix List" })
map("n", "<leader>sR", function()
  Snacks.picker.resume()
end, { desc = "Resume" })
map("n", "<leader>ss", function()
  Snacks.picker.lsp_symbols()
end, { desc = "LSP Symbols" })
map("n", "<leader>sS", function()
  Snacks.picker.lsp_workspace_symbols()
end, { desc = "LSP Workspace Symbols" })
map("n", "<leader>su", function()
  Snacks.picker.undo()
end, { desc = "Undotree" })
map({ "n", "x" }, "<leader>sw", function()
  Snacks.picker.grep_word()
end, { desc = "Visual selection or word" })

-- Buffers (<leader>b)
map("n", "<leader>bd", function()
  Snacks.bufdelete()
end, { desc = "Delete Buffer" })
map("n", "<leader>bo", function()
  Snacks.bufdelete.other()
end, { desc = "Delete Other Buffers" })
map("n", "<leader>bi", function()
  Snacks.bufdelete.invisible()
end, { desc = "Delete Invisible Buffers" })

-- Notifications (<leader>n) - matches your main config
map("n", "<leader>ns", function()
  Snacks.picker.notifications()
end, { desc = "Show Notifications" })
map("n", "<leader>nh", function()
  Snacks.notifier.show_history()
end, { desc = "Notification History" })
map("n", "<leader>nd", function()
  Snacks.notifier.hide()
end, { desc = "Dismiss All Notifications" })

-- UI & terminal
map("n", "<leader>uC", function()
  Snacks.picker.colorschemes()
end, { desc = "Colorschemes" })
map({ "n", "t" }, "<C-/>", function()
  require("config.terminal").toggle()
end, { desc = "Toggle Terminal" })
