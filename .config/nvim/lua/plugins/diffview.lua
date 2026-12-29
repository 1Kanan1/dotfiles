local loaded = false
local pre_bufs = {}
local ephemeral_bufs = {}

local function is_diffview_tab()
  if not loaded then
    return false
  end
  local ok, lib = pcall(require, "diffview.lib")
  return ok and lib.get_current_view() ~= nil
end

local function has_active_diffview()
  if not loaded then
    return false
  end
  local ok, lib = pcall(require, "diffview.lib")
  if not ok or not lib.views then
    return false
  end
  for _, view in pairs(lib.views) do
    if view.tabpage and vim.api.nvim_tabpage_is_valid(view.tabpage) then
      return true
    end
  end
  return false
end

local function refresh_bufferline()
  vim.schedule(function()
    if _G.nvim_bufferline then
      pcall(_G.nvim_bufferline)
    else
      local listed = 0
      for _, b in ipairs(vim.api.nvim_list_bufs()) do
        if vim.api.nvim_buf_is_valid(b) and vim.bo[b].buflisted then
          listed = listed + 1
        end
      end
      vim.o.showtabline = listed > 1 and 2 or 0
    end
    vim.cmd("redrawtabline")
  end)
end

local group = vim.api.nvim_create_augroup("nvs_diffview", { clear = true })

-- Snapshot listed buffers before leaving a normal tab so diffview-only opens stay unlisted
vim.api.nvim_create_autocmd("TabLeave", {
  group = group,
  callback = function()
    if is_diffview_tab() then
      return
    end
    if not has_active_diffview() then
      pre_bufs = {}
    end
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].buflisted then
        pre_bufs[buf] = true
      end
    end
  end,
})

-- Promote a diffview-opened buffer if the user opens it in a normal tab (e.g. gf)
vim.api.nvim_create_autocmd("BufWinEnter", {
  group = group,
  callback = function(ev)
    local buf = ev.buf
    if not ephemeral_bufs[buf] then
      return
    end
    if is_diffview_tab() then
      if not vim.bo[buf].modified then
        vim.bo[buf].buflisted = false
        refresh_bufferline()
      end
    else
      ephemeral_bufs[buf] = nil
      vim.b[buf].diffview_ephemeral = nil
      pre_bufs[buf] = true
      vim.bo[buf].buflisted = true
      refresh_bufferline()
    end
  end,
})

local function load_diffview()
  if loaded then
    return
  end
  loaded = true
  vim.cmd.packadd("diffview-plus.nvim")
  require("diffview").setup({
    enhanced_diff_hl = true,
    clean_up_buffers = true,
    file_panel = {
      win_config = {
        position = "bottom",
        height = 16,
      },
    },
    hooks = {
      diff_buf_win_enter = function(bufnr)
        if not bufnr or not vim.api.nvim_buf_is_valid(bufnr) then
          return
        end
        if vim.bo[bufnr].buftype == "" and not pre_bufs[bufnr] and not vim.bo[bufnr].modified then
          ephemeral_bufs[bufnr] = true
          vim.b[bufnr].diffview_ephemeral = true
          vim.bo[bufnr].buflisted = false
        end
        refresh_bufferline()
      end,
      view_closed = function()
        if has_active_diffview() then
          return
        end
        for buf in pairs(ephemeral_bufs) do
          if vim.api.nvim_buf_is_valid(buf) then
            vim.b[buf].diffview_ephemeral = nil
            if vim.bo[buf].modified then
              vim.bo[buf].buflisted = true
            else
              pcall(vim.api.nvim_buf_delete, buf, { force = false })
            end
          end
        end
        ephemeral_bufs = {}
        pre_bufs = {}
        refresh_bufferline()
      end,
    },
    keymaps = {
      view = {
        { "n", "q", "<cmd>DiffviewClose<cr>", { desc = "Close Diffview" } },
      },
      file_panel = {
        { "n", "q", "<cmd>DiffviewClose<cr>", { desc = "Close Diffview" } },
      },
      file_history_panel = {
        { "n", "q", "<cmd>DiffviewClose<cr>", { desc = "Close Diffview" } },
      },
    },
  })
end

vim.api.nvim_create_autocmd("CmdUndefined", {
  pattern = "Diffview*",
  once = true,
  callback = load_diffview,
})

local function diffview_cmd(cmd)
  return function()
    load_diffview()
    vim.cmd(cmd)
  end
end

local function current_git_branch()
  local root = Snacks.git.get_root()
  if not root then
    return nil
  end
  local res = vim.system({ "git", "-C", root, "branch", "--show-current" }, { text = true }):wait()
  local branch = res.code == 0 and vim.trim(res.stdout or "") or ""
  if branch ~= "" then
    return branch
  end
  res = vim.system({ "git", "-C", root, "rev-parse", "--short", "HEAD" }, { text = true }):wait()
  branch = res.code == 0 and vim.trim(res.stdout or "") or ""
  return branch ~= "" and branch or nil
end

local map = vim.keymap.set
map("n", "<leader>gd", diffview_cmd("DiffviewFileHistory %"), { desc = "Diffview File History" })
map("n", "<leader>gD", diffview_cmd("DiffviewToggle"), { desc = "Diffview Toggle" })
map("n", "<leader>gH", diffview_cmd("DiffviewFileHistory"), { desc = "Diffview Repo History" })
map("n", "<leader>gm", function()
  local cur = current_git_branch()
  local title = cur and ("Diffview Current (" .. cur .. ") vs Branch") or "Diffview Current vs Branch"
  Snacks.picker.git_branches({
    all = true,
    title = title,
    transform = function(item)
      return not item.current
    end,
    confirm = function(picker, item)
      if not item then
        return
      end
      local ref = (item.branch and item.branch:gsub("^remotes/", "")) or item.commit
      if not ref then
        return
      end
      picker:close()
      vim.schedule(function()
        load_diffview()
        vim.cmd("DiffviewOpen --merge-base " .. vim.fn.fnameescape(ref))
      end)
    end,
  })
end, { desc = "Diffview Current vs Branch" })
map("x", "<leader>gd", function()
  load_diffview()
  local start_line = vim.fn.line("v")
  local end_line = vim.fn.line(".")
  if start_line > end_line then
    start_line, end_line = end_line, start_line
  end
  vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc>", true, false, true), "nx", false)
  vim.cmd(string.format("%d,%dDiffviewFileHistory", start_line, end_line))
end, { desc = "Diffview Selection History" })
