local M = {}

local last_id = 1

local function shell_terminals()
  local list = {}
  for _, t in ipairs(Snacks.terminal.list()) do
    local meta = t.buf and vim.api.nvim_buf_is_valid(t.buf) and vim.b[t.buf].snacks_terminal
    if meta and meta.cmd == nil then
      list[#list + 1] = { term = t, id = meta.id or 1 }
    end
  end
  table.sort(list, function(a, b)
    return a.id < b.id
  end)
  return list
end

local function find(list, pred)
  for i, item in ipairs(list) do
    if pred(item) then
      return item, i
    end
  end
end

local function relative_dir(cwd, path)
  local target = vim.fs.normalize(vim.fn.expand(path))
  local sub = vim.fs.relpath(cwd, target)
  if sub then
    return sub
  end

  local cp = vim.split(cwd, "/", { plain = true, trimempty = true })
  local tp = vim.split(target, "/", { plain = true, trimempty = true })
  local common = 0
  while common < #cp and common < #tp and cp[common + 1] == tp[common + 1] do
    common = common + 1
  end
  if common == 0 then
    return vim.fn.fnamemodify(target, ":~")
  end

  local out = {}
  for _ = common + 1, #cp do
    out[#out + 1] = ".."
  end
  for i = common + 1, #tp do
    out[#out + 1] = tp[i]
  end
  return table.concat(out, "/")
end

local function shorten_dir(dir)
  local parts = vim.split(dir, "/", { plain = true })
  for i = 1, #parts - 1 do
    local p = parts[i]
    parts[i] = vim.fn.strcharpart(p, 0, p:sub(1, 1) == "." and 2 or 1)
  end
  return table.concat(parts, "/")
end

local function parse_proc(buf)
  local first = (vim.b[buf].term_title or ""):match("^([^%s]+)")
  if first and not first:find("^[~/]") and not first:find("/") then
    return first
  end
  return vim.fn.fnamemodify(vim.o.shell, ":t")
end

function M.refresh_title(active)
  if not (active and active.win and vim.api.nvim_win_is_valid(active.win)) then
    return
  end
  if vim.api.nvim_win_get_config(active.win).relative == "" then
    return
  end

  local cwd = vim.fs.normalize(vim.fn.getcwd())
  local parsed, dirs = {}, {}
  for _, item in ipairs(shell_terminals()) do
    local dir = relative_dir(cwd, vim.b[item.term.buf].nvs_term_cwd or cwd)
    parsed[#parsed + 1] = { item = item, proc = parse_proc(item.term.buf), dir = dir }
    dirs[dir] = true
  end

  local multi_dir, chunks = vim.tbl_count(dirs) > 1, {}
  for i, p in ipairs(parsed) do
    if i > 1 then
      chunks[#chunks + 1] = { "│", "FloatBorder" }
    end
    local label = multi_dir and (shorten_dir(p.dir) .. ":" .. p.proc) or p.proc
    local hl = p.item.term.buf == active.buf and "Title" or "Comment"
    chunks[#chunks + 1] = { string.format(" %d: %s ", i, label), hl }
  end

  if #chunks > 0 then
    pcall(vim.api.nvim_win_set_config, active.win, { title = chunks, title_pos = "left" })
  end
end

local function hide_others(keep_id)
  for _, item in ipairs(shell_terminals()) do
    if item.id ~= keep_id and item.term:win_valid() then
      item.term:hide()
    end
  end
end

local function open_id(id)
  last_id = id
  hide_others(id)
  local term = Snacks.terminal.get(nil, { count = id })
  if term then
    term:show()
    term:focus()
    M.refresh_title(term)
  end
end

function M.toggle()
  local list, count = shell_terminals(), vim.v.count
  if count > 0 then
    local item = list[count]
    local id = item and item.id or ((#list > 0 and list[#list].id or 0) + 1)
    hide_others(id)
    last_id = id
    local term = Snacks.terminal.toggle(nil, { count = id })
    if term and term:win_valid() then
      M.refresh_title(term)
    end
    return
  end

  local cur_buf = vim.api.nvim_get_current_buf()
  local cur = find(list, function(x)
    return x.term.buf == cur_buf
  end)
  if cur then
    last_id = cur.id
    cur.term:hide()
    return
  end

  local target = find(list, function(x)
    return x.id == last_id
  end) or list[1]
  open_id(target and target.id or last_id)
end

function M.new()
  local list = shell_terminals()
  open_id((#list > 0 and list[#list].id or 0) + 1)
end

function M.goto_tab(idx)
  local item = shell_terminals()[idx]
  if item then
    open_id(item.id)
  end
end

function M.cycle(step)
  local list = shell_terminals()
  if #list <= 1 then
    return
  end
  local _, idx = find(list, function(x)
    return x.term.buf == vim.api.nvim_get_current_buf()
  end)
  open_id(list[((idx or 1) - 1 + step) % #list + 1].id)
end

function M.close()
  local list, cur_buf = shell_terminals(), vim.api.nvim_get_current_buf()
  local _, idx = find(list, function(x)
    return x.term.buf == cur_buf
  end)
  local fallback = idx and (list[idx - 1] or list[idx + 1])

  if vim.api.nvim_buf_is_valid(cur_buf) then
    -- Suppress snacks.terminal's "Terminal exited with code -1" notification on intentional kill
    for _, au in ipairs(vim.api.nvim_get_autocmds({ event = "TermClose", buffer = cur_buf })) do
      vim.api.nvim_del_autocmd(au.id)
    end
    vim.api.nvim_buf_delete(cur_buf, { force = true })
  end
  if fallback then
    open_id(fallback.id)
  end
end

function M.on_win(self)
  local meta = self.buf and vim.api.nvim_buf_is_valid(self.buf) and vim.b[self.buf].snacks_terminal
  if not meta or meta.cmd ~= nil then
    return
  end
  last_id = meta.id or last_id
  M.refresh_title(self)
  if vim.b[self.buf].nvs_term_keys then
    return
  end

  vim.b[self.buf].nvs_term_keys = true
  vim.b[self.buf].nvs_term_cwd = vim.fn.getcwd()
  local bmap = function(lhs, rhs, desc)
    vim.keymap.set({ "t", "n" }, lhs, rhs, { buffer = self.buf, silent = true, desc = desc })
  end
  bmap("<A-t>", M.new, "New Terminal Tab")
  bmap("<A-w>", M.close, "Kill Terminal Tab")
  bmap("<A-h>", function()
    M.cycle(-1)
  end, "Prev Terminal Tab")
  bmap("<A-l>", function()
    M.cycle(1)
  end, "Next Terminal Tab")
  for i = 1, 9 do
    bmap("<A-" .. i .. ">", function()
      M.goto_tab(i)
    end, "Terminal Tab " .. i)
  end

  -- Track real cwd via OSC 7 and process changes via OSC 0/2
  vim.api.nvim_create_autocmd("TermRequest", {
    buffer = self.buf,
    callback = function(ev)
      local seq = ev.data and ev.data.sequence or ""
      local osc7 = seq:match("^\27%]7;file://[^/]*(/.*)")
      if osc7 then
        vim.b[self.buf].nvs_term_cwd = osc7:gsub("%%(%x%x)", function(h)
          return string.char(tonumber(h, 16))
        end)
      elseif not seq:match("^\27%][02];") then
        return
      end
      vim.schedule(function()
        M.refresh_title(self)
      end)
    end,
  })

  -- Switch to a remaining tab if the user exits via `exit` / Ctrl-D
  vim.api.nvim_create_autocmd("BufWipeout", {
    buffer = self.buf,
    once = true,
    callback = function()
      if vim.v.exiting ~= vim.NIL then
        return
      end
      vim.schedule(function()
        local remaining = shell_terminals()
        if #remaining > 0 and not find(remaining, function(x)
          return x.term:win_valid()
        end) then
          open_id(remaining[#remaining].id)
        end
      end)
    end,
  })
end

return M
