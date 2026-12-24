local map = vim.keymap.set

-- General
map({ "n", "v" }, "<leader>w", "<cmd>w<CR>", { desc = "Save Buffer" })
map({ "n", "v" }, "<leader>y", '"+y', { desc = "Yank to System Clipboard" })
map({ "i", "x", "n" }, "<C-s>", "<cmd>w<cr><esc>", { desc = "Save File" })
map("n", "<leader>bb", "<cmd>edit #<cr>", { desc = "Switch to Other Buffer" })
map("n", "<leader>fn", "<cmd>enew<cr>", { desc = "New File" })
map("n", "<leader>qq", "<cmd>qa<cr>", { desc = "Quit All" })
map("n", "<Esc>", "<cmd>nohlsearch<cr>", { desc = "Clear Search Highlight" })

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
			vim.api.nvim_feedkeys(vim.keycode(key), "n", false)
		else
			require("smart-splits")[move]()
		end
	end
end
map("t", "<C-h>", term_move("<C-h>", "move_cursor_left"), { desc = "Move to left split" })
map("t", "<C-j>", term_move("<C-j>", "move_cursor_down"), { desc = "Move to down split" })
map("t", "<C-k>", term_move("<C-k>", "move_cursor_up"), { desc = "Move to up split" })
map("t", "<C-l>", term_move("<C-l>", "move_cursor_right"), { desc = "Move to right split" })
