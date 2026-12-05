return {
	{ -- Autocompletion
		"saghen/blink.cmp",
		event = { "InsertEnter", "CmdlineEnter" },
		version = "1.*",
		-- blink's built-in snippet source reads friendly-snippets and expands them
		-- with Neovim's own vim.snippet; <Tab>/<S-Tab> jump between placeholders.
		dependencies = { "rafamadriz/friendly-snippets", "folke/lazydev.nvim" },
		---@module 'blink.cmp'
		---@type blink.cmp.Config
		opts = {
			keymap = { preset = "default" },
			appearance = { nerd_font_variant = "mono" },
			completion = {
				ghost_text = { enabled = true },
				documentation = { auto_show = false, auto_show_delay_ms = 500 },
			},
			sources = {
				default = {
					"lsp",
					"path",
					"snippets",
					"buffer",
				},
				per_filetype = {
					-- LazyDev is useful only for Lua/Neovim APIs. Keeping it out of the
					-- global provider set avoids needless provider work in every language.
					lua = { inherit_defaults = true, "lazydev" },
					-- Dadbod owns schema-aware SQL completion. sqls was intentionally
					-- removed from the LSP stack to avoid duplicate completion engines.
					sql = { "snippets", "dadbod", "buffer" },
					mysql = { "snippets", "dadbod", "buffer" },
					plsql = { "snippets", "dadbod", "buffer" },
				},
				providers = {
					dadbod = {
						name = "Dadbod",
						module = "vim_dadbod_completion.blink",
					},
					lazydev = {
						name = "LazyDev",
						module = "lazydev.integrations.blink",
						score_offset = 100,
					},
				},
			},
			fuzzy = { implementation = "prefer_rust_with_warning" },
			signature = { enabled = true },
		},
	},
}
