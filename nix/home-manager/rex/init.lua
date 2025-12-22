-- reload after `hms`: `rex config reload`

local P = "ctrl+a>"
local TERMINAL = "com.superlogical.terminal"
local config_home = os.getenv("XDG_CONFIG_HOME")
  or (os.getenv("HOME") .. "/.config")

local function prefix(key, action, args)
  rex.bind(P .. key, action, args)
end

-- send-prefix (for shell or nested tmux)
rex.bind("ctrl+tab", "pane.send_key", { key = "ctrl+a" })

-- Tabs
-- Rex has no `last-window` action and the server view's active_window_id
-- doesn't update when the client switches tabs, so derive the active tab
-- from the focused block and track { prev, cur } per session in memory.
local tab_history = {}

local function tabs(ctx)
  local view = rex.session.view({ session_id = ctx.session_id })
  if not view then
    return nil, {}
  end
  local ids, current = {}, nil
  for i, w in ipairs(view.windows or {}) do
    ids[i] = w.window_id
    for _, layer in ipairs(w.layers or {}) do
      for _, b in ipairs(layer.blocks or {}) do
        if b.block_id == ctx.block_id then
          current = w.window_id
        end
      end
    end
  end
  return current or view.active_window_id, ids
end

local function index_of(ids, id)
  for i, v in ipairs(ids) do
    if v == id then
      return i
    end
  end
end

rex.action({
  name = "goto_tab",
  title = "Go to Tab",
  category = "Tab",
  args = { index = "integer?", offset = "integer?" },
  run = function(ctx, args)
    local current, ids = tabs(ctx)
    local i = args.index
    if args.offset then
      local pos = index_of(ids, current)
      i = pos and #ids > 0 and (pos - 1 + args.offset) % #ids + 1
    elseif i == -1 then
      i = #ids
    end
    local to = i and ids[i]
    if current and to and to ~= current then
      tab_history[ctx.session_id] = { prev = current, cur = to }
    end
    if args.offset == 1 then
      rex.client.queue("client.tab.next")
    elseif args.offset == -1 then
      rex.client.queue("client.tab.previous")
    elseif args.index then
      rex.client.queue("client.tab.goto", { index = args.index })
    end
  end,
})

rex.action({
  name = "last_tab",
  title = "Go to Last Tab",
  category = "Tab",
  keywords = "previous recent last-window toggle",
  run = function(ctx, _args)
    local h = tab_history[ctx.session_id]
    local current, ids = tabs(ctx)
    if not h or not current then
      return
    end
    local target = h.prev
    if h.cur and h.cur ~= current and index_of(ids, h.cur) then
      target = h.cur
    end
    local i = target and target ~= current and index_of(ids, target)
    if i then
      tab_history[ctx.session_id] = { prev = current, cur = target }
      rex.client.queue("client.tab.goto", { index = i })
    end
  end,
})

rex.action({
  name = "new_tab",
  title = "New Tab (remember last)",
  category = "Tab",
  run = function(ctx, _args)
    local current = tabs(ctx)
    if current then
      tab_history[ctx.session_id] = { prev = current }
    end
    rex.client.queue("client.tab.new")
  end,
})

prefix("a", "last_tab")
prefix("c", "new_tab")
prefix("n", "goto_tab", { offset = 1 })
prefix("p", "goto_tab", { offset = -1 })
prefix(",", "client.tab.rename")
prefix("shift+7", "client.tab.close") -- &
for i = 1, 9 do
  prefix(tostring(i), "goto_tab", { index = i })
end
prefix("0", "goto_tab", { index = -1 })

-- Panes
prefix("shift+5", "pane.split", { direction = "right" }) -- %
prefix("shift+'", "pane.split", { direction = "down" }) -- "
prefix("v", "pane.split", { direction = "right" })
prefix("z", "pane.zoom")

-- block.close closes the tab when closing its last pane (unlike pane.close)
local function close_pane(ctx, _ev)
  local block_id = ctx.block_id
  if not block_id then
    local view = rex.session.view({ session_id = ctx.session_id })
    for _, w in ipairs((view and view.windows) or {}) do
      if w.window_id == view.active_window_id then
        block_id = w.focused_block_id
      end
    end
  end
  if not block_id then
    return false
  end
  local _, err = rex.call("block.close", {
    session_id = ctx.session_id,
    block_id = block_id,
  })
  if err then
    rex.log("warn", "close_pane: " .. err)
  end
  return true
end
rex.bind(P .. "x", close_pane)
prefix("shift+1", "pane.move_to_new_tab") -- !
prefix("f", "pane.new_floating")
prefix("shift+f", "pane.float") -- F
prefix("m", "pane.minimize_floating")
prefix("o", "pane.focus_next")
prefix(";", "pane.focus_previous")
prefix("shift+e", "pane.balance") -- E

for _, dir in ipairs({ "left", "right", "up", "down" }) do
  prefix(dir, "pane.focus", { direction = dir })
  prefix("ctrl+" .. dir, "pane.resize", { direction = dir, amount = 2 })
  prefix("alt+" .. dir, "pane.resize", { direction = dir, amount = 10 })
end

rex.mode("resize", { exclusive = true })
prefix("shift+r", "client.mode.enter", { name = "resize" })
for key, dir in pairs({
  h = "left", j = "down", k = "up", l = "right",
  left = "left", down = "down", up = "up", right = "right",
}) do
  rex.bind("resize/" .. key, "pane.resize", { direction = dir })
  rex.bind("resize/shift+" .. key, "pane.resize", { direction = dir, amount = 15 })
end
rex.bind("resize/=", "pane.balance")
rex.bind("resize/enter", "client.mode.exit")

-- Sessions
local function list_session_ids()
  local res, err = rex.call("session.list", {})
  if not res then
    return nil, err
  end
  local ids = {}
  for _, s in ipairs(res.sessions or {}) do
    ids[#ids + 1] = s.session_id
  end
  return ids
end

rex.action({
  name = "select_session_n",
  title = "Go to Session by Number",
  category = "Session",
  args = { index = "integer" },
  run = function(_ctx, args)
    local ids = assert(list_session_ids())
    local id = ids[args.index]
    if id then
      rex.client.queue("session.select", { session_id = id })
    end
  end,
})

rex.action({
  name = "move_session",
  title = "Move Session",
  category = "Session",
  keywords = "reorder session order earlier later",
  args = { offset = "integer" },
  run = function(ctx, args)
    local ids = assert(list_session_ids())
    local from
    for i, id in ipairs(ids) do
      if id == ctx.session_id then
        from = i
      end
    end
    if not from then
      return
    end
    local to = math.max(1, math.min(#ids, from + args.offset))
    if to == from then
      return
    end
    -- session.move inserts before before_session_id (or at end if nil)
    local before = ids[to]
    if to > from then
      before = ids[to + 1]
    end
    assert(rex.call("session.move", {
      session_id = ctx.session_id,
      before_session_id = before,
    }))
  end,
})

for i = 1, 9 do
  prefix("s>" .. i, "select_session_n", { index = i })
end
prefix("s>s", "session.switch")
prefix("s>shift+,", "move_session", { offset = -1 }) -- <
prefix("s>shift+.", "move_session", { offset = 1 }) -- >
prefix("shift+4", "session.rename") -- $
prefix("shift+9", "session.previous") -- (
prefix("shift+0", "session.next") -- )
prefix("r", "client.config.reload")
prefix("shift+;", "client.palette.toggle") -- :
prefix("shift+/", "client.palette.toggle") -- ?
prefix("/", "client.find.open")

-- Copy mode
prefix("[", "pane.copy_mode.enter")
rex.bind("copy/ctrl+c", "pane.copy_mode.exit")
rex.bind("copy/[", "pane.copy_mode.select", { mode = "char" })
rex.bind("copy/]", "pane.copy") -- copy without exiting copy mode
rex.unbind("copy/enter")

-- vim-tmux-navigator
-- Pass C-h/j/k/l through when vim/fzf is foreground; at its window edge,
-- nvim runs `rex focus <dir>` to move to the adjacent Rex pane.
local function is_vim(ctx)
  local proc = rex.block.call(TERMINAL, "process", { block_id = ctx.block_id })
  local fg = proc and proc.foreground
  if not fg or not fg.name then
    return false
  end
  local name = fg.name:gsub("^%.", ""):gsub("%-wrapped$", "")
  return name:match("^g?n?vim?x?$") ~= nil
    or name:match("^g?n?vim?diff$") ~= nil
    or name == "view"
    or name == "fzf"
end

for key, dir in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  rex.bind("ctrl+" .. key, function(ctx, _ev)
    if is_vim(ctx) then
      return false
    end
    local _, err = rex.session.focus_direction({ direction = dir, wrap = false })
    return err == nil
  end)
  rex.bind("copy/ctrl+" .. key, "pane.focus", { direction = dir })
end

-- Ghostty keybinds
rex.bind("cmd+-", "client.font.decrease")
rex.bind("cmd+=", "client.font.increase")
rex.bind("cmd+0", "client.font.reset")
rex.bind("cmd+n", "client.window.new")
rex.bind("cmd+w", close_pane)

-- Theme (run "Import Gruvbox Theme" from the command palette once)
rex.action({
  name = "import_theme",
  title = "Import Gruvbox Theme",
  category = "View",
  keywords = "theme gruvbox ghostty colors palette",
  run = function(_ctx, _args)
    rex.client.queue("client.theme.import", {
      path = config_home .. "/rex/themes/gruvbox-dark-hard.ghostty",
    })
  end,
})
