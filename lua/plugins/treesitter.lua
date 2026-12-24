return {
	{
		"nvim-treesitter/nvim-treesitter",
		branch = "main",
		version = false,
		-- nvim-treesitter's main branch does not support lazy-loading; keeping it
		-- eager ensures parser/query runtimepaths exist before consumers query them.
		lazy = false,
		cmd = { "TSUpdate", "TSInstall", "TSLog", "TSUninstall" },
		build = ":TSUpdate",
		config = function()
			local ts = require("nvim-treesitter")
			ts.setup()

			local ensure_installed = {
				"bash",
				"c",
				"cpp",
				"css",
				"csv",
				"diff",
				"dockerfile",
				"fish",
				"go",
				"html",
				"javascript",
				"json",
				"kdl",
				"lua",
				"luadoc",
				"luau",
				"markdown",
				"markdown_inline",
				"python",
				"query",
				"regex",
				"ron",
				"rust",
				"scss",
				"sql",
				"toml",
				"tsx",
				"typescript",
				"vim",
				"vimdoc",
				"yaml",
			}

			local installed = {}
			local function refresh_installed()
				installed = {}
				for _, lang in ipairs(ts.get_installed()) do
					installed[lang] = true
				end
			end
			refresh_installed()

			local function set_folds(buf)
				for _, win in ipairs(vim.api.nvim_list_wins()) do
					if vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == buf then
						vim.wo[win].foldmethod = "expr"
						vim.wo[win].foldexpr = "v:lua.vim.treesitter.foldexpr()"
					end
				end
			end

			local LONG_LINE = 10000

			local function attach(buf)
				if not vim.api.nvim_buf_is_valid(buf) or not vim.api.nvim_buf_is_loaded(buf) then
					return
				end
				if vim.bo[buf].buftype ~= "" then
					return
				end

				local ft = vim.bo[buf].filetype
				local lang = ft ~= "" and vim.treesitter.language.get_lang(ft) or nil
				if not lang or not installed[lang] then
					return
				end

				-- A single very long line (an inline script in a saved web page) stalls
				-- the Treesitter highlighter on keypresses, even when the file passes
				-- Snacks.bigfile's average-line-length gate. Such buffers keep LSP and
				-- formatting and fall back to regex syntax; <leader>uT turns TS back on.
				-- Checked once per buffer, so <leader>uT is not undone on BufWinEnter.
				if vim.b[buf].long_line == nil then
					vim.b[buf].long_line = false
					for _, line in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
						if #line > LONG_LINE then
							vim.b[buf].long_line = true
							local function use_syntax()
								if not vim.api.nvim_buf_is_valid(buf) then
									return
								end
								if vim.treesitter.highlighter.active[buf] then
									vim.treesitter.stop(buf)
								end
								vim.bo[buf].syntax = ft
							end
							use_syntax()
							-- Snacks.quickfile starts TS on BufReadPost, after FileType: stop
							-- it once more when the current event has finished.
							vim.schedule(use_syntax)
							return
						end
					end
				end

				if vim.treesitter.highlighter.active[buf] then
					set_folds(buf)
					return
				end
				if vim.b[buf].long_line then
					return
				end

				-- Snacks.bigfile is the single large-file gate. It changes oversized
				-- buffers to the `bigfile` filetype and prevents LSP/Treesitter work,
				-- avoiding a second, much lower size threshold here.
				if pcall(vim.treesitter.start, buf, lang) then
					set_folds(buf)
				end
			end

			vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter" }, {
				group = vim.api.nvim_create_augroup("chiki_treesitter", { clear = true }),
				callback = function(event) attach(event.buf) end,
			})

			local missing = vim.tbl_filter(function(lang) return not installed[lang] end, ensure_installed)
			if #missing > 0 then
				local task = ts.install(missing, { summary = true })
				if task and task.await then
					task:await(function()
						refresh_installed()
						vim.schedule(function()
							for _, buf in ipairs(vim.api.nvim_list_bufs()) do
								attach(buf)
							end
						end)
					end)
				end
			end

			vim.schedule(function() attach(vim.api.nvim_get_current_buf()) end)
		end,
	},
	-- Only provides textobject queries for mini.ai (af/if, ac/ic, ao/io); no
	-- keymaps are created, so mini.bracketed keeps ]f/]c/... . Loaded by mini.ai.
	{
		"nvim-treesitter/nvim-treesitter-textobjects",
		branch = "main",
	},
}
