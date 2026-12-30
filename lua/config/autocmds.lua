local function augroup(name) return vim.api.nvim_create_augroup("chiki_" .. name, { clear = true }) end

-- Reload files changed by another process after returning to Neovim.
vim.api.nvim_create_autocmd({ "FocusGained", "TermClose", "TermLeave" }, {
	desc = "Check for externally changed files",
	group = augroup("checktime"),
	callback = function()
		if vim.o.buftype ~= "nofile" then
			vim.cmd("checktime")
		end
	end,
})

-- An agent in the next pane edits the file you are looking at: Neovim gets no focus event for that.
-- Only while nothing is being typed, selected or recorded, so the text never moves under your hands.
-- A buffer with unsaved changes is left alone: its question must not pop up under a key press.
local function reload_when_idle()
	if vim.api.nvim_get_mode().mode ~= "n" or vim.fn.reg_recording() ~= "" or vim.fn.getcmdwintype() ~= "" then
		return
	end
	for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		local buf = vim.api.nvim_win_get_buf(win)
		if vim.bo[buf].buftype == "" and not vim.bo[buf].modified and vim.api.nvim_buf_get_name(buf) ~= "" then
			vim.cmd("silent! checktime " .. buf)
		end
	end
end
-- The old timer goes when this file is loaded again.
if _G.chiki_reload_timer then
	_G.chiki_reload_timer:stop()
end
_G.chiki_reload_timer = assert(vim.uv.new_timer())
_G.chiki_reload_timer:start(1000, 1000, vim.schedule_wrap(reload_when_idle))

-- Keep splits balanced when the terminal or tmux pane changes size.
vim.api.nvim_create_autocmd("VimResized", {
	desc = "Equalize splits after a resize",
	group = augroup("resize_splits"),
	callback = function()
		local tab = vim.fn.tabpagenr()
		vim.cmd("tabdo wincmd =")
		vim.cmd("tabnext " .. tab)
	end,
})

vim.api.nvim_create_autocmd("TextYankPost", {
	desc = "Highlight yanked text",
	group = augroup("highlight_yank"),
	-- hl_op replaces on_yank from Neovim 0.13
	callback = function() (vim.hl.hl_op or vim.hl.on_yank)() end,
})

-- Reopen files where they were last edited.
vim.api.nvim_create_autocmd("BufReadPost", {
	desc = "Restore last cursor position",
	group = augroup("last_location"),
	callback = function(event)
		local buf = event.buf
		if vim.bo[buf].filetype == "gitcommit" or vim.b[buf].chiki_last_location then
			return
		end
		vim.b[buf].chiki_last_location = true

		local mark = vim.api.nvim_buf_get_mark(buf, '"')
		local line_count = vim.api.nvim_buf_line_count(buf)
		if mark[1] > 0 and mark[1] <= line_count then
			pcall(vim.api.nvim_win_set_cursor, 0, mark)
		end
	end,
})

-- Temporary/result windows should behave like transient UI, not real files.
vim.api.nvim_create_autocmd("FileType", {
	desc = "Close transient buffers with q",
	group = augroup("close_with_q"),
	pattern = {
		"checkhealth",
		"dbout",
		"help",
		"notify",
		"qf",
		"startuptime",
	},
	callback = function(event)
		vim.bo[event.buf].buflisted = false
		vim.schedule(function()
			if not vim.api.nvim_buf_is_valid(event.buf) then
				return
			end
			vim.keymap.set("n", "q", function()
				vim.cmd("close")
				pcall(vim.api.nvim_buf_delete, event.buf, { force = true })
			end, { buf = event.buf, silent = true, desc = "Quit buffer" })
		end)
	end,
})

-- Code stays unwrapped globally; prose gets comfortable reading defaults.
vim.api.nvim_create_autocmd("FileType", {
	desc = "Wrap prose",
	group = augroup("prose"),
	pattern = { "markdown", "text", "gitcommit" },
	callback = function()
		vim.opt_local.wrap = true
		vim.opt_local.linebreak = true
	end,
})

-- JSON should show literal quote characters even though conceal is useful for
-- Markdown and rendered documentation.
vim.api.nvim_create_autocmd("FileType", {
	desc = "Disable conceal in JSON",
	group = augroup("json_conceal"),
	pattern = { "json", "jsonc", "json5" },
	callback = function() vim.opt_local.conceallevel = 0 end,
})

-- Saving nested/path/to/file.lua should work even when the parent folders do
-- not exist yet.
vim.api.nvim_create_autocmd("BufWritePre", {
	desc = "Create parent directories before saving",
	group = augroup("auto_create_dir"),
	callback = function(event)
		if event.match:match("^%w%w+:[\\/][\\/]") then
			return
		end
		local file = vim.uv.fs_realpath(event.match) or event.match
		vim.fn.mkdir(vim.fn.fnamemodify(file, ":p:h"), "p")
	end,
})

-- Neovim reads .profile.tmpl or .envrc.tmpl as shell; a template is a template. Beating
-- that also outranks Snacks.bigfile, so a file over its limits is left to it.
local function template(path, buf)
	-- Only the file being opened has a size and lines to judge; a bare name has not.
	if buf and path == vim.fs.normalize(vim.api.nvim_buf_get_name(buf)) then
		local limits = { size = 1.5 * 1024 * 1024, line_length = 1000 } -- Snacks' defaults
		if Snacks then
			limits = Snacks.config.get("bigfile", limits)
		end
		local size, lines = vim.fn.getfsize(path), vim.api.nvim_buf_line_count(buf)
		if size > limits.size or (size - lines) / lines > limits.line_length then
			return
		end
	end
	return "template"
end
vim.filetype.add({ pattern = { [".*%.tmpl"] = { template, { priority = 100 } } } })

-- chezmoi and other templates keep the filetype "template", so no language server or
-- formatter touches them; only the colours follow the name without .tmpl.
vim.api.nvim_create_autocmd({ "BufReadPost", "BufNewFile" }, {
	desc = "Highlight templates as the file they produce",
	group = augroup("template_syntax"),
	pattern = "*.tmpl",
	-- Scheduled: during the read, shell detection gives up because a filetype was
	-- already set, and the "template" filetype sets its own syntax first.
	callback = vim.schedule_wrap(function(event)
		if not vim.api.nvim_buf_is_valid(event.buf) or vim.bo[event.buf].filetype == "bigfile" then
			return
		end
		local filetype = vim.filetype.match({ filename = (event.match:gsub("%.tmpl$", "")), buf = event.buf })
		if filetype then
			vim.bo[event.buf].syntax = filetype
		end
	end),
})

-- Undo history on disk keeps every old text of a file, so a key removed from an
-- .env file would stay readable there. Undo still works while the file is open.
vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile", "BufFilePost" }, {
	desc = "Keep no undo file for env files",
	group = augroup("env_no_undofile"),
	pattern = { ".env", ".env.*", "*.env" },
	callback = function() vim.opt_local.undofile = false end,
})
