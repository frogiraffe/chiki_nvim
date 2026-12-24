return {
	{
		"kylechui/nvim-surround",
		version = "^4.0.0", -- Use for stability; omit to use `main` branch for the latest features
		event = "VeryLazy",
		-- Optional since v4.0.0 (`setup` is no longer required); see `:h nvim-surround.configuration`
		-- nvim-surround reads its target itself, past 'langmap': the Turkish layout keys.
		opts = {
			aliases = {
				["ğ"] = "[",
				["ü"] = "]",
				["Ğ"] = "{",
				["Ü"] = "}",
				["ö"] = ",",
				["ç"] = ".",
				["ş"] = ";",
				["Ş"] = ":",
			},
		},
	},
}
