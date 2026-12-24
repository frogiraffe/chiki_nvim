local opt = vim.opt
local o = vim.o

-- This config is Lua-native and none of the installed plugins use Neovim's
-- legacy Node/Perl/Python/Ruby remote-plugin hosts. Keep those providers off to
-- avoid unnecessary discovery work and misleading :checkhealth warnings.
vim.g.loaded_node_provider = 0
vim.g.loaded_perl_provider = 0
vim.g.loaded_python3_provider = 0
vim.g.loaded_ruby_provider = 0

-- Persistent undo, under state: a cache clean-up must not take the history with it.
local undo_dir = vim.fn.stdpath("state") .. "/undo/"
vim.fn.mkdir(undo_dir, "p")
-- It used to live under the cache. Move file by file, as the new folder may already
-- exist; the newer history of a file wins. Env files' old history is not carried over.
local old_undo_dir = vim.fn.stdpath("cache") .. "/undo/"
for name, kind in vim.fs.dir(old_undo_dir) do
	local file = name:match("[^%%]*$") -- the name is the full path with % for /
	local env = file:match("%.env$") or file == ".env" or file:match("^%.env%.")
	local from, to = old_undo_dir .. name, undo_dir .. name
	local old, new = vim.uv.fs_stat(from), vim.uv.fs_stat(to)
	local newer = old
		and (
			not new
			or old.mtime.sec > new.mtime.sec
			or (old.mtime.sec == new.mtime.sec and old.mtime.nsec > new.mtime.nsec)
		)
	-- Undo files are named after a full path, so they start with %.
	if kind == "file" and vim.startswith(name, "%") and not env and newer then
		-- rename cannot cross file systems
		if not vim.uv.fs_rename(from, to) and vim.uv.fs_copyfile(from, to) then
			vim.uv.fs_unlink(from)
		end
	end
end
opt.undodir = undo_dir
opt.undofile = true
opt.undolevels = 10000

-- Editing
opt.expandtab = true
opt.tabstop = 4
opt.shiftwidth = 4
opt.softtabstop = 4
opt.shiftround = true
opt.smartindent = true
opt.smarttab = true
opt.completeopt = "menu,menuone,noselect"
opt.virtualedit = "block"
opt.whichwrap = "<,>,[,]"
opt.swapfile = false
opt.confirm = true

-- With the Turkish layout on, the keys that type ı ş Ş ğ ü Ğ Ü ö ç act as their US
-- neighbours i ; : [ ] { } , . outside insert mode. Typed text is left alone, as are
-- the arguments of f/t/r.
o.langmap = [[ıi,ş\;,Ş:,ğ[,ü],Ğ{,Ü},ö\,,ç.]]
-- Without this a macro replays the Turkish keys untranslated.
o.langremap = true

-- Search and command-line behaviour
opt.hlsearch = true
opt.incsearch = true
opt.ignorecase = true
opt.smartcase = true
opt.inccommand = "split"
opt.wildmode = "longest:full,full"
opt.jumpoptions = "view"

-- UI
opt.number = true
opt.relativenumber = true
opt.numberwidth = 2
opt.signcolumn = "yes"
opt.cursorline = true
opt.termguicolors = true
opt.background = "dark"
opt.laststatus = 3
opt.showmode = false
opt.ruler = false
opt.pumheight = 10
opt.pumblend = 10
opt.winborder = "rounded"
opt.conceallevel = 2
opt.list = true
opt.listchars = {
	tab = "   ",
	multispace = " ",
	trail = "",
	extends = "⟩",
	precedes = "⟨",
	nbsp = "␣",
}
opt.fillchars = {
	foldopen = "",
	foldclose = "",
	fold = " ",
	foldsep = " ",
	diff = "╱",
	eob = " ",
}

-- Windows and scrolling
opt.splitright = true
opt.splitbelow = true
opt.splitkeep = "screen"
opt.scrolloff = 10
opt.sidescrolloff = 8
opt.smoothscroll = true
opt.scrollback = 5000
opt.winminwidth = 5
opt.wrap = false
opt.linebreak = true

-- Folding. Treesitter switches foldmethod/foldexpr for supported buffers.
opt.foldenable = true
opt.foldlevel = 99
opt.foldlevelstart = 99

-- Input / responsiveness
opt.mouse = "a"
o.updatetime = 200
o.timeoutlen = 300
opt.guicursor =
	"n-v-c:block,i-ci-ve:ver25,r-cr:hor20,o:hor50,a:blinkwait700-blinkoff400-blinkon250-Cursor/lCursor,sm:block-blinkwait175-blinkoff150-blinkon175"

-- Sessions: avoid restoring runtime paths and stale terminal processes while
-- preserving project buffers, tabs, folds and local window state.
opt.sessionoptions = {
	"buffers",
	"curdir",
	"tabpages",
	"winsize",
	"winpos",
	"help",
	"globals",
	"skiprtp",
	"folds",
	"localoptions",
}

-- Neovim GUI
-- First installed family wins; JetBrains Mono stays as fallback and icon source.
opt.guifont = "Monaspace Neon Var,JetBrainsMono Nerd Font Mono:h12"

-- Clipboard routing:
--   1) Inside tmux, force Neovim's built-in "tmux" provider (`tmux load-buffer -w -`)
--      so OSC52 flows to whichever client is attached (local Ghostty or macOS over SSH)
--      instead of letting a stale $WAYLAND_DISPLAY hijack yanks via wl-copy.
--   2) Over bare SSH (no tmux), use native OSC52 on explicit "+y / <leader>y.
--   3) Locally outside tmux, use the native OS clipboard with unnamedplus.
vim.schedule(function()
	if vim.env.TMUX then
		vim.g.clipboard = "tmux"
		o.clipboard = "unnamedplus"
	elseif vim.env.SSH_CONNECTION or vim.env.SSH_TTY then
		vim.g.clipboard = "osc52"
		o.clipboard = ""
	else
		o.clipboard = "unnamedplus"
	end
end)

-- Neovim does not auto-detect yaml.docker-compose, which docker_compose_language_service requires.
vim.filetype.add({
	filename = {
		["docker-compose.yml"] = "yaml.docker-compose",
		["docker-compose.yaml"] = "yaml.docker-compose",
		["compose.yml"] = "yaml.docker-compose",
		["compose.yaml"] = "yaml.docker-compose",
	},
})

-- GUI launchers may not inherit ~/.cargo/bin. Prepend it once so
-- rust-analyzer/cargo resolve consistently without growing PATH every reload.
local cargo_bin = vim.fn.expand("~/.cargo/bin")
local path = vim.env.PATH or ""
local path_entries = vim.split(path, ":", { plain = true, trimempty = true })
if not vim.tbl_contains(path_entries, cargo_bin) then
	vim.env.PATH = cargo_bin .. (path == "" and "" or ":" .. path)
end

vim.g.vimsyn_embed = "alpPrj"

if vim.g.neovide then
	vim.g.neovide_scale_factor = 1.0
	vim.g.neovide_cursor_vfx_mode = "sonicboom"
	vim.g.neovide_cursor_vfx_opacity = 200.0
	vim.g.neovide_cursor_vfx_particle_lifetime = 1.2
	vim.g.neovide_remember_window_size = true
	vim.g.neovide_window_blurred = true
	-- vim.g.neovide_transparency = 0.8

	-- Neovide has no keys of its own for these.
	vim.keymap.set(
		{ "n", "x", "i", "c", "t" },
		"<C-S-v>",
		function() vim.api.nvim_paste(vim.fn.getreg("+"), true, -1) end,
		{ desc = "Paste" }
	)
	for key, step in pairs({ ["<C-=>"] = 1.1, ["<C-->"] = 1 / 1.1 }) do
		vim.keymap.set(
			{ "n", "i", "t" },
			key,
			function() vim.g.neovide_scale_factor = vim.g.neovide_scale_factor * step end,
			{ desc = "Zoom" }
		)
	end
	vim.keymap.set("n", "<C-0>", function() vim.g.neovide_scale_factor = 1.0 end, { desc = "Reset Zoom" })
end
