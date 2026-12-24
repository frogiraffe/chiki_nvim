local TRANSIENT_FILETYPES = {
	aerial = true,
	dbui = true,
	dbout = true,
	qf = true,
	snacks_dashboard = true,
	snacks_explorer = true,
	snacks_picker_list = true,
	snacks_terminal = true,
	trouble = true,
}

return {
	{
		"olimorris/persisted.nvim",
		event = "BufReadPre",
		keys = {
			{ "<leader>qs", function() require("persisted").load() end, desc = "Restore Session" },
			{ "<leader>qS", function() require("persisted").select() end, desc = "Select Session" },
		},
		opts = {
			-- A plain "~" matches as a prefix and turned saving off for everything under home.
			ignored_dirs = { { "~", exact = true }, "/tmp" },
			should_save = function()
				for _, buf in ipairs(vim.api.nvim_list_bufs()) do
					if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buflisted and vim.bo[buf].buftype == "" then
						if vim.api.nvim_buf_get_name(buf) ~= "" and not TRANSIENT_FILETYPES[vim.bo[buf].filetype] then
							return true
						end
					end
				end
				return false
			end,
		},
		init = function()
			-- Close transient sidebars before writing a session so they aren't serialized.
			-- A <leader>gO comparison is left alone (restarting its diff closes opened folds), so
			-- its diff options are taken out of the written file instead: the copy is not restored,
			-- and the file's window would come back alone in diff mode.
			local clean = vim.api.nvim_create_augroup("chiki_persisted_clean", { clear = true })
			-- A highlight link no window uses; mksession writes it, which finds the window's part.
			local marker = "ChikiCompared:Normal"
			local marked = {}
			vim.api.nvim_create_autocmd("User", {
				pattern = "PersistedSavePre",
				group = clean,
				callback = function()
					marked = {}
					for _, win in ipairs(vim.api.nvim_list_wins()) do
						if vim.api.nvim_win_is_valid(win) then
							local buf = vim.api.nvim_win_get_buf(win)
							local copy = vim.b[buf].disk_copy
							if TRANSIENT_FILETYPES[vim.bo[buf].filetype] then
								pcall(vim.api.nvim_win_close, win, true)
							elseif copy and vim.api.nvim_buf_is_valid(copy) and vim.wo[win].diff then
								local old = vim.wo[win].winhighlight
								marked[win] = old
								vim.wo[win][0].winhighlight = old == "" and marker or old .. "," .. marker
							end
						end
					end
				end,
			})
			vim.api.nvim_create_autocmd("User", {
				pattern = "PersistedSavePost",
				group = clean,
				callback = function()
					if not next(marked) then
						return
					end
					for win, old in pairs(marked) do
						if vim.api.nvim_win_is_valid(win) then
							vim.wo[win][0].winhighlight = old
						end
					end
					-- Each window's part starts at arglocal/argglobal. Without these lines the
					-- window gets on load what any window of that file gets.
					local lines, parts = vim.fn.readfile(vim.v.this_session), { {} }
					for _, line in ipairs(lines) do
						if line == "argglobal" or line:match("^arglocal") then
							parts[#parts + 1] = {}
						end
						table.insert(parts[#parts], line)
					end
					local diff_options = {}
					for _, name in ipairs({ "diff", "scrollbind", "cursorbind", "wrap", "foldenable" }) do
						diff_options[name], diff_options["no" .. name] = true, true
					end
					for _, name in ipairs({ "foldmethod", "foldlevel", "foldcolumn" }) do
						diff_options[name] = true
					end
					local kept = {}
					for _, part in ipairs(parts) do
						local compared = table.concat(part, "\n"):find(marker, 1, true) ~= nil
						for _, line in ipairs(part) do
							if not (compared and diff_options[line:match("^setlocal (%a+)")]) then
								kept[#kept + 1] = (line:gsub(",?" .. marker, ""))
							end
						end
					end
					vim.fn.writefile(kept, vim.v.this_session)
				end,
			})

			-- Picking another session saves this one first and takes its saved files out of the
			-- buffer list, so they do not join the other folder's session. Done after the choice,
			-- right before the file is read (LoadPre): picking this folder's own session must not
			-- overwrite what is being restored.
			local switch = vim.api.nvim_create_augroup("chiki_persisted_switch", { clear = true })
			local left
			vim.api.nvim_create_autocmd("User", {
				pattern = "PersistedSelectPre",
				group = switch,
				callback = function()
					left = { dir = vim.fn.getcwd(), session = require("persisted").current() }
					-- Read now: loading the picked session may switch saving on.
					left.saving = vim.g.persisting
				end,
			})
			vim.api.nvim_create_autocmd("User", {
				pattern = "PersistedLoadPre",
				group = switch,
				callback = function()
					local from = left
					left = nil
					if not from or vim.g.persisted_loaded_session == from.session then
						return
					end
					-- Saving is off before and after (nvim started on a file): the open files
					-- are saved nowhere and cannot mix into a session, so leave them.
					if not from.saving and not vim.g.persisting then
						return
					end
					if from.saving then
						-- The session file records the folder it is written from.
						local picked = vim.fn.chdir(from.dir)
						require("persisted").save({ auto = true, session = from.session })
						vim.fn.chdir(picked)
					end
					for _, buf in ipairs(vim.api.nvim_list_bufs()) do
						if vim.bo[buf].buflisted and vim.bo[buf].buftype == "" and not vim.bo[buf].modified then
							pcall(vim.api.nvim_buf_delete, buf, {})
						end
					end
				end,
			})

			-- tmux-resurrect restarts a pane's Neovim as plain `nvim`; started within two minutes
			-- of a restore (@restored-at, set by ~/.config/tmux/tmux.conf), it opens the folder's
			-- session instead of an empty editor. Async so startup never blocks on tmux IPC.
			vim.api.nvim_create_autocmd("VimEnter", {
				once = true,
				callback = function()
					if vim.fn.argc() ~= 0 or not vim.env.TMUX then
						return
					end
					vim.system({ "tmux", "show", "-gqv", "@restored-at" }, { text = true }, function(out)
						local at = tonumber(vim.trim(out.stdout or ""))
						local age = at and os.time() - at
						-- age < 0 means a stale stamp from a wrong boot-time clock: ignore it.
						if age and age >= 0 and age < 120 then
							vim.schedule(function() require("persisted").load() end)
						end
					end)
				end,
			})

			-- persisted saves on exit only; a crash or reboot skips that, so also save
			-- periodically on write/focus-loss (off BufEnter so buffer switches never stall).
			local last = 0
			vim.api.nvim_create_autocmd({ "BufWritePost", "FocusLost" }, {
				group = vim.api.nvim_create_augroup("chiki_persisted_autosave", { clear = true }),
				callback = function()
					if not vim.g.persisting or vim.g.SessionLoad then
						return
					end
					local now = vim.uv.now()
					if now - last < 30000 then
						return
					end
					last = now
					vim.schedule(function()
						if vim.g.persisting and not vim.g.SessionLoad then
							require("persisted").save({ auto = true })
						end
					end)
				end,
			})
		end,
	},
}
