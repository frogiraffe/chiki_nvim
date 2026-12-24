-- In a Cargo project bacon-ls owns the diagnostics; both together show every error twice. A file of
-- its own has only rust-analyzer's. One rust-analyzer serves both kinds of file at once, so this is
-- decided for each file and not in the server's settings.
local function in_cargo_project(uri) return vim.fs.root(vim.uri.to_fname(uri), "Cargo.toml") ~= nil end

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
					handlers = {
						["textDocument/publishDiagnostics"] = function(err, result, ctx)
							if result and in_cargo_project(result.uri) then
								result.diagnostics = {}
							end
							return vim.lsp.handlers[ctx.method](err, result, ctx)
						end,
						["textDocument/diagnostic"] = function(err, result, ctx)
							if result and result.items and in_cargo_project(ctx.params.textDocument.uri) then
								result.items, result.relatedDocuments = {}, nil
							end
							return vim.lsp.handlers[ctx.method](err, result, ctx)
						end,
					},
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
