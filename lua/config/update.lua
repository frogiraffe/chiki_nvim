local M = {}

local config_dir = vim.fn.stdpath("config")
local uv = vim.uv
local running = false

local function trim(value) return vim.trim(value or "") end

local function notify(message, level) vim.notify(message, level or vim.log.levels.INFO, { title = "NvimUpdate" }) end

-- Whatever goes wrong, a later :NvimUpdate must be able to run: git that cannot start or hangs comes
-- back as a failed result, and an error in a callback ends the update.
local function git(args, callback, env)
	local command = { "git", "-C", config_dir }
	vim.list_extend(command, args)

	local function answer(result)
		local ok, err = xpcall(callback, debug.traceback, result)
		if not ok then
			running = false
			notify("Update stopped by an error: " .. err, vim.log.levels.ERROR)
		end
	end

	local options =
		{ text = true, timeout = 120000, env = vim.tbl_extend("force", { GIT_TERMINAL_PROMPT = "0" }, env or {}) }
	local started, err = pcall(vim.system, command, options, function(result)
		vim.schedule(function()
			if result.code == 124 and trim(result.stderr) == "" then
				result.stderr = "git " .. args[1] .. " did not finish within two minutes"
			end
			answer(result)
		end)
	end)
	if not started then
		vim.schedule(function() answer({ code = -1, stdout = "", stderr = tostring(err) }) end)
	end
end

local function result_detail(result)
	local detail = trim(result.stderr)
	if detail == "" then
		detail = trim(result.stdout)
	end
	if detail == "" then
		detail = "git command failed"
	end
	return detail
end

local function failed(result, prefix)
	notify(prefix .. ": " .. result_detail(result), vim.log.levels.ERROR)
	running = false
end

local function parse_nul_list(output)
	local values = {}
	for _, value in ipairs(vim.split(output or "", "\0", { plain = true, trimempty = true })) do
		values[value] = true
	end
	return values
end

local function sorted_keys(values)
	local keys = {}
	for key in pairs(values) do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

local function intersection(left, right)
	local values = {}
	for key in pairs(left) do
		if right[key] then
			values[key] = true
		end
	end
	return values
end

local function collect_dirty_paths(callback)
	git({ "diff", "--name-only", "-z", "HEAD" }, function(tracked_result)
		if tracked_result.code ~= 0 then
			failed(tracked_result, "Could not inspect tracked config changes")
			return
		end

		git({ "ls-files", "--others", "--exclude-standard", "-z" }, function(untracked_result)
			if untracked_result.code ~= 0 then
				failed(untracked_result, "Could not inspect untracked config files")
				return
			end

			local paths = parse_nul_list(tracked_result.stdout)
			for path in pairs(parse_nul_list(untracked_result.stdout)) do
				paths[path] = true
			end
			callback(paths)
		end)
	end)
end

local function stash_local_changes(paths, callback)
	if next(paths) == nil then
		callback(nil)
		return
	end

	local hostname = (uv.os_gethostname and uv.os_gethostname()) or "unknown-host"
	local label = string.format("NvimUpdate safety stash from %s at %s", hostname, os.date("%Y-%m-%d %H:%M:%S"))

	git({ "stash", "push", "--include-untracked", "-m", label }, function(stash_result)
		if stash_result.code ~= 0 then
			failed(stash_result, "Could not create safety stash")
			return
		end

		git({ "rev-parse", "refs/stash" }, function(ref_result)
			if ref_result.code ~= 0 then
				notify(
					"Safety stash was created but its SHA could not be read. Your changes remain in git stash; inspect `git stash list` before continuing.",
					vim.log.levels.ERROR
				)
				running = false
				return
			end

			callback({
				ref = "stash@{0}",
				sha = trim(ref_result.stdout),
				label = label,
			})
		end)
	end)
end

local function drop_stash(stash, callback)
	if not stash then
		callback()
		return
	end

	-- Another program may have stashed something meanwhile: only our own entry goes.
	git({ "stash", "list", "--format=%H %gd" }, function(list_result)
		local ref = (list_result.stdout or ""):match(stash.sha .. " (stash@{%d+})")
		if list_result.code ~= 0 or not ref then
			notify("Config was restored; its safety stash was not found and stays: " .. stash.sha, vim.log.levels.WARN)
			callback()
			return
		end

		git({ "stash", "drop", ref }, function(drop_result)
			if drop_result.code ~= 0 then
				notify(
					"Config was restored, but the safety stash could not be dropped automatically: "
						.. result_detail(drop_result),
					vim.log.levels.WARN
				)
			end
			callback()
		end)
	end)
end

local function restore_stash(stash, callback)
	if not stash then
		callback(true)
		return
	end

	git({ "stash", "apply", "--index", stash.sha }, function(apply_result)
		if apply_result.code ~= 0 then
			notify(
				"Could not reapply the safety stash cleanly. Nothing in the stash was deleted. Resolve the working-tree conflict manually; stash copy: "
					.. stash.ref,
				vim.log.levels.ERROR
			)
			running = false
			callback(false)
			return
		end

		drop_stash(stash, function() callback(true) end)
	end)
end

local function fail_and_restore(stash, result, prefix)
	restore_stash(stash, function(restored)
		if restored then
			failed(result, prefix .. "; pre-update local changes were restored")
		end
	end)
end

local function commit_index(callback)
	local hostname = (uv.os_gethostname and uv.os_gethostname()) or "unknown-host"
	local message = string.format("chore(nvim): sync from %s at %s", hostname, os.date("%Y-%m-%d %H:%M:%S"))

	git({ "commit", "-m", message }, function(commit_result)
		if commit_result.code ~= 0 then
			failed(commit_result, "Could not commit local config changes")
			return
		end
		callback()
	end)
end

-- Everything in the folder as one tree id, through an index of its own (or through the real one).
local function write_tree(index, callback)
	local env = index and { GIT_INDEX_FILE = index } or nil
	git({ "add", "-A" }, function(add_result)
		if add_result.code ~= 0 then
			failed(add_result, "Could not read local config changes")
			return
		end
		git({ "write-tree" }, function(tree_result)
			if tree_result.code ~= 0 then
				failed(tree_result, "Could not read local config changes")
				return
			end
			callback(trim(tree_result.stdout))
		end, env)
	end, env)
end

local function push_branch(branch, callback)
	git({ "push", "-u", "origin", branch }, function(push_result)
		if push_result.code ~= 0 then
			failed(push_result, "Could not push config; rerun :NvimUpdate after checking Git status")
			return
		end
		callback()
	end)
end

local function finish(branch, message)
	push_branch(branch, function()
		git({ "rev-parse", "--short", "HEAD" }, function(short_result)
			local revision = short_result.code == 0 and trim(short_result.stdout) or "updated"
			notify((message or "Config synced") .. " at " .. revision .. ". Restart Neovim to load config changes.")
			running = false
		end)
	end)
end

local function nonempty_lines(result) return vim.split(vim.trim(result.stdout or ""), "\n", { trimempty = true }) end

local ask_and_send

-- Commits exactly what the question showed. A file that changed or appeared while it was open leads to
-- a new question.
local function send_shown(branch, message, shown_tree, has_files)
	if not has_files then
		finish(branch, message)
		return
	end
	write_tree(nil, function(tree)
		if tree == shown_tree then
			commit_index(function() finish(branch, message) end)
			return
		end
		git({ "reset", "--quiet" }, function(reset_result)
			if reset_result.code ~= 0 then
				failed(reset_result, "Files changed during the question and could not be unstaged")
				return
			end
			ask_and_send(branch, message, "Something changed while this question was open.")
		end)
	end)
end

-- The repository is public: what would leave this computer is shown first, and only a clear yes
-- sends it. Without one the changes stay here as they are, uncommitted.
function ask_and_send(branch, message, remark)
	local index = vim.fn.tempname()
	write_tree(index, function(tree)
		vim.fn.delete(index)
		git({ "diff", "--name-status", "--no-renames", "HEAD", tree }, function(files_result)
			if files_result.code ~= 0 then
				failed(files_result, "Could not inspect config changes")
				return
			end

			git({ "rev-parse", "--quiet", "--verify", "refs/remotes/origin/" .. branch }, function(remote_result)
				local published = remote_result.code == 0
				local range = published and { "origin/" .. branch .. "..HEAD" }
					or { "HEAD", "--not", "--remotes=origin" }
				git(vim.list_extend({ "log", "--oneline" }, range), function(log_result)
					if log_result.code ~= 0 then
						failed(log_result, "Could not list unsent commits")
						return
					end

					local files, commits = nonempty_lines(files_result), nonempty_lines(log_result)
					if published and #files + #commits == 0 then
						notify(
							(message or "Config synced") .. ". Nothing to send. Restart Neovim to load config changes."
						)
						running = false
						return
					end

					local lines = { "Send this to GitHub? Everybody can read it there." }
					if remark then
						table.insert(lines, 1, remark)
					end
					local function add(title, values)
						if #values > 0 then
							vim.list_extend(lines, { "", title })
							for _, value in ipairs(values) do
								table.insert(lines, "  " .. value)
							end
						end
					end
					add("New branch:", published and {} or { branch })
					add("Files (A new, M changed, D deleted):", files)
					add("Commits:", commits)

					-- Esc and Enter keep everything here.
					if vim.fn.confirm(table.concat(lines, "\n"), "&Send\n&Keep here", 2) ~= 1 then
						notify("Config updated from GitHub. Nothing was sent; your changes stay on this computer.")
						running = false
						return
					end

					send_shown(branch, message, tree, #files > 0)
				end)
			end)
		end)
	end)
end

local function finish_with_local_changes(branch, stash, message)
	restore_stash(stash, function(restored)
		if restored then
			ask_and_send(branch, message)
		end
	end)
end

local function recover_after_failed_rebase(stash)
	git({ "rebase", "--abort" }, function(abort_result)
		if abort_result.code ~= 0 then
			failed(abort_result, "Rebase failed and could not be aborted automatically")
			return
		end

		restore_stash(stash, function(restored)
			if restored then
				notify(
					"Remote and committed local history conflict. Rebase was aborted and your pre-update working-tree changes were restored. Resolve the Git history conflict manually, then rerun :NvimUpdate.",
					vim.log.levels.ERROR
				)
				running = false
			end
		end)
	end)
end

local function remote_changed_paths(base_sha, remote_ref, stash, callback)
	git({ "diff", "--name-only", "-z", base_sha .. "..." .. remote_ref }, function(diff_result)
		if diff_result.code ~= 0 then
			fail_and_restore(stash, diff_result, "Could not compare remote changes with the local base")
			return
		end
		callback(parse_nul_list(diff_result.stdout))
	end)
end

local function sync_clean_history(branch, local_sha, remote_ref, stash, dirty_paths, remote_paths)
	git({ "rev-parse", remote_ref }, function(remote_result)
		if remote_result.code ~= 0 then
			fail_and_restore(stash, remote_result, "Could not read remote revision")
			return
		end

		local remote_sha = trim(remote_result.stdout)
		local overlap = intersection(dirty_paths, remote_paths)

		local function after_history_sync()
			if next(overlap) ~= nil and stash then
				ask_and_send(branch, "Git history synced; all uncommitted local edits kept in " .. stash.ref)
				notify(
					"Remote changed the same path(s) as your uncommitted edits: "
						.. table.concat(sorted_keys(overlap), ", ")
						.. ". None of your uncommitted edits were reapplied; all of them are in "
						.. stash.ref
						.. ": "
						.. table.concat(sorted_keys(dirty_paths), ", ")
						.. ". Restore them with git stash apply.",
					vim.log.levels.WARN
				)
				return
			end

			finish_with_local_changes(branch, stash, "Config synced")
		end

		if local_sha == remote_sha then
			after_history_sync()
			return
		end

		git({ "merge-base", local_sha, remote_ref }, function(base_result)
			if base_result.code ~= 0 then
				fail_and_restore(stash, base_result, "Could not compare local and remote history")
				return
			end

			local merge_base = trim(base_result.stdout)

			if merge_base == local_sha then
				git({ "merge", "--ff-only", remote_ref }, function(merge_result)
					if merge_result.code ~= 0 then
						fail_and_restore(stash, merge_result, "Could not fast-forward config")
						return
					end
					after_history_sync()
				end)
			elseif merge_base == remote_sha then
				-- Local committed history is strictly newer than the remote.
				after_history_sync()
			else
				git({ "rebase", remote_ref }, function(rebase_result)
					if rebase_result.code ~= 0 then
						recover_after_failed_rebase(stash)
						return
					end
					after_history_sync()
				end)
			end
		end)
	end)
end

local function sync_branch(branch, local_sha, stash, dirty_paths)
	local remote_ref = "origin/" .. branch

	git({ "rev-parse", "--verify", remote_ref }, function(remote_check)
		if remote_check.code ~= 0 then
			finish_with_local_changes(branch, stash, "Config published")
			return
		end

		remote_changed_paths(
			local_sha,
			remote_ref,
			stash,
			function(remote_paths) sync_clean_history(branch, local_sha, remote_ref, stash, dirty_paths, remote_paths) end
		)
	end)
end

function M.update()
	if running then
		notify("A config sync is already running.", vim.log.levels.WARN)
		return
	end

	running = true
	notify("Syncing Neovim config with GitHub…")

	git({ "rev-parse", "--is-inside-work-tree" }, function(repo_result)
		if repo_result.code ~= 0 or trim(repo_result.stdout) ~= "true" then
			failed(repo_result, config_dir .. " is not a Git worktree")
			return
		end

		git({ "branch", "--show-current" }, function(branch_result)
			local branch = trim(branch_result.stdout)
			if branch_result.code ~= 0 or branch == "" then
				failed(branch_result, "Detached HEAD is not supported")
				return
			end

			git({ "rev-parse", "HEAD" }, function(head_result)
				if head_result.code ~= 0 then
					failed(head_result, "Could not read local revision")
					return
				end

				local local_sha = trim(head_result.stdout)

				collect_dirty_paths(function(dirty_paths)
					stash_local_changes(dirty_paths, function(stash)
						git({ "fetch", "--prune", "origin" }, function(fetch_result)
							if fetch_result.code ~= 0 then
								fail_and_restore(stash, fetch_result, "Could not fetch GitHub")
								return
							end

							sync_branch(branch, local_sha, stash, dirty_paths)
						end)
					end)
				end)
			end)
		end)
	end)
end

return M
