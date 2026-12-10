local M = {}

-- notation turns a key as wraith's settings name it ("alt+e") into a mapping's notation ("<A-e>").
local function notation(key)
	local prefix = ""
	while true do
		local name, rest = key:match("^(%a+)%+(.+)$")
		local letter = name and ({ ctrl = "C-", alt = "A-", shift = "S-" })[name]
		if not letter then
			break
		end
		prefix, key = prefix .. letter, rest
	end
	if key == "<" then
		key = "lt"
	end
	if prefix == "" and #key == 1 then
		return key
	end
	return "<" .. prefix .. key .. ">"
end

-- spoken writes a mapping's keys the way a person says them: "<A-e>" is alt+e, "<Esc><Esc>" is esc esc.
local function spoken(keys)
	local parts, at = {}, 1
	while at <= #keys do
		local inner = keys:match("^<([^>]+)>", at)
		if inner then
			at = at + #inner + 2
			local prefix = ""
			while inner:match("^[CAS]%-.") do
				prefix = prefix .. ({ C = "ctrl+", A = "alt+", S = "shift+" })[inner:sub(1, 1)]
				inner = inner:sub(3)
			end
			inner = ({ cr = "enter", lt = "<", space = "space" })[inner:lower()]
				or #inner > 1 and inner:lower()
				or inner
			parts[#parts + 1] = prefix .. inner
		else
			parts[#parts + 1] = keys:sub(at, at)
			at = at + 1
		end
	end
	return table.concat(parts, " ")
end

-- configured reads one of wraith's own settings, for the defaults a user already chose there.
local function configured(path, convert)
	local ok, value = pcall(wraith.config.get, path)
	if not ok or value == nil or value == "" then
		return nil
	end
	return convert and convert(value) or value
end

local function fraction(value, low, high, name)
	assert(type(value) == "number" and value >= low and value <= high, name .. " is a fraction of the screen")
	return value
end

local function key(value, name)
	assert(value == false or type(value) == "string" and #value > 0 and #value <= 128, name .. " is a key or false")
	return value
end

-- setup gives wraith its shells and a normal mode over what they print; false leaves a shell or a key out.
function M.setup(options)
	options = options or {}
	for name in pairs(options) do
		assert(
			name == "scratch"
				or name == "side"
				or name == "unfocus"
				or name == "normal"
				or name == "share"
				or name == "restart"
				or name == "command"
				or name == "directory"
				or name == "hints",
			"unknown rift option: " .. tostring(name)
		)
	end
	assert(
		wraith.capabilities.terminals and wraith.capabilities.window_ratios,
		"rift needs a wraith that opens terminal buffers"
	)

	local hints = options.hints == nil or options.hints
	assert(hints == true or hints == false or hints == "tips", 'rift hints is true, false or "tips"')
	local unfocus = key(
		options.unfocus == nil and (configured("keys.terminal_unfocus", notation) or "<C-\\>") or options.unfocus,
		"rift unfocus"
	)
	local enter = key(options.normal == nil and "<Esc><Esc>" or options.normal, "rift normal")
	local share = key(
		options.share == nil and (configured("keys.output_share", notation) or "<C-g>") or options.share,
		"rift share"
	)
	local restart = options.restart == nil and {} or options.restart
	assert(restart == false or type(restart) == "table", "rift restart is a table or false")
	local limit, delay = restart and restart.limit or 3, restart and restart.delay or 150
	assert(type(limit) == "number" and limit >= 0 and limit <= 20, "rift restart limit is 0 to 20")
	assert(type(delay) == "number" and delay >= 50 and delay <= 10000, "rift restart delay is 50 to 10000 milliseconds")
	assert(options.command == nil or type(options.command) == "table", "rift command is a list of arguments")
	assert(options.directory == nil or type(options.directory) == "string", "rift directory is a path")

	local places = {}
	if options.scratch ~= false then
		local scratch = options.scratch == nil and {} or options.scratch
		assert(type(scratch) == "table", "rift scratch is a table or false")
		places.scratch = {
			key = key(
				scratch.key == nil and (configured("keys.terminal_overlay", notation) or "<A-e>") or scratch.key,
				"rift scratch key"
			),
			title = "scratch shell",
			window = function()
				return {
					kind = "float",
					position = "center",
					area = wraith.capabilities.window_area and "screen" or nil,
					width_ratio = scratch.width or configured("terminal.overlay_width") or 0.7,
					height_ratio = scratch.height or configured("terminal.overlay_height") or 0.6,
				}
			end,
		}
		fraction(scratch.width or 0.7, 0.3, 1, "rift scratch width")
		fraction(scratch.height or 0.6, 0.3, 1, "rift scratch height")
	end
	if options.side ~= false then
		local side = options.side == nil and {} or options.side
		assert(type(side) == "table", "rift side is a table or false")
		places.side = {
			key = key(
				side.key == nil and (configured("keys.terminal_split", notation) or "<A-s>") or side.key,
				"rift side key"
			),
			title = "side shell",
			window = function()
				return {
					kind = "split",
					position = "right",
					width_ratio = side.width or configured("terminal.split_width") or 0.4,
				}
			end,
		}
		fraction(side.width or 0.4, 0.2, 0.8, "rift side width")
	end

	local shells, recent = {}, nil
	for name in pairs(places) do
		shells[name] = { restarts = 0, started = 0 }
	end

	local function alive(kind, id)
		return id ~= nil and pcall(wraith[kind].get, id)
	end

	-- title names the shell on its frame, and the keys that act on it unless told otherwise.
	local function title(name, reading, status)
		local place = places[name]
		local parts = { place.title }
		if reading then
			parts[1] = place.title .. " · normal"
		end
		if hints == true or hints == "tips" and (status == nil or status.tips ~= false) then
			if reading then
				parts[#parts + 1] = "i shell"
				parts[#parts + 1] = "r refresh"
				if share then
					parts[#parts + 1] = spoken(share) .. " share"
				end
			else
				if place.key then
					parts[#parts + 1] = spoken(place.key) .. " toggle"
				end
				if enter then
					parts[#parts + 1] = spoken(enter) .. " normal"
				end
			end
		end
		return table.concat(parts, " · ")
	end

	-- live puts the shell itself back in its window, where the keys go to the program again.
	local function live(name, ctx)
		local shell = shells[name]
		if alive("windows", shell.window) and alive("buffers", shell.buffer) then
			wraith.windows.configure(shell.window, {
				buffer_id = shell.buffer,
				title = title(name, false, ctx and ctx.status),
				cursor = { line = 0, column = 0 },
			})
		end
		if alive("buffers", shell.reader) then
			wraith.buffers.delete(shell.reader)
		end
		shell.reader = nil
	end

	-- read shows what the shell has printed as text the cursor moves in: search it, select it, yank it.
	local function read(name)
		local shell = shells[name]
		if not alive("buffers", shell.buffer) or not alive("windows", shell.window) then
			return
		end
		wraith.terminals.text({ buffer = shell.buffer }, function(ctx)
			if not ctx.data.ok then
				wraith.notify(ctx.data.error.message)
				return
			end
			if not alive("windows", shell.window) then
				return
			end
			local lines = ctx.data.result.lines
			if #lines == 0 then
				lines = { "" }
			end
			if alive("buffers", shell.reader) then
				wraith.buffers.set_lines(shell.reader, 0, -1, lines)
			else
				shell.reader = wraith.buffers.create({ name = places[name].title, lines = lines })
				local back = function(inner)
					live(name, inner)
				end
				for _, keys in ipairs({ "i", "a", "q", "<Esc>" }) do
					wraith.buffers.set_keymap(shell.reader, "buffer.normal", keys, back, "return to the shell")
				end
				wraith.buffers.set_keymap(shell.reader, "buffer.normal", "r", function()
					read(name)
				end, "read the shell's text again")
				if share then
					for _, mode in ipairs({ "buffer.normal", "buffer.visual" }) do
						wraith.buffers.set_keymap(shell.reader, mode, share, function(inner)
							wraith.terminals.share(shell.buffer, shell.window)
							live(name, inner)
						end, "share this text, or the selection, with the assistant")
					end
				end
			end
			wraith.windows.configure(shell.window, {
				buffer_id = shell.reader,
				title = title(name, true, ctx.status),
				cursor = { line = #lines - 1, column = 0 },
				mode = "normal",
			})
		end)
	end

	-- open starts the shell if it has none and binds the keys that work while a program has the keyboard.
	local function open(name)
		local shell = shells[name]
		if alive("buffers", shell.buffer) then
			return
		end
		shell.buffer = wraith.terminals.open({ name = name, command = options.command, directory = options.directory })
		shell.reader, shell.window = nil, nil
		if enter then
			wraith.buffers.set_keymap(shell.buffer, "terminal", enter, function()
				read(name)
			end, "normal mode over the shell's text")
		end
		if unfocus then
			wraith.buffers.set_keymap(shell.buffer, "terminal", unfocus, "focus.next", "return to the prompt")
		end
	end

	local function show(name, ctx)
		local shell = shells[name]
		recent = name
		open(name)
		if alive("windows", shell.window) then
			wraith.windows.focus(shell.window)
			return
		end
		local place = places[name].window()
		place.focus, place.title = true, title(name, false, ctx and ctx.status)
		shell.window = wraith.windows.open(shell.buffer, place)
	end

	-- toggle shows the shell with the keys in it, or hides it and leaves its program running.
	local function toggle(name, ctx)
		local shell = shells[name]
		if alive("windows", shell.window) then
			live(name, ctx)
			wraith.windows.close(shell.window)
			shell.window = nil
			return
		end
		show(name, ctx)
	end

	local offered = {}
	for _, name in ipairs({ "scratch", "side" }) do
		if places[name] then
			offered[#offered + 1] = name .. (places[name].key and " (" .. spoken(places[name].key) .. ")" or "")
		end
	end
	offered = table.concat(offered, " or ")

	-- named is the shell a command means: the one it names, or the one shown last.
	local function named(argument)
		local name = (argument or ""):match("^%s*(.-)%s*$")
		if name == "" then
			name = recent or places.scratch and "scratch" or places.side and "side" or ""
		end
		if not places[name] then
			wraith.notify(
				next(places) and "no shell is named " .. name .. " · " .. offered or "rift has no shell to show"
			)
			return nil
		end
		return name
	end

	for name, place in pairs(places) do
		if place.key then
			for _, mode in ipairs({ "prompt.insert", "prompt.normal", "chat.normal", "buffer.normal", "terminal" }) do
				wraith.keymap.set(mode, place.key, function(ctx)
					toggle(name, ctx)
				end, "show or hide the " .. place.title)
			end
		end
	end

	wraith.commands.create("terminal", function(ctx)
		local name = named(ctx.argument)
		if name then
			toggle(name, ctx)
		end
	end, "show or hide a shell: " .. offered, { replace = true })

	wraith.commands.create("terminal-restart", function(ctx)
		local name = named(ctx.argument)
		if not name then
			return
		end
		local shell = shells[name]
		if alive("buffers", shell.buffer) then
			live(name, ctx)
			shell.restarts, shell.due = 0, nil
			wraith.terminals.restart(shell.buffer)
		else
			show(name, ctx)
		end
	end, "restart a shell: " .. offered, { replace = true })

	wraith.events.on("terminals_changed", function(ctx)
		for _, item in ipairs(ctx.data.items or {}) do
			for name, shell in pairs(shells) do
				local run = item.buffer .. " " .. item.generation
				if item.buffer == shell.buffer and not item.running and shell.seen ~= run then
					shell.seen = run
					if os.time() - shell.started > 2 then
						shell.restarts = 0
					end
					if restart and item.exited and shell.restarts < limit then
						shell.restarts, shell.due = shell.restarts + 1, run
						wraith.timer.start(delay, function()
							if shell.due == run and alive("buffers", shell.buffer) then
								shell.due, shell.started = nil, os.time()
								wraith.terminals.restart(shell.buffer)
							end
						end)
					else
						wraith.notify(places[name].title .. " stopped · /terminal-restart " .. name)
					end
				end
			end
		end
	end)

	wraith.events.on("terminal_wanted", function(ctx)
		local wanted = ctx.data.name or ""
		if ctx.data.reason == "toggle" then
			if places[wanted] then
				toggle(wanted, ctx)
			end
			return
		end
		local name = places.scratch and "scratch" or places.side and "side"
		for candidate, shell in pairs(shells) do
			if ctx.data.buffer ~= "" and shell.buffer == ctx.data.buffer then
				name = candidate
			end
		end
		if name then
			show(name, ctx)
		end
	end)
end

return M
