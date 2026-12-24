return {
	{
		"folke/flash.nvim",
		event = "VeryLazy",
		---@type Flash.Config
		opts = {
			modes = {
				char = {
					jump_labels = true,
					-- flash reads the key after f/t itself, past 'langmap': ş and ö are
					-- the Turkish layout's ; and ,
					char_actions = function(motion)
						return {
							[";"] = "next",
							[","] = "prev",
							["ş"] = "next",
							["ö"] = "prev",
							[motion:lower()] = "right",
							[motion:upper()] = "left",
						}
					end,
				},
				search = {
					enabled = true,
				},
			},
		},
		keys = {
			{
				"s",
				mode = { "n", "x", "o" },
				function() require("flash").jump() end,
				desc = "Flash",
			},
			{
				"S",
				mode = { "n", "o" },
				function() require("flash").treesitter() end,
				desc = "Flash Treesitter",
			},
			-- Visual S belongs to nvim-surround (wrap selection), so Flash
			-- Treesitter lives on <leader>v in visual mode.
			{
				"<leader>v",
				mode = "x",
				function() require("flash").treesitter() end,
				desc = "Flash Treesitter",
			},
			{
				"r",
				mode = "o",
				function() require("flash").remote() end,
				desc = "Remote Flash",
			},
			{
				"R",
				mode = { "o", "x" },
				function() require("flash").treesitter_search() end,
				desc = "Treesitter Search",
			},
			{
				"<c-s>",
				mode = { "c" },
				function() require("flash").toggle() end,
				desc = "Toggle Flash Search",
			},
		},
	},
}
