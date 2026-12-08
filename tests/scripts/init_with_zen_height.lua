vim.cmd([[let &rtp.=','.getcwd()]])
vim.opt.packpath:prepend(vim.fn.fnamemodify("deps", ":p"))

vim.o.columns = 240
vim.o.lines = 52

require("mini.test").setup()
require("trouble").setup({ open_no_results = true })

require("zen").setup({
	top = {
		{ filetype = "*", height = 10 },
		{ filetype = "fugitive" },
	},
	bottom = {
		{ filetype = "*", height = 20 },
		{ filetype = "trouble" },
		{ filetype = "qf", replace = false },
	},
})
