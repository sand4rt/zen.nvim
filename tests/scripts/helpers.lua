local Helpers = {}

Helpers.expect = vim.deepcopy(MiniTest.expect)

local function error_message(str, pattern)
	return string.format("Pattern: %s\nObserved string: %s", vim.inspect(pattern), str)
end

Helpers.expect.layout = MiniTest.new_expectation("window layout matches", function(child, expected)
	local layout = child.lua_func(function()
		local function enrich(node)
			if node[1] == "leaf" then
				local win = node[2]
				local buf = vim.api.nvim_win_get_buf(win)
				return {
					type = "leaf",
					filetype = vim.bo[buf].filetype,
					buftype = vim.bo[buf].buftype,
					width = vim.api.nvim_win_get_width(win),
					height = vim.api.nvim_win_get_height(win),
				}
			end
			local result = {}
			for i, n in ipairs(node[2]) do
				result[i] = enrich(n)
			end
			return { type = node[1], children = result }
		end
		return enrich(vim.fn.winlayout())
	end)
	return Helpers.expect.equality(layout, expected)
end, error_message)

--- Starts Neovim with `init` and attaches to it as its UI, so that every frame
--- it draws, up to the very last one before it exits, can be looked at.
---@param init string
---@param size { width: number, height: number }
function Helpers.ui(init, size)
	local ui = { frames = {}, exited = false }
	local grid = {}
	local function clear()
		for row = 1, size.height do
			grid[row] = {}
			for col = 1, size.width do
				grid[row][col] = " "
			end
		end
	end
	clear()
	local handlers = {
		grid_clear = clear,
		grid_line = function(_, row, col, cells)
			local c = col + 1
			for _, cell in ipairs(cells) do
				for _ = 1, cell[3] or 1 do
					grid[row + 1][c] = cell[1]
					c = c + 1
				end
			end
		end,
		grid_scroll = function(_, top, bot, left, right, rows)
			local first, last, step = top + 1, bot - rows, 1
			if rows < 0 then
				first, last, step = bot, top - rows + 1, -1
			end
			for r = first, last, step do
				for c = left + 1, right do
					grid[r][c] = grid[r + rows][c]
				end
			end
		end,
		flush = function()
			local lines = {}
			for row = 1, size.height do
				lines[row] = table.concat(grid[row])
			end
			table.insert(ui.frames, lines)
		end,
	}

	-- window, buffer and tabpage handles come as ext types
	local function handle(_, data)
		return data
	end
	local unpacker, pending = vim.mpack.Unpacker({ ext = { [0] = handle, [1] = handle, [2] = handle } }), ""
	local id = vim.fn.jobstart({ vim.v.progpath, "--embed", "--clean", "-n", "-u", init }, {
		on_stdout = function(_, data)
			-- NUL bytes come through as newlines within an item
			for i, item in ipairs(data) do
				data[i] = item:gsub("\n", "\0")
			end
			pending = pending .. table.concat(data, "\n")
			local pos = 1
			while pos <= #pending do
				local ok, message, next_pos = pcall(unpacker, pending, pos)
				assert(ok, message)
				-- a partial message is kept by the unpacker, which must not see it again
				pos = next_pos
				if message == nil then
					break
				end
				if message[1] == 2 and message[2] == "redraw" then
					for _, batch in ipairs(message[3]) do
						local handler = handlers[batch[1]]
						for i = 2, handler and #batch or 0 do
							handler(unpack(batch[i]))
						end
					end
				end
			end
			pending = pending:sub(pos)
		end,
		on_exit = function()
			ui.exited = true
		end,
	})
	MiniTest.finally(function()
		pcall(vim.fn.jobstop, id)
	end)

	local request = 0
	local function notify(method, args)
		request = request + 1
		vim.fn.chansend(id, vim.mpack.encode({ 0, request, method, args }))
	end
	function ui.screen()
		return ui.frames[#ui.frames]
	end
	-- until no new frame comes for a while
	local function settle()
		local count = -1
		vim.wait(5000, function()
			local settled = count == #ui.frames
			count = #ui.frames
			return settled or ui.exited
		end, 300)
	end
	--- Waits until `text` is on screen, for what is drawn after a while.
	---@param text string
	function ui.wait_for(text)
		local found = vim.wait(5000, function()
			return table.concat(ui.screen() or {}, "\n"):find(text, 1, true) ~= nil
		end, 10)
		assert(found, string.format("%q never shown", text))
		settle()
	end
	--- Sends `keys` and waits until Neovim is done drawing what they changed.
	---@param keys string
	function ui.input(keys)
		local count = #ui.frames
		notify("nvim_input", { keys })
		vim.wait(5000, function()
			return #ui.frames > count or ui.exited
		end, 10)
		settle()
	end

	notify("nvim_ui_attach", { size.width, size.height, { ext_linegrid = true } })
	vim.wait(5000, function()
		return #ui.frames > 0
	end, 10)
	settle()
	return ui
end

return Helpers
