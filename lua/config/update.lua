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

-- A half-staged file cannot be carried over a pull or a send unchanged, so that is the user's to finish.
local function refuse_staged()
	if not try({ "diff", "--cached", "--quiet" }) then
		error("Something is staged in " .. config_dir .. ". Commit or unstage it, then run :NvimUpdate again.", 0)
	end
end

-- Local commits go on top of GitHub's. Uncommitted changes are set aside by git itself, which puts them
-- back afterwards, also when it has to give up.
local function pull(remote)
	-- Git would write over an ignored file of the same name without a word.
	local new = git({ "diff", "--name-only", "--no-renames", "--diff-filter=A", "-z", "HEAD..." .. remote })
	for _, name in ipairs(vim.split(new, "\0", { trimempty = true })) do
		if vim.uv.fs_lstat(config_dir .. "/" .. name) and not try({ "ls-files", "--error-unmatch", "--", name }) then
			error("GitHub has a new file where one of yours lies; move yours away first: " .. name, 0)
		end
	end

	local stashed = { "rev-parse", "--quiet", "--verify", "refs/stash" }
	local before = try(stashed)
	local out, why = try({ "rebase", "--autostash", remote })
	if not out then
		try({ "rebase", "--abort" })
		error(
			("GitHub's changes do not fit onto the ones here; nothing was changed. By hand: git -C %s rebase %s\n%s"):format(
				config_dir,
				remote,
				why
			),
			0
		)
	end
	-- Edits that did not fit back are whole in a new stash entry; its wording differs between versions of
	-- git. The conflict marks they left would break the next start.
	if try(stashed) ~= before and git({ "stash", "list", "-1", "--format=%gs" }) == "autostash" then
		git({ "reset", "--hard", "--quiet" })
		error(
			("Updated, but GitHub changed the same lines as your uncommitted edits. Yours are kept: git -C %s stash pop"):format(
				config_dir
			),
			0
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

-- Every name as it is: a space at its end or a control character must be seen in the question.
local function changes(head, tree)
	local fields =
		vim.split(git({ "diff", "--name-status", "--no-renames", "-z", head, tree }), "\0", { trimempty = true })
	local shown = {}
	for i = 1, #fields - 1, 2 do
		local name = vim.fn.strtrans(fields[i + 1])
		if name:find("^%s") or name:find("%s$") then
			name = '"' .. name .. '"'
		end
		table.insert(shown, fields[i] .. "\t" .. name)
	end
	return shown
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

-- Are the installed plugins other versions than lazy-lock.json names? Asked at every end, also a
-- failed one: the versions may have come with an earlier run.
local function plugins_differ()
	local read, lock = pcall(
		function() return vim.json.decode(table.concat(vim.fn.readfile(config_dir .. "/lazy-lock.json"), "\n")) end
	)
	for name, pin in pairs(read and lock or {}) do
		local dir = vim.fn.stdpath("data") .. "/lazy/" .. name
		if not vim.uv.fs_stat(dir) then
			return true
		end
		local commit = try({ "-C", dir, "rev-parse", "HEAD" })
		if commit and commit ~= pin.commit then
			return true
		end
	end
	return false
end

-- Returns what to tell in the end, and its level when it is a warning.
local function update()
	local branch = git({ "branch", "--show-current" })
	if branch == "" then
		error("Detached HEAD is not supported", 0)
	end
	refuse_staged()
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
		local files = changes(head, tree)
		local commits = lines(
			git(
				published and { "log", "--oneline", remote .. ".." .. head }
					or { "log", "--oneline", head, "--not", "--remotes=origin" }
			)
		)
		if published and #files + #commits == 0 then
			return "Up to date with GitHub, nothing to send."
		end
		if not question(branch, published, files, commits, remark) then
			return "Up to date with GitHub. Nothing was sent; your changes stay on this computer."
		end

		refuse_staged()
		if git({ "rev-parse", "HEAD" }) == head then
			local commit = head
			if #files > 0 then
				local message = ("chore(nvim): sync from %s at %s"):format(
					vim.uv.os_gethostname(),
					os.date("%Y-%m-%d %H:%M:%S")
				)
				commit = git({ "commit-tree", tree, "-p", head, "-m", message })
			end
			git({ "push", "--no-follow-tags", "origin", commit .. ":refs/heads/" .. branch }, NETWORK)
			if commit ~= head then
				-- The files are already as they were sent; only the branch and what is staged follow.
				if not try({ "update-ref", "-m", "NvimUpdate", "refs/heads/" .. branch, commit, head }) then
					return "Sent to GitHub: "
						.. commit:sub(1, 7)
						.. ", but a commit was added here meanwhile. Run :NvimUpdate once more to join the two.",
						vim.log.levels.WARN
				end
				git({ "reset", "--quiet" })
			end
			if not published then
				git({ "branch", "--quiet", "--set-upstream-to=origin/" .. branch })
			end
			return "Sent to GitHub: " .. commit:sub(1, 7) .. "."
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
		local ok, message, level = pcall(update)
		if plugins_differ() then
			-- In this order: a restart that installs a new plugin writes the old versions of the
			-- others back into lazy-lock.json.
			message = message .. "\nPlugin versions differ from lazy-lock.json: run :Lazy restore, then restart Neovim."
		elseif ok then
			message = message .. " Restart Neovim to load changes."
		end
		running = false
		notify(message, ok and level or not ok and vim.log.levels.ERROR or nil)
	end)()
end

return M
