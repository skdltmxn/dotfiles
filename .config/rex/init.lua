local TERMINAL = "com.superlogical.terminal"
local DIRECTION_KEYS = { h = "left", j = "down", k = "up", l = "right" }

-- keymap.conf:3 send-prefix
rex.bind("ctrl+s>ctrl+s", "pane.send_key", { key = "ctrl+s" })

-- Splits
rex.bind("ctrl+s>shift+\\", "pane.split", { direction = "right" })
rex.bind("ctrl+s>-", "pane.split", { direction = "down" })

rex.bind("ctrl+s>r", "client.config.reload")

-- Tabs
rex.bind("alt+p", "client.tab.previous")
rex.bind("alt+n", "client.tab.next")
-- keymap.conf:35 last-window. Rex has no last-tab action; this goes back to the
-- previously focused pane, which is the previous tab only if focus came from there.
-- It walks the history rather than toggling: a second press goes one step further back.
rex.bind("ctrl+s>shift+6", "client.navigate.back")

-- Pane focus
rex.bind("alt+left", "pane.focus", { direction = "left" })
rex.bind("alt+right", "pane.focus", { direction = "right" })
rex.bind("alt+up", "pane.focus", { direction = "up" })
rex.bind("alt+down", "pane.focus", { direction = "down" })

-- keymap.conf:14-20 vim-tmux-navigator: ctrl+h/j/k/l move between panes, except
-- that vim and fzf keep the key for their own window and list navigation.
local function is_vim_or_fzf(command)
	local name = command:match("[^/]+$"):lower()
	if name:find("fzf", 1, true) then
		return true
	end

	local editor = name:gsub("diff$", "")
	return editor:match("^g?view$") ~= nil or editor:match("^g?n?vim?x?$") ~= nil
end

-- Commands of the running processes in a process group. zsh's fzf widgets (ctrl+r,
-- fzf-tab) run fzf under the shell without making it the terminal's foreground
-- process, so the foreground name alone misses them.
local function commands_in_process_group(leader_pid)
	local result, err = rex.exec({ "/bin/ps", "-o", "state=,comm=", "-g", tostring(leader_pid) })
	if result == nil then
		error(err, 0)
	end
	-- ps exits 1 without output when the group has gone; that is "no commands".
	if not result.ok and result.stderr ~= "" then
		error(result.stderr, 0)
	end

	local commands = {}
	for line in result.stdout:gmatch("[^\n]+") do
		local state, command = line:match("^%s*(%S+)%s+(.-)%s*$")
		-- Stopped and zombie processes, such as a suspended vim, do not take keys.
		if state and not state:match("^[TXZ]") then
			table.insert(commands, command)
		end
	end
	return commands
end

local function pane_runs_vim_or_fzf()
	-- When the process cannot be read (a block that is not a terminal, or a failed
	-- call), fall back to moving focus rather than leaving the key dead.
	local process = rex.block.call(TERMINAL, "process", {})
	local foreground = process and process.foreground
	if not foreground then
		return false
	end
	if is_vim_or_fzf(foreground.name) then
		return true
	end

	for _, command in ipairs(commands_in_process_group(foreground.pid)) do
		if is_vim_or_fzf(command) then
			return true
		end
	end
	return false
end

rex.action({
	name = "focus_pane_or_send_key",
	title = "Focus Pane, or Send the Key to Vim and fzf",
	args = { direction = "string", key = "string" },
	run = function(ctx, args)
		if pane_runs_vim_or_fzf() then
			rex.client.queue("pane.send_key", { key = args.key })
		else
			rex.client.queue("pane.focus", { direction = args.direction })
		end
	end,
})

for key, direction in pairs(DIRECTION_KEYS) do
	local chord = "ctrl+" .. key
	rex.bind(chord, "focus_pane_or_send_key", { direction = direction, key = chord })
end

-- keymap.conf:30 clear-history. Rex clears the screen too, keeping the current line.
rex.bind("ctrl+x", TERMINAL .. ".clear")

-- keymap.conf:32-33 swap-pane -D/-U: swap with the next or previous pane in layout
-- order, as tmux does, rather than with the pane in a screen direction.
local function find_sibling_blocks(view, block_id)
	for _, window in ipairs(view.windows or {}) do
		for _, layer in ipairs(window.layers or {}) do
			for index, block in ipairs(layer.blocks or {}) do
				if block.block_id == block_id then
					return layer.blocks, index
				end
			end
		end
	end
end

rex.action({
	name = "swap_pane",
	title = "Swap Pane with Neighbor",
	args = { offset = "integer" },
	run = function(ctx, args)
		local view, view_err = rex.session.view({})
		if view_err ~= nil then
			error(view_err, 0)
		end

		local blocks, index = find_sibling_blocks(view, ctx.block_id)
		if blocks == nil then
			error("swap_pane: no focused pane to swap", 0)
		end
		if #blocks < 2 then
			return
		end

		local neighbor = blocks[(index - 1 + args.offset) % #blocks + 1]
		local _, swap_err = rex.session.swap_blocks({
			block_id = ctx.block_id,
			other_block_id = neighbor.block_id,
		})
		if swap_err ~= nil then
			error(swap_err, 0)
		end
	end,
})

rex.bind("ctrl+s>shift+.", "swap_pane", { offset = 1 })
rex.bind("ctrl+s>shift+,", "swap_pane", { offset = -1 })

-- tmux resized by 6 cells; Rex resizes by a percentage of the split.
local RESIZE_PERCENT = 6
local RESIZE_MODE = "resize"

-- keymap.conf:36-41 bind -r resize and zoom. Rex has no repeat timer, so the first
-- resize enters a mode where h/j/k/l keep resizing and m zooms. Every other key is
-- discarded until escape or enter leaves the mode.
rex.action({
	name = "resize_and_repeat",
	title = "Resize Pane and Keep Resizing",
	args = { direction = "string" },
	run = function(ctx, args)
		rex.client.queue("pane.resize", { direction = args.direction, amount = RESIZE_PERCENT })
		rex.client.queue("client.mode.enter", { name = RESIZE_MODE })
	end,
})

rex.mode(RESIZE_MODE, { exclusive = true })
for key, direction in pairs(DIRECTION_KEYS) do
	rex.bind("ctrl+s>" .. key, "resize_and_repeat", { direction = direction })
	local resize = { direction = direction, amount = RESIZE_PERCENT }
	rex.bind(RESIZE_MODE .. "/" .. key, "pane.resize", resize)
end
rex.bind(RESIZE_MODE .. "/m", "pane.zoom")
-- Escape leaves a mode by default; enter is the extra way out.
rex.bind(RESIZE_MODE .. "/enter", "client.mode.exit")

rex.bind("ctrl+s>m", "pane.zoom")

-- keymap.conf:45 copy mode
rex.bind("ctrl+s>enter", "pane.copy_mode.enter")

-- Map ctrl+p / ctrl+n to up / down arrow keys across all apps.
rex.bind("ctrl+p", "pane.send_key", { key = "up" })
rex.bind("ctrl+n", "pane.send_key", { key = "down" })
