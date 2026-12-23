-- Start screen content: a greeting with where you are, and the files Git sees as
-- changed (handy after coding agents worked in the project).
local M = {}

local MAX_CHANGES = 6
local PATH_WIDTH = 50 -- a pane is 60 wide: indent, state and key take the rest

function M.header()
	local hour = tonumber(os.date("%H"))
	local greeting = hour < 5 and "Good night"
		or hour < 12 and "Good morning"
		or hour < 18 and "Good afternoon"
		or "Good evening"
	local user = (vim.env.USER or ""):gsub("^%l", string.upper)
	local root = Snacks.git.get_root()
	local place = vim.fn.fnamemodify(root or vim.uv.cwd(), ":~")
	return {
		align = "center",
		padding = 2,
		text = {
			{ greeting .. (user ~= "" and ", " .. user or "") .. "\n", hl = "header" },
			{ place, hl = "special" },
			{ "  ·  " .. os.date("%d.%m.%Y"), hl = "footer" },
		},
	}
end

-- git runs off the startup path; the screen is redrawn once its answer arrives.
-- `asked` is the project of the last question; it is cleared when a start screen
-- closes, so the next one asks again.
local changes, shown_root, asked = {}, nil, nil

vim.api.nvim_create_autocmd("User", {
	group = vim.api.nvim_create_augroup("chiki_dashboard", { clear = true }),
	pattern = "SnacksDashboardClosed",
	callback = function() asked = nil end,
})

local function request(root)
	asked = root
	-- No optional locks: an agent may be committing in the same project right now.
	vim.system(
		{ "git", "--no-optional-locks", "-C", root, "status", "--porcelain", "-z", "--no-renames" },
		{ timeout = 10000 },
		vim.schedule_wrap(function(result)
			if asked ~= root then
				return
			end
			changes = result.code == 0 and vim.split(result.stdout, "\0", { plain = true, trimempty = true }) or {}
			Snacks.dashboard.update()
		end)
	)
end

--- Cuts a long path from the left, so the file name and the key beside it stay visible.
local function fit(path, width)
	path = path:gsub("%c", "?")
	if vim.fn.strdisplaywidth(path) <= width then
		return path
	end
	while vim.fn.strdisplaywidth(path) > width - 1 do
		path = vim.fn.strcharpart(path, 1)
	end
	return "…" .. path
end

function M.changes()
	local root = Snacks.git.get_root()
	if not root then
		return {}
	end
	if asked ~= root then
		if shown_root ~= root then
			changes, shown_root = {}, root
		end
		request(root)
	end
	if #changes == 0 then
		return {}
	end

	local shown = math.min(#changes, MAX_CHANGES)
	local title = ("Changed (%d)"):format(#changes)
	local items = { { icon = " ", title = title, pane = 2 } }
	for i = 1, shown do
		local state, path = changes[i]:sub(1, 2), changes[i]:sub(4)
		items[#items + 1] = {
			pane = 2,
			indent = 2,
			autokey = true,
			desc = { { vim.trim(state) .. " ", hl = "special", width = 3 }, { fit(path, PATH_WIDTH), hl = "file" } },
			action = function() vim.cmd.edit(vim.fn.fnameescape(root .. "/" .. path)) end,
		}
	end
	items[#items].padding = 1
	return items
end

return M
