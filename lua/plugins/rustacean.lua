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
					default_settings = {
						["rust-analyzer"] = {
							-- bacon-ls owns the diagnostics; both together show every error twice.
							checkOnSave = false,
							diagnostics = { enable = false },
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
