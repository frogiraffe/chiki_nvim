local markdown_filetypes = { "markdown", "markdown.mdx", "quarto" }

return {
	{
		"MeanderingProgrammer/render-markdown.nvim",
		ft = markdown_filetypes,
		---@module 'render-markdown'
		---@type render.md.UserConfig
		opts = {
			-- In-process LSP is the recommended source (works with blink.cmp).
			completions = { lsp = { enabled = true } },
			-- No latex parser or converter is installed; :checkhealth only warned about it.
			latex = { enabled = false },
		},
	},
}
