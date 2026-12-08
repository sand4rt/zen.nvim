local Helpers = dofile("tests/scripts/helpers.lua")
local child = MiniTest.new_child_neovim()

before_each(function()
	child.restart({ "-u", "tests/scripts/init_with_zen.lua" })
end)

teardown(child.stop)

describe("left integration", function()
	it("sizes any configured side buffer even when its width is fixed", function()
		child.lua([[
			require("zen").setup({ left = { { filetype = "custom-sidebar", min_width = 60 } } })
			local buf = vim.api.nvim_create_buf(false, true)
			vim.bo[buf].filetype = "custom-sidebar"
			vim.api.nvim_open_win(buf, false, { split = "left", win = -1, width = 80 })
		]])
		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "custom-sidebar", buftype = "nofile", width = 60, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 132, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})
		child.lua([[
			for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
				if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "custom-sidebar" then
					vim.wo[win].winfixwidth = true
					vim.api.nvim_win_set_width(win, 90)
				end
			end
		]])
		MiniTest.expect.equality(
			child.lua_get([[(function()
			for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
				if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == "custom-sidebar" then
					return vim.api.nvim_win_get_width(win)
				end
			end
		end)()]]),
			60
		)
	end)

	it("replaces only the left placeholder when opened from a file", function()
		child.cmd("edit tests/integrations_spec.lua")
		child.cmd("Fyler kind=split_left_most")

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "fyler_finder", buftype = "acwrite", width = 46, height = 50 },
				{ type = "leaf", filetype = "lua", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})

		child.cmd("close")
		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "lua", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})
	end)

	it("opening closes zen side buffer, closing reopens it", function()
		child.cmd("Fyler kind=split_left_most")

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "fyler_finder", buftype = "acwrite", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})

		child.cmd("close")

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})
	end)

	it("opening an integration should close the existing integration on the same side", function()
		child.cmd("Fyler kind=split_left_most")

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "fyler_finder", buftype = "acwrite", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})

		child.cmd("DBUI")

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "dbui", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})
	end)

	it("opening an integration on a small window", function()
		child.restart({ "-u", "tests/scripts/init_with_zen_small.lua" })

		child.cmd("Fyler kind=split_left_most")

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "fyler_finder", buftype = "acwrite", width = 35, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 104, height = 50 },
			},
		})
	end)

	it("keeps the layout when the open file is deleted from fyler", function()
		local dir = child.lua_get("vim.fn.tempname()")
		local file = dir .. "/a.txt"
		MiniTest.finally(function()
			child.lua("vim.fn.delete(..., 'rf')", { dir })
		end)
		local function wait(cond)
			MiniTest.expect.equality(child.lua_get("vim.wait(5000, function() return " .. cond .. " end)"), true)
		end

		child.lua("vim.fn.mkdir(..., 'p')", { dir })
		child.lua("vim.fn.writefile({ 'x' }, ...)", { file })
		child.cmd("edit " .. file)
		child.cmd("Fyler kind=split_left_most root_path=" .. dir)

		wait("vim.bo.filetype == 'fyler_finder' and vim.fn.search('a.txt') > 0")
		child.type_keys("dd", ":write<CR>")
		wait("vim.api.nvim_win_get_config(0).relative ~= ''")
		child.type_keys("y")
		if child.api.nvim_get_mode().blocking then
			child.type_keys("<CR>") -- fyler's message triggers a hit-enter prompt
		end
		wait(("vim.fn.bufnr(%q) == -1"):format(file))

		MiniTest.expect.equality(child.lua_get("vim.v.errmsg"), "")
		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "fyler_finder", buftype = "acwrite", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})
	end)
end)

describe("top integration", function()
	it("opening", function()
		child.cmd("Git")

		Helpers.expect.layout(child, {
			type = "col",
			children = {
				{ type = "leaf", filetype = "fugitive", buftype = "nowrite", width = 240, height = 25 },
				{
					type = "row",
					children = {
						{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 24 },
						{ type = "leaf", filetype = "", buftype = "", width = 146, height = 24 },
						{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 24 },
					},
				},
			},
		})
	end)

	it("opening an integration should close the existing integration on the same side", function()
		child.cmd("Git")

		Helpers.expect.layout(child, {
			type = "col",
			children = {
				{ type = "leaf", filetype = "fugitive", buftype = "nowrite", width = 240, height = 25 },
				{
					type = "row",
					children = {
						{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 24 },
						{ type = "leaf", filetype = "", buftype = "", width = 146, height = 24 },
						{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 24 },
					},
				},
			},
		})

		child.cmd("Man ls")

		Helpers.expect.layout(child, {
			type = "col",
			children = {
				{ type = "leaf", filetype = "man", buftype = "nofile", width = 240, height = 25 },
				{
					type = "row",
					children = {
						{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 24 },
						{ type = "leaf", filetype = "", buftype = "", width = 146, height = 24 },
						{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 24 },
					},
				},
			},
		})
	end)

	for _, case in ipairs({ { name = "above" }, { name = "below" } }) do
		it("stacks " .. case.name .. " when configured " .. case.name .. " with replace=false", function()
			if case.name == "below" then
				child.restart({ "-u", "tests/scripts/init_with_zen_top_order.lua" })
			end

			child.lua([[
				local tmpdir = vim.fn.tempname()
				vim.fn.mkdir(tmpdir, "p")
				vim.fn.system({ "git", "init", tmpdir })
				vim.fn.system({ "git", "-C", tmpdir, "config", "user.name", "Test" })
				vim.fn.system({ "git", "-C", tmpdir, "config", "user.email", "test@test.com" })
				vim.fn.system({ "git", "-C", tmpdir, "commit", "--allow-empty", "-m", "initial" })
				vim.fn.writefile({ "hello" }, tmpdir .. "/file")
				vim.cmd("edit " .. tmpdir .. "/file")
			]])

			child.cmd("Git")

			Helpers.expect.layout(child, {
				type = "col",
				children = {
					{ type = "leaf", filetype = "fugitive", buftype = "nowrite", width = 240, height = 25 },
					{
						type = "row",
						children = {
							{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 24 },
							{ type = "leaf", filetype = "", buftype = "", width = 146, height = 24 },
							{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 24 },
						},
					},
				},
			})

			child.cmd("Git commit --allow-empty")

			Helpers.expect.layout(child, {
				type = "col",
				children = {
					{
						type = "leaf",
						filetype = case.name == "above" and "gitcommit" or "fugitive",
						buftype = case.name == "above" and "" or "nowrite",
						width = 240,
						height = 12,
					},
					{
						type = "leaf",
						filetype = case.name == "above" and "fugitive" or "gitcommit",
						buftype = case.name == "above" and "nowrite" or "",
						width = 240,
						height = 12,
					},
					{
						type = "row",
						children = {
							{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 24 },
							{ type = "leaf", filetype = "", buftype = "", width = 146, height = 24 },
							{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 24 },
						},
					},
				},
			})

			child.cmd("q")

			Helpers.expect.layout(child, {
				type = "col",
				children = {
					{ type = "leaf", filetype = "fugitive", buftype = "nowrite", width = 240, height = 25 },
					{
						type = "row",
						children = {
							{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 24 },
							{ type = "leaf", filetype = "", buftype = "", width = 146, height = 24 },
							{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 24 },
						},
					},
				},
			})
		end)
	end

	it("closing a git commit keeps the top and bottom stacks intact", function()
		-- Regression: creating a commit in fugitive and then closing the gitcommit
		-- window used to abort the reposition handlers with `E242: Can't split a
		-- window while closing another`, because recreating a side buffer on
		-- `WinClosed` re-enters `reposition_stack` mid-close. The close must leave
		-- the fugitive (top) and trouble (bottom) stacks intact instead.
		child.lua([[
		local tmpdir = vim.fn.tempname()
		vim.fn.mkdir(tmpdir, "p")
		vim.fn.system({ "git", "init", tmpdir })
		vim.fn.system({ "git", "-C", tmpdir, "config", "user.name", "Test" })
		vim.fn.system({ "git", "-C", tmpdir, "config", "user.email", "test@test.com" })
		vim.fn.system({ "git", "-C", tmpdir, "commit", "--allow-empty", "-m", "initial" })
		vim.fn.writefile({ "hello" }, tmpdir .. "/file")
		vim.cmd("edit " .. tmpdir .. "/file")
	]])

		child.cmd("Git")
		child.cmd("Trouble diagnostics")
		child.cmd("wincmd t")
		child.cmd("Git commit --allow-empty")
		child.cmd("q")

		Helpers.expect.layout(child, {
			type = "col",
			children = {
				{ type = "leaf", filetype = "fugitive", buftype = "nowrite", width = 240, height = 25 },
				{
					type = "row",
					children = {
						{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 13 },
						{ type = "leaf", filetype = "", buftype = "", width = 146, height = 13 },
						{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 13 },
					},
				},
				{ type = "leaf", filetype = "trouble", buftype = "nofile", width = 240, height = 10 },
			},
		})
	end)
end)

describe("bottom integration", function()
	it("opening", function()
		child.cmd("Trouble diagnostics")

		Helpers.expect.layout(child, {
			type = "col",
			children = {
				{
					type = "row",
					children = {
						{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 39 },
						{ type = "leaf", filetype = "", buftype = "", width = 146, height = 39 },
						{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 39 },
					},
				},
				{ type = "leaf", filetype = "trouble", buftype = "nofile", width = 240, height = 10 },
			},
		})
	end)

	it("opening an integration should close the existing integration on the same side", function()
		child.cmd("Trouble diagnostics")

		Helpers.expect.layout(child, {
			type = "col",
			children = {
				{
					type = "row",
					children = {
						{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 39 },
						{ type = "leaf", filetype = "", buftype = "", width = 146, height = 39 },
						{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 39 },
					},
				},
				{ type = "leaf", filetype = "trouble", buftype = "nofile", width = 240, height = 10 },
			},
		})

		child.cmd("copen")

		Helpers.expect.layout(child, {
			type = "col",
			children = {
				{
					type = "row",
					children = {
						{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 39 },
						{ type = "leaf", filetype = "", buftype = "", width = 146, height = 39 },
						{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 39 },
					},
				},
				{ type = "leaf", filetype = "qf", buftype = "quickfix", width = 240, height = 10 },
			},
		})
	end)
end)

describe("right integration", function()
	it("uses zen side width across summary focus changes and reopening", function()
		for _ = 1, 2 do
			child.cmd("Neotest summary open")
			MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "")
			child.cmd("wincmd l")
			MiniTest.expect.equality(child.lua_get("vim.bo.filetype"), "neotest-summary")
			child.lua([[vim.api.nvim_exec_autocmds("CursorMoved", { modeline = false })]])
			MiniTest.expect.equality(child.lua_get("vim.api.nvim_win_get_width(0)"), 46)
			child.cmd("wincmd h")
			child.cmd("Neotest summary close")
		end
	end)

	it("opening closes zen side buffer, closing reopens it", function()
		child.cmd("Neotest summary open")

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "neotest-summary", buftype = "nofile", width = 46, height = 50 },
			},
		})

		child.cmd("Neotest summary close")

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})
	end)

	it("opening an integration should close the existing integration on the same side", function()
		child.cmd("Neotest summary open")

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "neotest-summary", buftype = "nofile", width = 46, height = 50 },
			},
		})

		child.lua([[vim.o.splitright = true; require("CopilotChat").open()]])

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = 50 },
				{ type = "leaf", filetype = "copilot-chat", buftype = "nofile", width = 46, height = 50 },
			},
		})
	end)

	it("keeps the stack height when a side integration is closed and reopened", function()
		child.cmd("Git")
		child.type_keys("<Ignore>")
		child.cmd("Fyler kind=split_left_most")
		child.cmd("close")
		child.cmd("Fyler kind=split_left_most")
		child.type_keys("<Ignore>")

		Helpers.expect.layout(child, {
			type = "col",
			children = {
				{ type = "leaf", filetype = "fugitive", buftype = "nowrite", width = 240, height = 25 },
				{
					type = "row",
					children = {
						{ type = "leaf", filetype = "fyler_finder", buftype = "acwrite", width = 46, height = 24 },
						{ type = "leaf", filetype = "", buftype = "", width = 146, height = 24 },
						{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 24 },
					},
				},
			},
		})
	end)

	it("opening an integration with table filetype", function()
		child.lua([[require("dapui").open()]])

		Helpers.expect.layout(child, {
			type = "row",
			children = {
				{
					type = "col",
					children = {
						{ type = "leaf", filetype = "", buftype = "", width = 193, height = 39 },
						{
							type = "row",
							children = {
								{ type = "leaf", filetype = "dapui_console", buftype = "nofile", width = 96, height = 10 },
								{ type = "leaf", filetype = "dap-repl", buftype = "prompt", width = 96, height = 10 },
							},
						},
					},
				},
				{
					type = "col",
					children = {
						{ type = "leaf", filetype = "dapui_watches", buftype = "prompt", width = 46, height = 12 },
						{ type = "leaf", filetype = "dapui_stacks", buftype = "nofile", width = 46, height = 12 },
						{ type = "leaf", filetype = "dapui_breakpoints", buftype = "nofile", width = 46, height = 12 },
						{ type = "leaf", filetype = "dapui_scopes", buftype = "nofile", width = 46, height = 11 },
					},
				},
			},
		})
	end)
end)

describe("bottom integration with a filetype list", function()
	local expected = {
		type = "col",
		children = {
			{
				type = "row",
				children = {
					{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 39 },
					{ type = "leaf", filetype = "", buftype = "", width = 146, height = 39 },
					{
						type = "col",
						children = {
							{ type = "leaf", filetype = "dapui_watches", buftype = "prompt", width = 46, height = 9 },
							{ type = "leaf", filetype = "dapui_stacks", buftype = "nofile", width = 46, height = 9 },
							{ type = "leaf", filetype = "dapui_breakpoints", buftype = "nofile", width = 46, height = 9 },
							{ type = "leaf", filetype = "dapui_scopes", buftype = "nofile", width = 46, height = 9 },
						},
					},
				},
			},
			{
				type = "row",
				children = {
					{ type = "leaf", filetype = "dap-repl", buftype = "prompt", width = 120, height = 10 },
					{ type = "leaf", filetype = "dapui_console", buftype = "nofile", width = 119, height = 10 },
				},
			},
		},
	}

	it("places the windows side by side in the order of the list", function()
		child.lua([[
			require("zen").setup({ bottom = { { filetype = { "dap-repl", "dapui_console" } } } })
			require("dapui").open()
		]])
		Helpers.expect.layout(child, expected)

		child.lua([[require("dapui").close()]])
		child.lua([[require("dapui").open()]])
		Helpers.expect.layout(child, expected)
	end)
end)

local min_width_child = MiniTest.new_child_neovim()

describe("min_width", function()
	before_each(function()
		min_width_child.restart({ "-u", "tests/scripts/init_with_zen_min_width.lua" })
	end)

	teardown(min_width_child.stop)

	it("integration with a larger min_width should override the wildcard default", function()
		min_width_child.lua([[vim.o.splitright = true; require("CopilotChat").open()]])

		Helpers.expect.layout(min_width_child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{ type = "leaf", filetype = "", buftype = "", width = 132, height = 50 },
				{ type = "leaf", filetype = "copilot-chat", buftype = "nofile", width = 60, height = 50 },
			},
		})
	end)
end)

local height_child = MiniTest.new_child_neovim()

describe("height", function()
	before_each(function()
		height_child.restart({ "-u", "tests/scripts/init_with_zen_height.lua" })
	end)

	teardown(height_child.stop)

	local function main_row(height)
		return {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = height },
				{ type = "leaf", filetype = "", buftype = "", width = 146, height = height },
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = height },
			},
		}
	end

	it("fugitive uses the top wildcard height", function()
		height_child.lua([[
			local tmpdir = vim.fn.tempname()
			vim.fn.mkdir(tmpdir, "p")
			vim.fn.system({ "git", "init", tmpdir })
			vim.cmd("cd " .. tmpdir)
		]])
		height_child.cmd("Git")

		Helpers.expect.layout(height_child, {
			type = "col",
			children = {
				{ type = "leaf", filetype = "fugitive", buftype = "nowrite", width = 240, height = 10 },
				main_row(39),
			},
		})
	end)

	it("trouble uses the bottom wildcard height", function()
		height_child.cmd("Trouble diagnostics")

		Helpers.expect.layout(height_child, {
			type = "col",
			children = {
				main_row(29),
				{ type = "leaf", filetype = "trouble", buftype = "nofile", width = 240, height = 20 },
			},
		})
	end)

	it("integration with its own height should override the wildcard default", function()
		height_child.lua([[
			require("zen").setup({
				bottom = { { filetype = "*", height = 20 }, { filetype = { "qf", "trouble" }, height = 5 } },
			})
		]])
		height_child.cmd("Trouble diagnostics")

		Helpers.expect.layout(height_child, {
			type = "col",
			children = {
				main_row(44),
				{ type = "leaf", filetype = "trouble", buftype = "nofile", width = 240, height = 5 },
			},
		})
	end)

	it("ordinary splits are not resized", function()
		height_child.cmd("new")

		Helpers.expect.layout(height_child, {
			type = "row",
			children = {
				{ type = "leaf", filetype = "zen-left", buftype = "nofile", width = 46, height = 50 },
				{
					type = "col",
					children = {
						{ type = "leaf", filetype = "", buftype = "", width = 146, height = 25 },
						{ type = "leaf", filetype = "", buftype = "", width = 146, height = 24 },
					},
				},
				{ type = "leaf", filetype = "zen-right", buftype = "nofile", width = 46, height = 50 },
			},
		})
	end)

	it("keeps a manual resize", function()
		height_child.cmd("Trouble diagnostics")
		height_child.cmd("wincmd b")
		height_child.cmd("resize 8")
		height_child.cmd("doautocmd WinResized")

		Helpers.expect.layout(height_child, {
			type = "col",
			children = {
				main_row(41),
				{ type = "leaf", filetype = "trouble", buftype = "nofile", width = 240, height = 8 },
			},
		})
	end)

	it("keeps a manual resize after the screen was too narrow for padding", function()
		height_child.cmd("Trouble diagnostics")
		height_child.cmd("wincmd b")
		height_child.cmd("resize 8")
		height_child.cmd("doautocmd WinResized")
		height_child.cmd("set columns=140")
		height_child.cmd("set columns=240")

		Helpers.expect.layout(height_child, {
			type = "col",
			children = {
				main_row(41),
				{ type = "leaf", filetype = "trouble", buftype = "nofile", width = 240, height = 8 },
			},
		})
	end)

	it("toggling a second band restores the first band's height", function()
		height_child.cmd("Trouble diagnostics")
		height_child.cmd("copen")
		height_child.cmd("cclose")

		Helpers.expect.layout(height_child, {
			type = "col",
			children = {
				main_row(29),
				{ type = "leaf", filetype = "trouble", buftype = "nofile", width = 240, height = 20 },
			},
		})
	end)
end)
