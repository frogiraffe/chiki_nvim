-- :NvimUpdate brings the newest config from GitHub, then offers to send what changed here. The
-- repository is public, so the question shows every file and commit first, and exactly those are sent:
-- what changes while it is open stays here.
local M = {}

local config_dir = vim.fn.stdpath("config")
local NETWORK = { timeout = 120000 } -- only for the network: a local step must not be cut halfway
local running = false

local function notify(message, level) vim.notify(message, level or vim.log.levels.INFO, { title = "NvimUpdate" }) end

-- Runs git inside the coroutine of M.update. Returns its output, or nil and the reason.
local function try(args, options)
	local co = assert(coroutine.running())
	options = options or {}
	local started, err = pcall(vim.system, vim.list_extend({ "git", "-C", config_dir }, args), {
		text = true,
		timeout = options.timeout,
		env = { GIT_TERMINAL_PROMPT = "0", GIT_INDEX_FILE = options.index, LC_ALL = "C" },
	}, function(result)
		vim.schedule(function() coroutine.resume(co, result) end)
	end)
	if not started then
		return nil, tostring(err)
	end

	local result = coroutine.yield()
	local out, why = vim.trim(result.stdout or ""), vim.trim(result.stderr or "")
	if result.code == 0 then
		return out, why
	end
	if result.code == 124 and why == "" then
		why = "no answer within two minutes"
	end
	return nil, why ~= "" and why or out
end

local function git(args, options)
	local out, why = try(args, options)
	if not out then
		error(("git %s: %s"):format(args[1], why), 0)
	end
	return out
end

local function lines(text) return vim.split(text, "\n", { trimempty = true }) end

-- Local commits go on top of GitHub's. Uncommitted changes are set aside by git itself, which puts them
-- back afterwards, also when it has to give up.
local function pull(remote)
	local out, note = try({ "rebase", "--autostash", remote })
	if not out then
		try({ "rebase", "--abort" })
		error(
			"GitHub's changes do not fit onto the ones here; nothing was changed. By hand: git -C "
				.. config_dir
				.. " rebase "
				.. remote
				.. "\n"
				.. note,
			0
		)
	end
	if (out .. note):find("safe in the stash", 1, true) then
		notify(
			"GitHub changed the same lines as your uncommitted edits. Yours are kept: git -C "
				.. config_dir
				.. " stash pop",
			vim.log.levels.WARN
		)
	end
end

-- Everything in the folder as a tree, through an index of its own: what is staged stays staged.
local function snapshot(head)
	local index = { index = vim.fn.tempname() }
	git({ "read-tree", head }, index)
	git({ "add", "-A" }, index)
	local tree = git({ "write-tree" }, index)
	vim.fn.delete(index.index)
	return tree
end

local function question(branch, published, files, commits, remark)
	local text = { "Send this to GitHub? Everybody can read it there." }
	if remark then
		table.insert(text, 1, remark)
	end
	local function add(title, values)
		if #values > 0 then
			vim.list_extend(text, { "", title })
			for _, value in ipairs(values) do
				table.insert(text, "  " .. value)
			end
		end
	end
	add("New branch:", published and {} or { branch })
	add("Files (A new, M changed, D deleted):", files)
	add("Commits:", commits)
	-- Esc and Enter keep everything here.
	return vim.fn.confirm(table.concat(text, "\n"), "&Send\n&Keep here", 2) == 1
end

local function update()
	local branch = git({ "branch", "--show-current" })
	if branch == "" then
		error("Detached HEAD is not supported", 0)
	end
	git({ "fetch", "--prune", "origin" }, NETWORK)
	local remote = "refs/remotes/origin/" .. branch
	local published = try({ "rev-parse", "--quiet", "--verify", remote }) ~= nil
	if published and not try({ "merge-base", "--is-ancestor", remote, "HEAD" }) then
		pull(remote)
	end

	local remark
	while true do
		local head = git({ "rev-parse", "HEAD" })
		local tree = snapshot(head)
		local files = lines(git({ "diff", "--name-status", "--no-renames", head, tree }))
		local commits = lines(
			git(
				published and { "log", "--oneline", remote .. ".." .. head }
					or { "log", "--oneline", head, "--not", "--remotes=origin" }
			)
		)
		if published and #files + #commits == 0 then
			return notify("Up to date with GitHub, nothing to send. Restart Neovim to load changes.")
		end
		if not question(branch, published, files, commits, remark) then
			return notify("Up to date with GitHub. Nothing was sent; your changes stay on this computer.")
		end

		if git({ "rev-parse", "HEAD" }) == head then
			local commit = head
			if #files > 0 then
				local message = ("chore(nvim): sync from %s at %s"):format(
					vim.uv.os_gethostname(),
					os.date("%Y-%m-%d %H:%M:%S")
				)
				commit = git({ "commit-tree", tree, "-p", head, "-m", message })
			end
			git({ "push", "origin", commit .. ":refs/heads/" .. branch }, NETWORK)
			if commit ~= head then
				-- The files are already as they were sent; only the branch and what is staged follow.
				git({ "update-ref", "-m", "NvimUpdate", "refs/heads/" .. branch, commit, head })
				git({ "reset", "--quiet" })
			end
			if not published then
				git({ "branch", "--quiet", "--set-upstream-to=origin/" .. branch })
			end
			return notify("Sent to GitHub: " .. commit:sub(1, 7) .. ". Restart Neovim to load changes.")
		end
		remark = "A commit was added while this question was open."
	end
end

function M.update()
	if running then
		return notify("An update is already running.", vim.log.levels.WARN)
	end
	running = true
	notify("Asking GitHub for the newest config…")
	coroutine.wrap(function()
		local ok, err = pcall(update)
		running = false
		if not ok then
			notify(err, vim.log.levels.ERROR)
		end
	end)()
end

return M
