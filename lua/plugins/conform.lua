return {
	{ -- Autoformat
		"stevearc/conform.nvim",
		event = { "BufWritePre" },
		cmd = { "ConformInfo" },
		keys = {
			{
				"<leader>cf",
				function() require("conform").format({ async = true, lsp_format = "fallback" }) end,
				mode = { "n", "x" },
				desc = "[F]ormat buffer",
			},
		},
		opts = {
			notify_on_error = false,
			format_on_save = function(bufnr)
				local ft = vim.bo[bufnr].filetype
				local disable_filetypes = { c = true, cpp = true }
				if disable_filetypes[ft] then
					return nil
				end
				-- Their language servers rewrite the whole file with defaults the project never
				-- chose (TypeScript gets 4 spaces), so on save only a project formatter from
				-- formatters_by_ft touches them; <leader>cf still asks the server.
				local ask_first = {
					javascript = true,
					javascriptreact = true,
					typescript = true,
					typescriptreact = true,
					json = true,
					jsonc = true,
					css = true,
					scss = true,
					less = true,
					html = true,
					htmlangular = true,
					vue = true,
					svelte = true,
					astro = true,
					yaml = true,
					toml = true, -- its server also sorts keys
				}
				-- The first part, so yaml.docker-compose counts as yaml.
				local only_project = ask_first[ft:match("^[^.]*")]
				local sql_filetypes = { sql = true, mysql = true, plsql = true }
				return {
					-- SQLFluff is a Python CLI and can take noticeably longer to start than
					-- Stylua/Ruff/Rustfmt, especially on its first invocation.
					timeout_ms = sql_filetypes[ft] and 3000 or 500,
					lsp_format = only_project and "never" or "fallback",
					-- No "Formatters unavailable" outside Biome projects: nothing is expected.
					-- A Biome project still hears that Biome is missing.
					quiet = only_project
						and not vim.fs.root(bufnr, { "biome.json", "biome.jsonc", ".biome.json", ".biome.jsonc" }),
				}
			end,
			formatters = {
				-- Only in projects with a biome.json; elsewhere nothing formats these on save.
				biome = { require_cwd = true },
				sqlfluff = {
					-- Conform's built-in SQLFluff formatter requires a discovered config
					-- directory. This custom definition also supports ad-hoc SQL buffers
					-- by supplying a dialect inferred from Dadbod/filetype when needed.
					inherit = false,
					command = "sqlfluff",
					stdin = true,
					cwd = function(_, ctx) return ctx.dirname end,
					args = function(_, ctx)
						local args = require("config.sql").sqlfluff_args(ctx.buf, "format")
						table.insert(args, "-")
						return args
					end,
				},
			},
			formatters_by_ft = {
				lua = { "stylua" },
				javascript = { "biome" },
				javascriptreact = { "biome" },
				typescript = { "biome" },
				typescriptreact = { "biome" },
				json = { "biome" },
				jsonc = { "biome" },
				css = { "biome" },
				python = { "ruff_format" },
				rust = { "rustfmt" },
				sql = { "sqlfluff" },
				mysql = { "sqlfluff" },
				plsql = { "sqlfluff" },
			},
		},
	},
}
