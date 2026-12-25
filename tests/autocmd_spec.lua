local Helpers = dofile("tests/scripts/helpers.lua")
local child = MiniTest.new_child_neovim()

before_each(function()
	child.restart({ "-u", "tests/scripts/init_with_zen.lua" })
end)

teardown(child.stop)

local function expect_exited()
	-- -3 means the job already exited and was cleaned up
	local code = vim.fn.jobwait({ child.job.id }, 1000)[1]
	Helpers.expect.equality(code == 0 or code == -3, true)
end

describe("quit", function()
	it("closes zen side buffers on last main quit", function()
		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})

		pcall(child.cmd, "q")

		local STOPPED = 0
		local exit_code = vim.fn.jobwait({ child.job.id }, 1000)[1]
		MiniTest.expect.equality(exit_code, STOPPED)
	end)

	it("keeps zen side buffers when quit is aborted by unsaved changes", function()
		child.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })

		pcall(child.cmd, "q")

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})
	end)

	it("restores zen side buffers after repeated aborted quits", function()
		child.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })

		child.lua([[pcall(vim.cmd, "q"); pcall(vim.cmd, "q")]])

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})
	end)

	for _, case in ipairs({
		{
			name = ":q",
			quit = function()
				return child.type_keys(":q<CR>")
			end,
		},
		{
			name = "vim.cmd",
			quit = function()
				return child.lua([[vim.cmd("q")]])
			end,
		},
		{
			name = "<Cmd>",
			quit = function()
				return child.type_keys("<Cmd>quit<CR>")
			end,
		},
	}) do
		it(string.format("keeps the same quickfix and pad windows when %s is rejected", case.name), function()
			child.cmd("copen")
			child.cmd("wincmd p")
			child.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })
			local layout = child.fn.winlayout()
			local quickfix = child.fn.getqflist({ winid = 0 }).winid
			Helpers.expect.equality(quickfix ~= 0, true)

			local ok, err = pcall(case.quit)
			Helpers.expect.equality(ok, false)
			Helpers.expect.equality(tostring(err):find("No write since last change", 1, true) ~= nil, true)
			Helpers.expect.equality({ layout = child.fn.winlayout(), quickfix = child.fn.getqflist({ winid = 0 }).winid }, {
				layout = layout,
				quickfix = quickfix,
			})
			Helpers.expect.equality(child.bo.modified, true)
			Helpers.expect.equality(child.bo.bufhidden, "")
		end)
	end

	it("warns about remaining arguments before allowing a second :q", function()
		child.cmd("args README.md Makefile")
		local layout = child.fn.winlayout()
		local ok, err = pcall(child.type_keys, ":q<CR>")
		Helpers.expect.equality(ok, false)
		Helpers.expect.equality(tostring(err):find("E173: 1 more file to edit", 1, true) ~= nil, true)
		Helpers.expect.equality(child.fn.winlayout(), layout)

		pcall(child.type_keys, ":q<CR>")
		expect_exited()
	end)

	it("keeps the edits when the modified main buffer is also shown in a float", function()
		child.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })
		child.api.nvim_open_win(0, false, { relative = "editor", row = 1, col = 1, width = 10, height = 1 })

		pcall(child.type_keys, "<Cmd>quit<CR>")

		Helpers.expect.equality(vim.fn.jobwait({ child.job.id }, 500)[1], -1)
		Helpers.expect.equality(child.api.nvim_buf_get_lines(1, 0, -1, false), { "unsaved" })
		Helpers.expect.equality(child.api.nvim_get_option_value("modified", { buf = 1 }), true)
	end)

	it("leaves integration floats open while quitting", function()
		local float = child.api.nvim_open_win(
			child.api.nvim_create_buf(false, true),
			false,
			{ relative = "editor", row = 1, col = 1, width = 10, height = 1 }
		)
		child.api.nvim_set_option_value("filetype", "qf", { buf = child.api.nvim_win_get_buf(float) })
		local out = vim.fn.tempname()
		child.lua(
			[[
			local float, out = ...
			vim.api.nvim_create_autocmd("ExitPre", {
				callback = function() vim.fn.writefile({ tostring(vim.api.nvim_win_is_valid(float)) }, out) end,
			})
		]],
			{ float, out }
		)

		pcall(child.cmd, "q")

		expect_exited()
		Helpers.expect.equality(vim.fn.readfile(out), { "true" })
	end)

	for _, quit in ipairs({ ":silent quit<CR>", ':q " comment<CR>' }) do
		it(string.format("warns about remaining arguments on %s", quit), function()
			child.cmd("args README.md Makefile")
			local ok, err = pcall(child.type_keys, quit)
			Helpers.expect.equality(ok, false)
			Helpers.expect.equality(tostring(err):find("E173: 1 more file to edit", 1, true) ~= nil, true)
		end)
	end

	for _, case in ipairs({
		{ typed = "silent! q", expected = "silent! qall" },
		{ typed = 'confirm quit " comment', expected = "confirm qall" },
	}) do
		it(string.format("keeps the modifiers when rewriting :%s", case.typed), function()
			local rewritten = vim.fn.tempname()
			child.cmd(string.format("autocmd CmdlineLeave : call writefile([getcmdline()], %q)", rewritten))
			pcall(child.type_keys, ":" .. case.typed .. "<CR>")
			Helpers.expect.equality(vim.fn.readfile(rewritten), { case.expected })
		end)
	end

	it("still rejects <Cmd>quit after a rejected :noautocmd q", function()
		child.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })
		pcall(child.type_keys, ":noautocmd q<CR>")
		local layout = child.fn.winlayout()

		local ok, err = pcall(child.type_keys, "<Cmd>quit<CR>")

		Helpers.expect.equality(ok, false)
		Helpers.expect.equality(tostring(err):find("No write since last change", 1, true) ~= nil, true)
		Helpers.expect.equality(child.fn.winlayout(), layout)
	end)

	it("quits immediately after visiting the last argument and going back", function()
		child.cmd("args README.md Makefile")
		child.cmd("last")
		child.cmd("first")
		pcall(child.type_keys, ":q<CR>")
		expect_exited()
	end)

	it("allows a forced quit of the modified main buffer", function()
		child.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })
		pcall(child.cmd, "q!")
		expect_exited()
	end)

	for _, case in ipairs({
		{ type = "cmd", quit = "q!" },
		{ type = "cmd", quit = "quit!" },
		{ type = "type_keys", quit = "<Cmd>quit!<CR>" },
		{ type = "type_keys", quit = "ZQ" },
		-- QuitPre can't tell these from a forced quit or :qall
		{ type = "type_keys", quit = "<Cmd>quit<CR>" },
		{ type = "cmd", quit = "q" },
	}) do
		it(string.format("skips the remaining arguments warning on %s", case.quit), function()
			child.cmd("args README.md Makefile")
			pcall(child[case.type], case.quit)
			expect_exited()
		end)
	end

	it("does not ask about remaining arguments on :qall", function()
		local asked = vim.fn.tempname()
		child.cmd("args README.md Makefile")
		child.lua(
			[[
				local asked = ...
				vim.o.confirm = true
				vim.fn.confirm = function()
					vim.fn.writefile({}, asked)
					return 2
				end
			]],
			{ asked }
		)
		pcall(child.cmd, "qall")
		expect_exited()
		Helpers.expect.equality(vim.fn.filereadable(asked), 0)
	end)

	it("reads a UI message that is split across stdout callbacks", function()
		local jobstart, chansend = vim.fn.jobstart, vim.fn.chansend
		MiniTest.finally(function()
			vim.fn.jobstart, vim.fn.chansend = jobstart, chansend
		end)
		local message = vim.mpack.encode({ 2, "redraw", { { "flush", {} } } })
		local frames
		vim.fn.jobstart = function(_, options)
			vim.fn.chansend = function()
				-- NUL bytes would arrive as newlines, this message has none
				options.on_stdout(nil, { message:sub(1, 5) })
				options.on_stdout(nil, { message:sub(6) })
				options.on_exit()
			end
			return 0
		end
		frames = Helpers.ui("tests/scripts/init_with_zen.lua", { width = 1, height = 0 }).frames
		Helpers.expect.equality(#frames, 1)
	end)

	for _, case in ipairs({
		{
			name = "a left integration",
			open = "<Cmd>lua require('fyler').open({ kind = 'split_left_most' })<CR>",
			shown = "tests",
			quit = ":q<CR>",
		},
		{ name = "a bottom integration", open = "<Cmd>copen<CR>", shown = "[Quickfix List]", quit = "<Cmd>quit<CR>" },
		{
			name = "an unvisited argument",
			open = "<Cmd>args README.md Makefile | copen<CR>",
			shown = "[Quickfix List]",
			quit = ":q<CR>",
			warning = "E173:",
		},
	}) do
		it(string.format("quits without redrawing the layout with %s open", case.name), function()
			local ui = Helpers.ui("tests/scripts/init_with_zen.lua", { width = 240, height = 52 })
			-- anything redrawing on the way out (like noice detaching its UI) shows
			-- the windows as they are then
			ui.input("<Cmd>call setline(1, 'main window') | set nomodified laststatus=3 | autocmd ExitPre * redraw!<CR>")
			ui.input(case.open)
			ui.wait_for(case.shown)
			ui.input("<Cmd>wincmd p<CR>")
			-- without the command line
			local function layout(frame)
				return vim.list_slice(frame, 1, 51)
			end
			local before = layout(ui.screen())
			local count = #ui.frames

			ui.input(case.quit)
			if case.warning then
				ui.wait_for(case.warning)
				ui.input(case.quit)
			end

			vim.wait(5000, function()
				return ui.exited
			end, 10)
			MiniTest.expect.equality(ui.exited, true)
			MiniTest.expect.equality(#ui.frames > count, true)
			for i = count + 1, #ui.frames do
				Helpers.expect.equality(layout(ui.frames[i]), before)
			end
		end)
	end

	for _, config in ipairs({
		{ name = "", init = "tests/scripts/init_with_zen.lua", height = 50 },
		-- noice sets `cmdheight` to 0, which gives the windows an extra row
		{ name = " with noice", init = "tests/scripts/init_with_zen_noice.lua", height = 51 },
	}) do
		for _, case in ipairs({
			{ answer = "y", exits = true, saved = true },
			{ answer = "n", exits = true, saved = false },
			{ answer = "c", exits = false, saved = false },
		}) do
			it(string.format("handles %q in the confirm dialog on quit%s", case.answer, config.name), function()
				-- the dialog needs a UI, which the headless `child` does not have, so
				-- point a child object at an instance running in a pty instead
				local tui = MiniTest.new_child_neovim()
				local address = vim.fn.tempname()
				local id = vim.fn.jobstart(
					{ vim.v.progpath, "--clean", "-n", "--listen", address, "-u", config.init },
					{ pty = true, width = 240, height = 52 }
				)
				MiniTest.finally(function()
					vim.fn.jobstop(id)
				end)
				local ok, channel = false, nil
				vim.wait(5000, function()
					ok, channel = pcall(vim.fn.sockconnect, "pipe", address, { rpc = true })
					return ok
				end, 10)
				assert(ok, channel)
				tui.job = { id = id, channel = channel, address = address }
				vim.wait(5000, function()
					return tui.lua_get("vim.v.vim_did_enter") == 1
				end, 10)

				local function expect_layout()
					-- mini.test refuses calls while the dialog blocks the child, but the
					-- API still answers then
					tui.is_blocked = function()
						return false
					end
					Helpers.expect.layout(tui, {
						type = "row",
						children = {
							{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = config.height },
							{ type = "leaf", filetype = "", buftype = "", width = 146, height = config.height },
							{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = config.height },
						},
					})
				end

				local file = vim.fn.tempname()
				tui.o.confirm = true
				tui.api.nvim_buf_set_name(0, file)
				tui.api.nvim_buf_set_lines(0, 0, -1, false, { "unsaved" })

				tui.type_keys(300, ":q<CR>")
				expect_layout()
				vim.fn.chansend(id, case.answer)
				vim.wait(300)

				local STOPPED = 0
				local exit_code = vim.fn.jobwait({ id }, 1000)[1]
				MiniTest.expect.equality(exit_code == STOPPED, case.exits)
				MiniTest.expect.equality(vim.fn.filereadable(file) == 1, case.saved)
				if not case.exits then
					expect_layout()
				end
			end)
		end
	end
end)

it("opens zen side buffers on startup", function()
	Helpers.expect.layout(child, {
		type = "row",
		children = {
			{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
			{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
			{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
		},
	})
end)

it("does not duplicate zen side buffers when setup runs again", function()
	child.lua([[require("zen").setup()]])
	child.cmd("doautocmd VimEnter")

	Helpers.expect.layout(child, {
		type = "row",
		children = {
			{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
			{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
			{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
		},
	})
end)

it("supports a callback main width", function()
	child.lua([[
		width_calls = 0
		require("zen").setup({
			main = {
				width = function()
					width_calls = width_calls + 1
					return 148
				end,
			},
		})
	]])
	MiniTest.expect.equality(child.lua_get("width_calls"), 1)

	Helpers.expect.layout(child, {
		type = "row",
		children = {
			{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
			{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
			{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
		},
	})

	child.lua([[vim.api.nvim_exec_autocmds("CursorMoved", { modeline = false })]])
	MiniTest.expect.equality(child.lua_get("width_calls"), 1)
	MiniTest.expect.equality(
		child.lua_get([[#vim.api.nvim_get_autocmds({ group = "zen.nvim", event = "CursorMoved" })]]),
		0
	)

	child.cmd("Neotest summary open")
	child.cmd("Neotest summary close")
	MiniTest.expect.equality(child.lua_get("width_calls"), 1)

	child.cmd("doautocmd VimResized")
	MiniTest.expect.equality(child.lua_get("width_calls"), 2)

	child.cmd("doautocmd FocusGained")
	MiniTest.expect.equality(child.lua_get("width_calls"), 3)
end)

it("does not open zen side buffers when there is not enough space", function()
	child.restart({ "-u", "tests/scripts/init_with_zen_small.lua" })

	Helpers.expect.layout(child, {
		type = "leaf",
		filetype = "",
		buftype = "",
		width = 140,
		height = 50,
	})
end)

it("keeps the main window when its buffer is force deleted from a floating window", function()
	child.cmd("edit test.lua")
	child.lua([[
		local buf = vim.api.nvim_get_current_buf()
		vim.api.nvim_open_win(vim.api.nvim_create_buf(false, true), true, {
			relative = "editor",
			row = 1,
			col = 1,
			width = 10,
			height = 1,
		})
		vim.api.nvim_buf_delete(buf, { force = true })
	]])

	Helpers.expect.layout(child, {
		type = "row",
		children = {
			{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
			{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
			{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
		},
	})
end)

it("keeps the main window when its buffer is force deleted from a side integration", function()
	child.lua([[
		require("zen").setup({ left = { { filetype = "*", min_width = 46 }, { filetype = "custom-sidebar" } } })
	]])
	child.cmd("edit test.lua")
	child.lua([[
		local buf = vim.api.nvim_get_current_buf()
		local sidebar = vim.api.nvim_create_buf(false, true)
		vim.bo[sidebar].filetype = "custom-sidebar"
		vim.api.nvim_open_win(sidebar, true, { split = "left", win = -1 })
		vim.api.nvim_buf_delete(buf, { force = true })
	]])

	Helpers.expect.layout(child, {
		type = "row",
		children = {
			{ type = "leaf", filetype = "custom-sidebar", buftype = "nofile", width = 46, height = 50 },
			{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
			{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
		},
	})
end)

describe("cursor does not enter zen side buffers", function()
	before_each(function()
		child.restart({ "-u", "tests/scripts/init_with_zen.lua" })
		child.cmd("edit test.lua")
	end)

	it("from main", function()
		child.cmd("wincmd h")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "lua")

		child.cmd("wincmd l")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "lua")
	end)

	it("from top integration", function()
		child.cmd("Git")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "fugitive")

		child.cmd("wincmd j")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "lua")

		child.cmd("wincmd k")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "fugitive")

		child.cmd("wincmd h")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "fugitive")

		child.cmd("wincmd l")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "fugitive")

		child.cmd("close")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "lua")
	end)

	it("from bottom integration", function()
		child.cmd("Trouble diagnostics open")
		child.cmd("wincmd j")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "trouble")

		child.cmd("wincmd k")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "lua")

		child.cmd("wincmd j")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "trouble")

		child.cmd("wincmd h")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "trouble")

		child.cmd("wincmd l")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "trouble")

		child.cmd("close")
		MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "lua")
	end)
end)
