local map = vim.keymap.set

-- General
-- "x", not "v": that one also covers the placeholders of a snippet, where Space is typed text.
map({ "n", "x" }, "<leader>w", "<cmd>w<CR>", { desc = "Save Buffer" })
map({ "n", "x" }, "<leader>y", '"+y', { desc = "Yank to System Clipboard" })
map({ "i", "x", "n" }, "<C-s>", "<cmd>w<cr><esc>", { desc = "Save File" })
map("n", "<leader>bb", "<cmd>edit #<cr>", { desc = "Switch to Other Buffer" })
map("n", "<leader>fn", "<cmd>enew<cr>", { desc = "New File" })
map("n", "<leader>qq", "<cmd>qa<cr>", { desc = "Quit All" })
-- Neovim clears its extra cursors (Q) with <C-l>, which moves between splits here.
map("n", "<Esc>", function()
	vim.cmd.nohlsearch()
	vim.api.nvim_buf_clear_namespace(0, vim.api.nvim_create_namespace("nvim.multicursor"), 0, -1)
end, { desc = "Clear Search Highlight and Cursors" })

map({ "n", "x" }, "<leader>a", function() require("config.agent-send").send() end, { desc = "Send Lines to Agent" })

-- What changed, e.g. after an agent edited the file: against git in place, or the buffer
-- beside the file as it is on disk now.
map("n", "<leader>go", function()
	local diff = require("mini.diff")
	local data = diff.get_buf_data(0)
	if not data or not data.ref_text then
		vim.notify("No git version of this buffer to compare with")
		return
	end
	diff.toggle_overlay(0)
end, { desc = "Diff Overlay" })

local function compare_with_disk()
	-- Pressed again, from either side, it closes the comparison. One left in another tab
	-- is closed and opened here instead.
	local open = vim.b.disk_copy or (vim.b.is_disk_copy and vim.api.nvim_get_current_buf())
	if open and vim.api.nvim_buf_is_valid(open) then
		local here = vim.iter(vim.fn.win_findbuf(open))
			:any(function(w) return vim.api.nvim_win_get_tabpage(w) == vim.api.nvim_get_current_tabpage() end)
		vim.api.nvim_buf_delete(open, { force = true })
		if here then
			return
		end
	elseif vim.wo.diff then
		vim.notify("This window is already in a diff")
		return
	end
	local buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
	local name, filetype = vim.api.nvim_buf_get_name(buf), vim.bo.filetype
	if vim.bo.buftype ~= "" or vim.fn.filereadable(name) == 0 then
		vim.notify("This buffer has no file on disk to compare with")
		return
	end

	vim.cmd("vertical new")
	local copy = vim.api.nvim_get_current_buf()
	vim.bo.buftype, vim.bo.bufhidden, vim.bo.buflisted, vim.bo.swapfile = "nofile", "wipe", false, false
	vim.cmd("silent keepalt 0read ++edit " .. vim.fn.fnameescape(name))
	vim.cmd("silent $delete _")
	vim.api.nvim_buf_set_name(copy, "disk://" .. name)
	vim.bo.syntax = filetype
	-- Only where the file itself has it: long-line and big files must not get it back.
	if vim.treesitter.highlighter.active[buf] then
		pcall(vim.treesitter.start, copy, vim.treesitter.language.get_lang(filetype))
	end
	vim.bo.modifiable, vim.bo.modified = false, false
	vim.b.is_disk_copy = true
	vim.keymap.set("n", "q", "<cmd>close<cr>", { buf = copy, desc = "Close comparison" })
	vim.cmd.diffthis()
	vim.api.nvim_set_current_win(win)
	vim.cmd.diffthis()
	vim.b[buf].disk_copy = copy
	local tab = vim.api.nvim_get_current_tabpage()

	-- Closing either side ends the diff and leaves no scratch window behind.
	local closed = vim.api.nvim_create_autocmd("WinClosed", {
		pattern = tostring(win),
		once = true,
		callback = vim.schedule_wrap(function()
			if vim.api.nvim_buf_is_valid(copy) then
				vim.api.nvim_buf_delete(copy, { force = true })
			end
		end),
	})
	vim.api.nvim_create_autocmd("BufWipeout", {
		buf = copy,
		once = true,
		callback = vim.schedule_wrap(function()
			pcall(vim.api.nvim_del_autocmd, closed)
			-- With the file's window closed, the copy's window stays and shows the file
			-- again, with the diff options it had there.
			local windows = vim.api.nvim_win_is_valid(win) and { win }
				-- This tab only: another tab may hold its own diff of the file.
				or vim.tbl_filter(
					function(w) return vim.api.nvim_win_get_tabpage(w) == tab end,
					vim.fn.win_findbuf(buf)
				)
			for _, window in ipairs(windows) do
				vim.api.nvim_win_call(window, vim.cmd.diffoff)
			end
			if vim.api.nvim_buf_is_valid(buf) and vim.b[buf].disk_copy == copy then
				vim.b[buf].disk_copy = nil
			end
		end),
	})
end
map("n", "<leader>gO", compare_with_disk, { desc = "Compare with File on Disk" })

-- When a prose line is visually wrapped, j/k follow what is on screen. Counts
-- still use real lines, so 5j keeps standard Vim semantics.
map({ "n", "x" }, "j", "v:count == 0 ? 'gj' : 'j'", { expr = true, silent = true, desc = "Down" })
map({ "n", "x" }, "k", "v:count == 0 ? 'gk' : 'k'", { expr = true, silent = true, desc = "Up" })

-- Keep a visual selection after changing indentation.
map("x", "<", "<gv", { desc = "Indent Left" })
map("x", ">", ">gv", { desc = "Indent Right" })

-- Create useful undo boundaries while typing prose, code and SQL.
map("i", ",", ",<C-g>u")
map("i", ".", ".<C-g>u")
map("i", ";", ";<C-g>u")

-- Terminal mode split navigation (Snacks.terminal). A floating terminal (lazygit) is
-- not a split: it gets the Ctrl key itself. Not an expr mapping, which cannot move windows.
local function term_move(key, move)
	return function()
		if vim.api.nvim_win_get_config(0).relative ~= "" then
			-- "i": before anything already typed, such as an Enter.
			vim.api.nvim_feedkeys(vim.keycode(key), "ni", false)
		else
			require("smart-splits")[move]()
		end
	end
end
map("t", "<C-h>", term_move("<C-h>", "move_cursor_left"), { desc = "Move to left split" })
map("t", "<C-j>", term_move("<C-j>", "move_cursor_down"), { desc = "Move to down split" })
map("t", "<C-k>", term_move("<C-k>", "move_cursor_up"), { desc = "Move to up split" })
map("t", "<C-l>", term_move("<C-l>", "move_cursor_right"), { desc = "Move to right split" })
