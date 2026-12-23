return {
	{
		"nvim-lualine/lualine.nvim",
		event = "VeryLazy",
		init = function()
			-- LazyVim trick: when a file is opened directly, show an empty
			-- statusline until lualine loads instead of flashing the default one.
			vim.g.lualine_laststatus = vim.o.laststatus
			if vim.fn.argc(-1) > 0 then
				vim.o.statusline = " "
			else
				vim.o.laststatus = 0
			end
		end,
		config = function()
			vim.o.laststatus = vim.g.lualine_laststatus
			require("lualine").setup({
				options = {
					icons_enabled = true,
					theme = "glass",
					section_separators = { left = "", right = "" },
					component_separators = { left = "", right = "" },
					disabled_filetypes = {
						statusline = {},
						winbar = {},
					},
					ignore_focus = {},
					always_divide_middle = true,
					always_show_tabline = true,
					globalstatus = true,
					refresh = {
						statusline = 1000,
						tabline = 1000,
						winbar = 1000,
						refresh_time = 100, -- More reasonable refresh rate
						events = {
							"WinEnter",
							"BufEnter",
							"BufWritePost",
							"SessionLoadPost",
							"FileChangedShellPost",
							"VimResized",
							"Filetype",
							-- "CursorMoved",
							-- "CursorMovedI",
							"ModeChanged",
							"RecordingEnter",
							"RecordingLeave",
						},
					},
				},
				sections = {
					lualine_a = { "mode" },
					lualine_b = {
						"branch",
						{
							"diff",
							source = function()
								local summary = vim.b.minidiff_summary
								if not summary then
									return nil
								end
								return {
									added = summary.add,
									modified = summary.change,
									removed = summary.delete,
								}
							end,
						},
						"diagnostics",
					},
					lualine_c = { "filename" },
					lualine_x = {
						-- noice hides the built-in "recording @q" message.
						{
							function() return "● @" .. vim.fn.reg_recording() end,
							cond = function() return vim.fn.reg_recording() ~= "" end,
							color = "DiagnosticError",
						},
						-- Only worth the space when unusual.
						{
							"encoding",
							cond = function()
								return (vim.bo.fileencoding or "") ~= "utf-8" and vim.bo.fileencoding ~= ""
							end,
						},
						{ "fileformat", cond = function() return vim.bo.fileformat ~= "unix" end },
						"filetype",
					},
					lualine_y = { "progress" },
					lualine_z = { "location" },
				},
				inactive_sections = {
					lualine_a = {},
					lualine_b = {},
					lualine_c = { "filename" },
					lualine_x = { "location" },
					lualine_y = {},
					lualine_z = {},
				},
				tabline = {},
				winbar = {},
				inactive_winbar = {},
				extensions = { "aerial", "lazy", "mason" },
			})
		end,
	},
}
