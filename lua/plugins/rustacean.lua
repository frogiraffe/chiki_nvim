return {
	{
		"mrcjkb/rustaceanvim",
		version = "^9",
		lazy = false, -- rustaceanvim self-lazy-loads via ftplugin/rust.lua
		init = function()
			vim.g.rustaceanvim = {
				server = {
					cmd = function()
						local exepath = vim.fn.exepath("rust-analyzer")
						if exepath ~= "" then
							return { exepath }
						end
						return { "rustup", "run", "stable", "rust-analyzer" }
					end,
					-- In a Cargo project bacon-ls owns the diagnostics; both together show every error
					-- twice. A file of its own has only rust-analyzer's.
					settings = function(root, defaults)
						local settings = require("rustaceanvim.config.server").load_rust_analyzer_settings(
							root,
							{ default_settings = defaults }
						)
						if root and vim.uv.fs_stat(root .. "/Cargo.toml") then
							settings["rust-analyzer"].diagnostics = { enable = false }
						end
						return settings
					end,
					default_settings = {
						["rust-analyzer"] = {
							checkOnSave = false, -- bacon-ls owns cargo diagnostics
							files = {
								exclude = {
									".direnv",
									".git",
									".github",
									"node_modules",
									"target",
									"venv",
									".venv",
								},
								watcher = "client",
							},
						},
					},
				},
			}
		end,
	},
}
