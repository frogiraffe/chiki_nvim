-- lualine reloads this file on every setup(), so it always shows the current
-- palette. A colorscheme picked over the base one gets lualine's own derivation.
if vim.g.colors_name ~= "minisummer" then
	package.loaded["lualine.themes.auto"] = nil
	return require("lualine.themes.auto")
end
return require("config.theme").lualine()
