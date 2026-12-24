return {
	"folke/snacks.nvim",
	priority = 1000,
	lazy = false,
	---@type snacks.Config
	opts = {
		bigfile = { enabled = true },
		dashboard = {
			enabled = true,
			sections = {
				function() return require("config.dashboard").header() end,
				{ section = "keys", gap = 1, padding = 1 },
				function() return require("config.dashboard").changes() end,
				{
					pane = 2,
					icon = " ",
					title = "Recent Files",
					section = "recent_files",
					indent = 2,
					padding = 1,
				},
				{ pane = 2, icon = " ", title = "Projects", section = "projects", indent = 2, padding = 1 },
				{ section = "startup" },
			},
		},
		explorer = { enabled = true },
		indent = {
			indent = {
				enabled = false,
			},
			animate = {
				enabled = false,
			},
			chunk = {
				enabled = true,
				char = {
					horizontal = "─",
					vertical = "│",
					corner_top = "╭",
					corner_bottom = "╰",
					arrow = "─",
				},
				only_current = false,
			},
		},
		image = { enabled = true },
		input = { enabled = true },
		notifier = { enabled = true },
		quickfile = { enabled = true },
		scope = { enabled = true },
		scroll = { enabled = true },
		statuscolumn = { enabled = true },
		words = { enabled = true },
		styles = {
			terminal = {
				keys = {
					gf = {
						"gf",
						function(self)
							local f = vim.fn.expand("<cfile>")
							-- The recursive search walks the whole cwd (slow in $HOME), so it
							-- runs only when the path as written is not a file.
							if vim.fn.filereadable(f) == 0 then
								f = vim.fn.findfile(f, "**")
							end
							if f == "" then
								Snacks.notify.warn("No file under cursor")
								return
							end
							local target
							local wins = vim.api.nvim_tabpage_list_wins(0)
							table.insert(wins, 1, vim.fn.win_getid(vim.fn.winnr("#")))
							for _, win in ipairs(wins) do
								if
									win ~= 0
									and vim.api.nvim_win_is_valid(win)
									and vim.api.nvim_win_get_config(win).relative == ""
									and vim.bo[vim.api.nvim_win_get_buf(win)].buftype == ""
								then
									target = win
									break
								end
							end
							if target then
								vim.api.nvim_set_current_win(target)
								vim.cmd("edit " .. vim.fn.fnameescape(f))
							else
								vim.cmd("topleft split " .. vim.fn.fnameescape(f))
							end
						end,
						desc = "Open file in existing split",
					},
					term_normal = {
						"<esc><esc>",
						function() vim.cmd("stopinsert") end,
						mode = "t",
						desc = "Exit terminal mode (double Esc)",
					},
				},
			},
		},
		picker = {
			enabled = true,
			sources = {
				explorer = {
					hidden = true,
					actions = {
						explorer_focus = function(picker)
							picker:set_cwd(picker:dir())
							picker:find()
							vim.cmd.cd(picker:cwd())
						end,
					},
				},
			},
			exclude = {
				".cache",
				".cargo",
				".gemini",
				".ipython",
				".jupyter",
				".pki",
				".rustup",
				".steam",
				".streamlit",
				".stremio-server",
				".var",
				".antigravity",
				".mozilla",
				".android",
				".nv",
				".vscode-oss",
				".zen",
			},
		},
	},
	keys = {
		{ "<leader><space>", function() Snacks.picker.smart() end, desc = "Smart Find Files" },
		{ "<leader>,", function() Snacks.picker.buffers() end, desc = "Buffers" },
		{ "<leader>/", function() Snacks.picker.grep() end, desc = "Grep" },
		{ "<leader>:", function() Snacks.picker.command_history() end, desc = "Command History" },
		{ "<leader>sn", function() Snacks.picker.notifications() end, desc = "Notification History" },
		{ "<leader>e", function() Snacks.explorer() end, desc = "File Explorer" },
		{ "\\", function() Snacks.explorer() end, desc = "File Explorer" },
		{
			"<leader>E",
			function()
				-- like <leader>e, but also shows gitignored files and folders such as .cache
				local exclude = vim.tbl_filter(function(p) return p ~= ".cache" end, Snacks.config.picker.exclude or {})
				Snacks.explorer({ hidden = true, ignored = true, exclude = exclude })
			end,
			desc = "File Explorer (gitignored too)",
		},
		{
			"<leader>-",
			function()
				if vim.fn.executable("yazi") ~= 1 then
					Snacks.notify.warn("yazi is not installed")
					return
				end
				local chosen = vim.fn.tempname()
				local name = vim.api.nvim_buf_get_name(0)
				local start = vim.uv.fs_stat(name) and name or vim.fn.getcwd()
				Snacks.terminal({ "yazi", start, "--chooser-file", chosen }, {
					win = { position = "float", width = 0.9, height = 0.9 },
					auto_close = false, -- closed below, before the files open
				}):on("TermClose", function(self)
					self:close()
					vim.schedule(function()
						if vim.fn.filereadable(chosen) == 0 then
							return
						end
						for _, file in ipairs(vim.fn.readfile(chosen)) do
							-- :edit on the file already shown would reload it and ask about unsaved changes.
							if vim.uv.fs_realpath(file) ~= vim.uv.fs_realpath(vim.api.nvim_buf_get_name(0)) then
								vim.cmd.edit(vim.fn.fnameescape(file))
							end
						end
						vim.fn.delete(chosen)
					end)
				end, { buf = true })
			end,
			desc = "Yazi (this file)",
		},
		-- find
		{ "<leader>fb", function() Snacks.picker.buffers() end, desc = "Buffers" },
		{
			"<leader>fc",
			function() Snacks.picker.files({ cwd = vim.fn.stdpath("config") }) end,
			desc = "Find Config File",
		},
		{ "<leader>ff", function() Snacks.picker.files({}) end, desc = "Find Files" },
		{ "<leader>fg", function() Snacks.picker.git_files() end, desc = "Find Git Files" },
		{ "<leader>fp", function() Snacks.picker.projects() end, desc = "Projects" },
		{ "<leader>fr", function() Snacks.picker.recent() end, desc = "Recent" },
		-- git
		{ "<leader>gb", function() Snacks.picker.git_branches() end, desc = "Git Branches" },
		{ "<leader>gl", function() Snacks.picker.git_log() end, desc = "Git Log" },
		{ "<leader>gL", function() Snacks.picker.git_log_line() end, desc = "Git Log Line" },
		{ "<leader>gs", function() Snacks.picker.git_status() end, desc = "Git Status" },
		{ "<leader>gS", function() Snacks.picker.git_stash() end, desc = "Git Stash" },
		{ "<leader>gd", function() Snacks.picker.git_diff() end, desc = "Git Diff (Hunks)" },
		{ "<leader>gf", function() Snacks.picker.git_log_file() end, desc = "Git Log File" },
		-- Grep
		{ "<leader>sb", function() Snacks.picker.lines() end, desc = "Buffer Lines" },
		{ "<leader>sB", function() Snacks.picker.grep_buffers() end, desc = "Grep Open Buffers" },
		{ "<leader>sg", function() Snacks.picker.grep() end, desc = "Grep" },
		{
			"<leader>sw",
			function() Snacks.picker.grep_word() end,
			desc = "Visual selection or word",
			mode = { "n", "x" },
		},
		-- search
		{ '<leader>s"', function() Snacks.picker.registers() end, desc = "Registers" },
		{ "<leader>s/", function() Snacks.picker.search_history() end, desc = "Search History" },
		{ "<leader>sa", function() Snacks.picker.autocmds() end, desc = "Autocmds" },
		{ "<leader>sc", function() Snacks.picker.command_history() end, desc = "Command History" },
		{ "<leader>sC", function() Snacks.picker.commands() end, desc = "Commands" },
		{ "<leader>sd", function() Snacks.picker.diagnostics() end, desc = "Diagnostics" },
		{ "<leader>sD", function() Snacks.picker.diagnostics_buffer() end, desc = "Buffer Diagnostics" },
		{ "<leader>sh", function() Snacks.picker.help() end, desc = "Help Pages" },
		{ "<leader>sH", function() Snacks.picker.highlights() end, desc = "Highlights" },
		{ "<leader>si", function() Snacks.picker.icons() end, desc = "Icons" },
		{ "<leader>sj", function() Snacks.picker.jumps() end, desc = "Jumps" },
		{ "<leader>sk", function() Snacks.picker.keymaps() end, desc = "Keymaps" },
		{ "<leader>sl", function() Snacks.picker.loclist() end, desc = "Location List" },
		{ "<leader>sm", function() Snacks.picker.marks() end, desc = "Marks" },
		{ "<leader>sM", function() Snacks.picker.man() end, desc = "Man Pages" },
		{ "<leader>sp", function() Snacks.picker.lazy() end, desc = "Search for Plugin Spec" },
		{ "<leader>sq", function() Snacks.picker.qflist() end, desc = "Quickfix List" },
		{ "<leader>sR", function() Snacks.picker.resume() end, desc = "Resume" },
		{
			"<leader>st",
			function()
				-- Loading the plugin registers the picker source; before any file is open it is not loaded.
				require("todo-comments")
				Snacks.picker.todo_comments()
			end,
			desc = "Todo Comments",
		},
		{ "<leader>su", function() Snacks.picker.undo() end, desc = "Undo History" },
		{ "<leader>uC", function() Snacks.picker.colorschemes() end, desc = "Colorschemes" },
		-- LSP
		{ "gd", function() Snacks.picker.lsp_definitions() end, desc = "Goto Definition" },
		{ "gD", function() Snacks.picker.lsp_declarations() end, desc = "Goto Declaration" },
		{ "grr", function() Snacks.picker.lsp_references() end, desc = "References" },
		{ "gI", function() Snacks.picker.lsp_implementations() end, desc = "Goto Implementation" },
		{ "gy", function() Snacks.picker.lsp_type_definitions() end, desc = "Goto T[y]pe Definition" },
		{ "<leader>ss", function() Snacks.picker.lsp_symbols() end, desc = "LSP Symbols" },
		{ "<leader>sS", function() Snacks.picker.lsp_workspace_symbols() end, desc = "LSP Workspace Symbols" },
		-- Other
		{ "<leader>zz", function() Snacks.zen() end, desc = "Toggle Zen Mode" },
		{ "<leader>zZ", function() Snacks.zen.zoom() end, desc = "Toggle Zoom" },
		{ "<leader>.", function() Snacks.scratch() end, desc = "Toggle Scratch Buffer" },
		{ "<leader>S", function() Snacks.scratch.select() end, desc = "Select Scratch Buffer" },
		{ "<leader>nh", function() Snacks.notifier.show_history() end, desc = "Notification History" },
		{ "<leader>bd", function() Snacks.bufdelete() end, desc = "Delete Buffer" },
		{ "<leader>cR", function() Snacks.rename.rename_file() end, desc = "Rename File" },
		{ "<leader>gB", function() Snacks.gitbrowse() end, desc = "Git Browse", mode = { "n", "x" } },
		{ "<leader>gg", function() Snacks.lazygit() end, desc = "Lazygit" },
		{ "<leader>un", function() Snacks.notifier.hide() end, desc = "Dismiss All Notifications" },
		{ "<c-/>", function() Snacks.terminal() end, mode = { "t", "i", "n" }, desc = "Toggle Terminal" },
		{ "<c-_>", function() Snacks.terminal() end, mode = { "t", "i", "n" }, desc = "Toggle Terminal" },
		{ "]]", function() Snacks.words.jump(vim.v.count1) end, desc = "Next Reference" },
		{ "[[", function() Snacks.words.jump(-vim.v.count1) end, desc = "Prev Reference" },
		{
			"<leader>Nn",
			desc = "Neovim News",
			function()
				Snacks.win({
					file = vim.api.nvim_get_runtime_file("doc/news.txt", false)[1],
					width = 0.6,
					height = 0.6,
					wo = {
						spell = false,
						wrap = false,
						signcolumn = "yes",
						statuscolumn = " ",
						conceallevel = 3,
					},
				})
			end,
		},
	},
	init = function()
		vim.api.nvim_create_autocmd("User", {
			pattern = "VeryLazy",
			callback = function()
				-- Setup some globals for debugging (lazy-loaded)
				_G.dd = function(...) Snacks.debug.inspect(...) end
				_G.bt = function() Snacks.debug.backtrace() end
				vim.print = _G.dd -- Override print to use snacks for `:=` command

				-- Create some toggle mappings
				Snacks.toggle.option("spell", { name = "Spelling" }):map("<leader>us")
				Snacks.toggle.option("wrap", { name = "Wrap" }):map("<leader>uw")
				Snacks.toggle.option("relativenumber", { name = "Relative Number" }):map("<leader>uL")
				Snacks.toggle.diagnostics():map("<leader>ud")
				Snacks.toggle.line_number():map("<leader>ul")
				Snacks.toggle
					.option("conceallevel", { off = 0, on = vim.o.conceallevel > 0 and vim.o.conceallevel or 2 })
					:map("<leader>uc")
				Snacks.toggle.treesitter():map("<leader>uT")
				Snacks.toggle
					.option("background", { off = "light", on = "dark", name = "Dark Background" })
					:map("<leader>ub")
				Snacks.toggle.inlay_hints():map("<leader>uh")
				Snacks.toggle.indent():map("<leader>ug")
				Snacks.toggle.dim():map("<leader>uD")
				Snacks.toggle.profiler():map("<leader>pp")
				Snacks.toggle.profiler_highlights():map("<leader>ph")
			end,
		})
		-- Snacks.bigfile turns minified or huge files into the `bigfile` filetype
		-- (no LSP, Treesitter or format). :BigfileOff gives the current buffer its
		-- real filetype back, so <leader>cf and format-on-save work again.
		vim.api.nvim_create_user_command("BigfileOff", function()
			local buf = vim.api.nvim_get_current_buf()
			if vim.bo[buf].filetype ~= "bigfile" then
				Snacks.notify.info("Not in big file mode")
				return
			end
			local ft = vim.filetype.match({ filename = vim.api.nvim_buf_get_name(buf) })
			if not ft then
				Snacks.notify.warn("Could not detect the real filetype")
				return
			end
			vim.b[buf].completion = nil
			vim.b[buf].minianimate_disable = nil
			vim.b[buf].minihipatterns_disable = nil
			vim.wo.statuscolumn = vim.go.statuscolumn
			vim.wo.conceallevel = vim.go.conceallevel
			if vim.fn.exists(":DoMatchParen") ~= 0 then
				vim.cmd("DoMatchParen")
			end
			vim.bo[buf].filetype = ft
			Snacks.notify.info(("Big file mode off: %s"):format(ft))
		end, { desc = "Leave big file mode in this buffer" })
	end,
}
