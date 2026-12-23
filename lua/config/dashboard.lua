-- Start screen content: a greeting with where you are, and the files Git sees as
-- changed (handy after coding agents worked in the project).
local M = {}

local MAX_CHANGES = 6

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
local changes, requested = {}, nil

local function request(root)
	requested = root
	vim.system(
		{ "git", "-C", root, "-c", "core.quotePath=false", "status", "--porcelain", "--no-renames" },
		{ text = true },
		vim.schedule_wrap(function(result)
			changes = result.code == 0 and vim.split(result.stdout, "\n", { trimempty = true }) or {}
			Snacks.dashboard.update()
		end)
	)
end

function M.changes()
	local root = Snacks.git.get_root()
	if not root then
		return {}
	end
	if requested ~= root then
		changes = {}
		request(root)
	end
	if #changes == 0 then
		return {}
	end

	local shown = math.min(#changes, MAX_CHANGES)
	local title = ("Changed (%d)"):format(#changes)
	local items = { { icon = " ", title = title, pane = 2 } }
	for i = 1, shown do
		local state, path = changes[i]:sub(1, 2), changes[i]:sub(4):gsub('^"(.*)"$', "%1")
		items[#items + 1] = {
			pane = 2,
			indent = 2,
			autokey = true,
			desc = { { vim.trim(state) .. " ", hl = "special", width = 3 }, { path, hl = "file" } },
			action = function() vim.cmd.edit(vim.fn.fnameescape(root .. "/" .. path)) end,
		}
	end
	items[#items].padding = 1
	return items
end

return M
