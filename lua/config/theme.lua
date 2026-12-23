-- The look on top of the colorscheme: distinct syntax hues and "dark glass" UI,
-- both derived at run time from three colors (background, foreground, accent).
-- The source is Noctalia's wallpaper palette (lua/matugen.lua, loaded through
-- base16) at startup and on SIGUSR1, and the colorscheme itself on :colorscheme
-- minisummer. Other colorschemes are left exactly as their authors made them.
local M = {}

local BASE_SCHEME = "minisummer"

---@type table<string, string> the last computed palette
local p = {}

local function rgb(hex) return tonumber(hex:sub(2, 3), 16), tonumber(hex:sub(4, 5), 16), tonumber(hex:sub(6, 7), 16) end

local function mix(a, b, t)
	local ar, ag, ab = rgb(a)
	local br, bg, bb = rgb(b)
	return string.format("#%02x%02x%02x", ar + (br - ar) * t + 0.5, ag + (bg - ag) * t + 0.5, ab + (bb - ab) * t + 0.5)
end

local function linear(c)
	c = c / 255
	return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
end

local function luminance(hex)
	local r, g, b = rgb(hex)
	return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
end

function M.contrast(a, b)
	local x, y = luminance(a), luminance(b)
	return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05)
end

-- OKLCH keeps equal lightness looking equal across hues.
local function to_lch(hex)
	local r, g, b = rgb(hex)
	r, g, b = linear(r), linear(g), linear(b)
	local l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ^ (1 / 3)
	local m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ^ (1 / 3)
	local s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ^ (1 / 3)
	local L = 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s
	local A = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s
	local B = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s
	return L, math.sqrt(A * A + B * B), math.deg(math.atan2(B, A)) % 360
end

local function from_lch(L, C, h)
	local A, B = C * math.cos(math.rad(h)), C * math.sin(math.rad(h))
	local l = (L + 0.3963377774 * A + 0.2158037573 * B) ^ 3
	local m = (L - 0.1055613458 * A - 0.0638541728 * B) ^ 3
	local s = (L - 0.0894841775 * A - 1.291485548 * B) ^ 3
	local function channel(c)
		c = math.min(1, math.max(0, c))
		c = c <= 0.0031308 and c * 12.92 or 1.055 * c ^ (1 / 2.4) - 0.055
		return math.floor(c * 255 + 0.5)
	end
	return string.format(
		"#%02x%02x%02x",
		channel(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
		channel(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
		channel(-0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s)
	)
end

--- Compute every color the look uses from the scheme's three anchors.
function M.palette(bg, fg, accent)
	local light = luminance(bg) > 0.35
	local _, chroma, accent_hue = to_lch(accent)
	chroma = math.min(0.13, math.max(0.09, chroma))
	local surface = mix(bg, fg, light and 0.035 or 0.045)

	-- Push a color away from the background until it reaches `ratio` on the
	-- raised surface, the hardest background text sits on.
	local function readable(L, C, h, ratio)
		local color = from_lch(L, C, h)
		while M.contrast(color, surface) < ratio and L > 0 and L < 1 do
			L = L + (light and -0.02 or 0.02)
			color = from_lch(L, C, h)
		end
		return color
	end

	-- Fixed hue slots keep the roles apart; each leans up to 15 degrees toward
	-- the wallpaper's accent so the set belongs to the current palette.
	local function hue(slot, c)
		local delta = (accent_hue - slot + 180) % 360 - 180
		local h = slot + math.max(-15, math.min(15, delta * 0.4))
		return readable(light and 0.5 or 0.8, c or chroma, h % 360, 4.8)
	end

	local text_L, text_C, text_h = to_lch(fg)
	local text = readable(text_L, text_C, text_h, 7)
	local accent_L = to_lch(accent)

	return {
		bg = bg,
		fg = text,
		surface = surface,
		line = mix(bg, fg, light and 0.05 or 0.065),
		border = mix(bg, fg, 0.22),
		faint = readable(light and 0.65 or 0.55, 0.015, accent_hue, 3),
		muted = readable(light and 0.5 or 0.72, 0.02, accent_hue, 4.6),
		accent = readable(accent_L, chroma, accent_hue, 4.8),
		selection = mix(bg, accent, light and 0.22 or 0.24),
		keyword = hue(310),
		func = hue(250),
		type = hue(195, chroma * 0.9),
		string = hue(145),
		constant = hue(60),
		parameter = hue(95, chroma * 0.6),
		special = hue(355),
		property = readable(light and 0.45 or 0.84, 0.05, accent_hue, 4.8),
		red = hue(25, 0.13),
		yellow = hue(90),
		green = hue(145),
		blue = hue(250),
		cyan = hue(195),
	}
end

local function groups(c)
	local pill = { fg = c.bg, bg = c.fg, bold = true }
	local float = { fg = c.fg, bg = c.surface }
	local edge = { fg = c.border, bg = c.surface }

	local g = {
		-- Editor. Normal has no background so the terminal's glass shows through.
		Normal = { fg = c.fg, bg = vim.g.neovide and c.bg or "NONE" },
		NormalNC = { link = "Normal" },
		NormalFloat = float,
		FloatBorder = edge,
		FloatTitle = pill,
		FloatFooter = { fg = c.muted, bg = c.surface },
		WinSeparator = { fg = c.border },
		LineNr = { fg = c.faint },
		CursorLine = { bg = c.line },
		CursorLineNr = { fg = c.accent, bold = true },
		CursorLineSign = { bg = c.line },
		Visual = { bg = c.selection },
		Search = { fg = c.fg, bg = mix(c.bg, c.yellow, 0.3) },
		CurSearch = pill,
		IncSearch = pill,
		MatchParen = { fg = c.accent, bg = c.selection, bold = true },
		Folded = { fg = c.muted, bg = c.line },
		NonText = { fg = c.faint },
		Whitespace = { fg = c.border },
		StatusLine = { fg = c.fg },
		StatusLineNC = { fg = c.muted },
		Pmenu = float,
		PmenuSel = { bg = c.selection, bold = true },
		PmenuBorder = edge,
		PmenuSbar = { bg = c.surface },
		PmenuThumb = { bg = c.border },
		PmenuMatch = { fg = c.accent, bold = true },
		Title = { fg = c.accent, bold = true },
		Directory = { fg = c.func },

		-- Syntax
		Comment = { fg = c.faint, italic = true },
		["@comment.documentation"] = { fg = c.muted, italic = true },
		Constant = { fg = c.constant },
		Number = { fg = c.constant },
		Boolean = { fg = c.constant },
		Float = { fg = c.constant },
		String = { fg = c.string },
		Character = { fg = c.string },
		Identifier = { fg = c.fg },
		Function = { fg = c.func },
		Statement = { fg = c.keyword },
		Keyword = { fg = c.keyword },
		Conditional = { fg = c.keyword },
		Repeat = { fg = c.keyword },
		Exception = { fg = c.keyword },
		Include = { fg = c.keyword },
		PreProc = { fg = c.keyword },
		Define = { fg = c.keyword },
		Macro = { fg = c.special },
		Type = { fg = c.type },
		StorageClass = { fg = c.keyword },
		Structure = { fg = c.type },
		Typedef = { fg = c.type },
		Operator = { fg = c.muted },
		Delimiter = { fg = c.muted },
		Special = { fg = c.special },
		SpecialChar = { fg = c.special },
		Tag = { fg = c.func },
		Todo = pill,
		["@variable"] = { fg = c.fg },
		["@variable.builtin"] = { fg = c.special, italic = true },
		["@variable.parameter"] = { fg = c.parameter },
		["@variable.member"] = { fg = c.property },
		["@property"] = { fg = c.property },
		["@constant"] = { link = "Constant" },
		["@constant.builtin"] = { fg = c.constant },
		["@module"] = { fg = c.type },
		["@label"] = { fg = c.special },
		["@string"] = { link = "String" },
		["@string.documentation"] = { fg = c.muted, italic = true },
		["@string.escape"] = { fg = c.special },
		["@string.regexp"] = { fg = c.special },
		["@string.special.url"] = { fg = c.blue, underline = true },
		["@function"] = { link = "Function" },
		["@function.builtin"] = { fg = c.func, italic = true },
		["@function.macro"] = { link = "Macro" },
		["@constructor"] = { fg = c.type },
		["@attribute"] = { fg = c.special },
		["@keyword"] = { link = "Keyword" },
		["@operator"] = { link = "Operator" },
		["@punctuation.bracket"] = { link = "Delimiter" },
		["@punctuation.delimiter"] = { link = "Delimiter" },
		["@punctuation.special"] = { fg = c.special },
		["@type"] = { link = "Type" },
		["@type.builtin"] = { fg = c.type, italic = true },
		["@tag"] = { link = "Tag" },
		["@tag.attribute"] = { fg = c.parameter },
		["@tag.delimiter"] = { link = "Delimiter" },
		["@markup.heading"] = { fg = c.accent, bold = true },
		["@markup.heading.1"] = { fg = c.func, bold = true },
		["@markup.heading.2"] = { fg = c.keyword, bold = true },
		["@markup.heading.3"] = { fg = c.type, bold = true },
		["@markup.heading.4"] = { fg = c.string, bold = true },
		["@markup.strong"] = { bold = true },
		["@markup.italic"] = { italic = true },
		["@markup.raw"] = { fg = c.string },
		["@markup.link"] = { fg = c.blue },
		["@markup.link.url"] = { fg = c.faint, underline = true },
		["@markup.list"] = { fg = c.accent },
		["@markup.quote"] = { fg = c.muted, italic = true },
		["@lsp.type.parameter"] = { link = "@variable.parameter" },
		["@lsp.type.property"] = { link = "@property" },
		["@lsp.type.namespace"] = { link = "@module" },

		-- Diagnostics and changes
		DiagnosticError = { fg = c.red },
		DiagnosticWarn = { fg = c.yellow },
		DiagnosticInfo = { fg = c.blue },
		DiagnosticHint = { fg = c.cyan },
		DiagnosticOk = { fg = c.green },
		DiagnosticUnnecessary = { fg = c.faint },
		Added = { fg = c.green },
		Changed = { fg = c.yellow },
		Removed = { fg = c.red },
		DiffAdd = { bg = mix(c.bg, c.green, 0.18) },
		DiffChange = { bg = mix(c.bg, c.yellow, 0.14) },
		DiffDelete = { fg = c.faint, bg = mix(c.bg, c.red, 0.16) },
		DiffText = { bg = mix(c.bg, c.yellow, 0.3) },
		MiniDiffSignAdd = { fg = c.green },
		MiniDiffSignChange = { fg = c.yellow },
		MiniDiffSignDelete = { fg = c.red },

		-- Completion
		BlinkCmpMenu = float,
		BlinkCmpMenuBorder = edge,
		BlinkCmpMenuSelection = { link = "PmenuSel" },
		BlinkCmpLabelMatch = { fg = c.accent, bold = true },
		BlinkCmpDoc = float,
		BlinkCmpDocBorder = edge,
		BlinkCmpDocSeparator = edge,
		BlinkCmpSignatureHelp = float,
		BlinkCmpSignatureHelpBorder = edge,
		BlinkCmpGhostText = { fg = c.faint, italic = true },

		-- Picker, explorer, notifications, indent guides
		SnacksPickerListCursorLine = { bg = c.selection },
		SnacksPickerPreviewCursorLine = { bg = c.line },
		SnacksPickerMatch = { fg = c.accent, bold = true },
		SnacksPickerDir = { fg = c.muted },
		SnacksPickerPrompt = { fg = c.accent, bg = c.surface },
		SnacksIndent = { fg = c.line },
		SnacksIndentScope = { fg = mix(c.bg, c.accent, 0.5) },
		SnacksIndentChunk = { fg = mix(c.bg, c.accent, 0.65) },

		-- Start screen
		SnacksDashboardHeader = { fg = c.fg, bold = true },
		SnacksDashboardSpecial = { fg = c.accent },
		SnacksDashboardTitle = { fg = c.accent, bold = true },
		SnacksDashboardIcon = { fg = c.accent },
		SnacksDashboardDesc = { fg = c.fg },
		SnacksDashboardKey = { fg = c.accent, bold = true },
		SnacksDashboardFile = { fg = c.fg },
		SnacksDashboardDir = { fg = c.faint },
		SnacksDashboardFooter = { fg = c.faint },

		-- which-key, command line, jump labels, Markdown
		WhichKey = { fg = c.accent, bold = true },
		WhichKeyGroup = { fg = c.keyword },
		WhichKeyDesc = { fg = c.fg },
		WhichKeySeparator = { fg = c.faint },
		WhichKeyNormal = float,
		WhichKeyBorder = edge,
		WhichKeyTitle = pill,
		NoiceCmdlinePopupBorder = { fg = c.border },
		NoiceCmdlinePopupBorderSearch = { fg = c.border },
		NoiceCmdlinePopupTitle = { fg = c.accent, bold = true },
		NoiceCmdlineIcon = { fg = c.accent },
		NoiceCmdlinePopupTitleCmdline = { link = "NoiceCmdlinePopupTitle" },
		NoiceCmdlinePopupTitleSearch = { link = "NoiceCmdlinePopupTitle" },
		NoiceCmdlinePopupTitleLua = { link = "NoiceCmdlinePopupTitle" },
		NoiceCmdlinePopupTitleHelp = { link = "NoiceCmdlinePopupTitle" },
		FlashLabel = pill,
		RenderMarkdownTableHead = { fg = c.border },
		RenderMarkdownTableRow = { fg = c.border },
		RenderMarkdownCode = { bg = c.surface },
		RenderMarkdownCodeInline = { fg = c.string, bg = c.surface },
	}

	for i, color in ipairs({ c.func, c.keyword, c.type, c.string, c.parameter, c.constant }) do
		g["RenderMarkdownH" .. i .. "Bg"] = { bg = mix(c.bg, color, 0.12) }
	end
	for name, color in pairs({ Error = c.red, Warn = c.yellow, Info = c.blue, Hint = c.cyan }) do
		g["DiagnosticUnderline" .. name] = { undercurl = true, sp = color }
		g["DiagnosticVirtualText" .. name] = { fg = color, bg = mix(c.bg, color, 0.1) }
	end
	return g
end

local function paint(bg, fg, accent)
	p = M.palette(bg, fg, accent)
	if not vim.g.neovide then
		-- Gutter, sign and message groups repeat the editor background; drop it
		-- everywhere so no opaque patch is left on the glass.
		local editor_bg = tonumber(bg:sub(2), 16)
		for name, hl in pairs(vim.api.nvim_get_hl(0, {})) do
			if hl.bg == editor_bg and not hl.link then
				hl.bg = nil
				vim.api.nvim_set_hl(0, name, hl)
			end
		end
	end
	for name, hl in pairs(groups(p)) do
		vim.api.nvim_set_hl(0, name, hl)
	end
	if package.loaded["lualine"] then
		require("lualine").setup()
	end
end

local busy = false

--- Repaint from Noctalia's palette. False when there is none.
local function from_wallpaper()
	local base16 = package.loaded["base16-colorscheme"]
	local colors = base16 and base16.colors
	-- A half-written or unrendered palette must not stop the rest of the config.
	for _, key in ipairs({ "base00", "base05", "base0D" }) do
		if not (colors and tostring(colors[key]):match("^#%x%x%x%x%x%x$")) then
			return false
		end
	end
	-- A light wallpaper needs 'background' to follow, or plugins keep their dark
	-- variants. Setting it reloads the colorscheme, so run matugen again after.
	local background = luminance(colors.base00) > 0.35 and "light" or "dark"
	if vim.o.background ~= background then
		busy = true
		vim.o.background = background
		require("matugen").setup()
		busy = false
	end
	paint(colors.base00, colors.base05, colors.base0D)
	return true
end

--- Without Noctalia, the colorscheme's own three colors.
local function from_colorscheme()
	local function color(group, key)
		local value = vim.api.nvim_get_hl(0, { name = group, link = false })[key]
		return value and string.format("#%06x", value)
	end
	local bg, fg, accent = color("Normal", "bg"), color("Normal", "fg"), color("Function", "fg")
	if bg and fg and accent then
		paint(bg, fg, accent)
	end
end

--- The statusline in the same language: a light pill for the mode and the
--- position, a raised chip for Git, nothing behind the rest.
function M.lualine()
	local function mode(color)
		return {
			a = { fg = p.bg, bg = color, gui = "bold" },
			b = { fg = p.fg, bg = p.surface },
			c = { fg = p.muted, bg = "NONE" },
		}
	end
	return {
		normal = mode(p.fg),
		insert = mode(p.green),
		visual = mode(p.keyword),
		replace = mode(p.red),
		command = mode(p.yellow),
		terminal = mode(p.cyan),
		inactive = mode(p.muted),
	}
end

function M.setup()
	if not from_wallpaper() then
		from_colorscheme()
	end

	local group = vim.api.nvim_create_augroup("chiki_theme", { clear = true })
	vim.api.nvim_create_autocmd("ColorScheme", {
		group = group,
		pattern = BASE_SCHEME,
		callback = function()
			if busy then
				return
			end
			-- Reloading the base scheme (or leaving the colorscheme picker) wiped the
			-- wallpaper's groups; the palette file brings them back.
			busy = true
			pcall(function() require("matugen").setup() end)
			busy = false
			if not from_wallpaper() then
				from_colorscheme()
			end
		end,
	})
	-- Noctalia rewrites lua/matugen.lua and sends SIGUSR1; matugen reloads itself
	-- in a scheduled callback, so repaint shortly after it.
	vim.api.nvim_create_autocmd("Signal", {
		group = group,
		pattern = "SIGUSR1",
		callback = function()
			vim.defer_fn(function()
				local scheme = vim.g.colors_name
				if scheme and scheme ~= BASE_SCHEME then
					-- matugen has just painted over the colorscheme you chose.
					vim.cmd.colorscheme(scheme)
				else
					from_wallpaper()
				end
			end, 50)
		end,
	})
end

return M
