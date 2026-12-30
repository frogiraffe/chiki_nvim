-- Headless contract checks that run without network or external LSP binaries:
-- The full-config run starts Nvim for real (it moves old undo history, as any start does):
-- to try a copy of the config, point XDG_STATE_HOME and XDG_CACHE_HOME elsewhere too.
-- NVIM_APPNAME=... or XDG_CONFIG_HOME=... nvim --headless -i NONE -n -u NONE '+lua dofile("tests/config-contract.lua")'
-- Or with the full config:
-- nvim --headless -i NONE -n '+lua dofile("tests/config-contract.lua")'

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")

local function read(rel)
	local lines = vim.fn.readfile(root .. "/" .. rel)
	return table.concat(lines, "\n")
end

-- config/options.lua moves undo history from the cache to the state folder; loading it
-- here must not move the real one.
local stdpath = vim.fn.stdpath
local scratch = { state = vim.fn.tempname(), cache = vim.fn.tempname() }
vim.fn.stdpath = function(what) return scratch[what] or stdpath(what) end

-- The files opened below must not be saved over this folder's session on exit, also
-- when an assertion fails halfway: persisted only starts saving while this is nil.
vim.g.persisting = false
pcall(vim.api.nvim_del_augroup_by_name, "Persisted")

-- 1. Noctalia/dotfiles bridge contract: lua/config/lazy.lua must import "plugins"
-- and lazy-lock.json must pin a 40-char lazy.nvim commit.
local lazy_src = read("lua/config/lazy.lua")
assert(
	lazy_src:match("import%s*=%s*['\"]plugins['\"]"),
	"Noctalia contract broken: lua/config/lazy.lua must import 'plugins'"
)
local lock = vim.json.decode(read("lazy-lock.json"))
assert(
	type(lock["lazy.nvim"]) == "table"
		and tostring(lock["lazy.nvim"].commit or ""):match("^[0-9a-f]+$")
		and #lock["lazy.nvim"].commit == 40,
	"Noctalia contract broken: lazy-lock.json missing valid 40-char lazy.nvim commit"
)

-- 2. Every Lua file in the repository parses cleanly with LuaJIT.
for _, rel in ipairs(vim.fn.globpath(root, "**/*.lua", false, true)) do
	local fn, err = loadfile(rel)
	assert(fn, "Lua syntax error in " .. rel .. ": " .. tostring(err))
end

-- 4. Load core config modules directly (no plugin installation required).
package.path = root .. "/lua/?.lua;" .. root .. "/lua/?/init.lua;" .. package.path
dofile(root .. "/lua/config/options.lua")
dofile(root .. "/lua/config/keymaps.lua")
dofile(root .. "/lua/config/autocmds.lua")

-- 5. Native gF must NOT be overridden globally.
assert(vim.fn.maparg("gF", "n") == "", "gF should remain Neovim's built-in mapping")

-- 6. Docker Compose filetype must resolve to yaml.docker-compose.
assert(
	vim.filetype.match({ filename = "docker-compose.yml" }) == "yaml.docker-compose",
	"docker-compose.yml filetype mismatch"
)
assert(vim.filetype.match({ filename = "compose.yaml" }) == "yaml.docker-compose", "compose.yaml filetype mismatch")

-- 7. Static checks on snacks.lua & lsp.lua contracts.
local snacks_src = read("lua/plugins/snacks.lua")
assert(not snacks_src:match('"gr"%s*,.-nowait%s*=%s*true'), "snacks.lua must not bind 'gr' with nowait=true")
assert(snacks_src:match('"grr"'), "snacks.lua should bind 'grr' for LSP references")
assert(snacks_src:match('"<esc><esc>"'), "snacks.lua terminal mode should use <esc><esc>, not single <esc>")
assert(not snacks_src:match('"%s*R%s*"'), "snacks.lua picker.exclude must not globally hide R/")

local lsp_src = read("lua/plugins/lsp.lua")
assert(lsp_src:match("bacon_ls%s*=%s*{%s*settings%s*=%s*{%s*bacon_ls"), "bacon-ls reads settings.bacon_ls only")
for _, key in ipairs(dofile(root .. "/lua/plugins/snacks.lua").keys) do
	local modes = type(key.mode) == "table" and key.mode or { key.mode }
	assert(
		not ((key[1] == "]]" or key[1] == "[[") and vim.tbl_contains(modes, "t")),
		"[[ and ]] must reach the shell of a terminal"
	)
end

-- <Esc> also takes away Neovim's extra cursors, and typing over a snippet placeholder
-- must not run a leader mapping.
vim.cmd("enew!")
local cursors = vim.api.nvim_create_namespace("nvim.multicursor")
vim.api.nvim_buf_set_extmark(0, cursors, 0, 0, {})
vim.fn.maparg("<Esc>", "n", false, true).callback()
assert(#vim.api.nvim_buf_get_extmarks(0, cursors, 0, -1, {}) == 0, "<Esc> must clear the extra cursors")
for _, key in ipairs({ "<leader>w", "<leader>y" }) do
	assert(vim.fn.maparg(key, "s") == "" and vim.fn.maparg(key, "x") ~= "", key .. " is active in Select mode")
end

-- lazy.nvim cannot read every pkg.json and then skips all build steps in silence.
assert(lazy_src:match('sources = { "lazy", "rockspec" }'), "lazy.nvim must not read packspec files")

-- rust-analyzer's own diagnostics: dropped in a Cargo project (bacon-ls), kept for a single file.
dofile(root .. "/lua/plugins/rustacean.lua")[1].init()
local crate, handlers = vim.fn.tempname(), vim.g.rustaceanvim.server.handlers
vim.fn.mkdir(crate, "p")
local uri = vim.uri.from_fname(crate .. "/main.rs")
local function rust_diagnostics()
	local got = {}
	for method, result in pairs({
		["textDocument/publishDiagnostics"] = { uri = uri, diagnostics = { "error" } },
		["textDocument/diagnostic"] = { kind = "full", items = { "error" } },
	}) do
		local theirs = vim.lsp.handlers[method]
		vim.lsp.handlers[method] = function(_, passed) got[#got + 1] = #(passed.diagnostics or passed.items) end
		handlers[method](nil, result, { method = method, params = { textDocument = { uri = uri } } })
		vim.lsp.handlers[method] = theirs
	end
	return got
end
assert(vim.deep_equal(rust_diagnostics(), { 1, 1 }), "a single Rust file lost its diagnostics")
vim.fn.writefile({}, crate .. "/Cargo.toml")
assert(vim.deep_equal(rust_diagnostics(), { 0, 0 }), "Cargo errors are shown twice")
vim.fn.delete(crate, "rf")

-- bacon-ls has to start at the workspace, not in the member's folder.
if vim.fn.executable("cargo") == 1 then
	local config
	local real_config, real_enable = vim.lsp.config, vim.lsp.enable
	vim.lsp.config = function(name, given) config = name == "bacon_ls" and given or config end
	vim.lsp.enable = function() end
	for _, spec in ipairs(dofile(root .. "/lua/plugins/lsp.lua")) do
		if spec[1] == "neovim/nvim-lspconfig" then
			spec.config(nil, spec.opts)
		end
	end
	vim.wait(20, function() return false end) -- the scheduled enable
	vim.lsp.config, vim.lsp.enable = real_config, real_enable
	local workspace = vim.fn.tempname()
	vim.fn.mkdir(workspace .. "/member/src", "p")
	workspace = vim.uv.fs_realpath(workspace)
	vim.fn.writefile({ "[workspace]", 'members = ["member"]', 'resolver = "2"' }, workspace .. "/Cargo.toml")
	vim.fn.writefile({ "[package]", 'name = "member"', 'version = "0.1.0"' }, workspace .. "/member/Cargo.toml")
	vim.fn.writefile({ "fn main() {}" }, workspace .. "/member/src/main.rs")
	local found
	local buf = vim.fn.bufadd(workspace .. "/member/src/main.rs")
	config.root_dir(buf, function(dir) found = dir end)
	assert(vim.wait(10000, function() return found ~= nil end), "bacon-ls found no root")
	assert(found == workspace, "bacon-ls starts in " .. found)
	vim.api.nvim_buf_delete(buf, { force = true })
	vim.fn.delete(workspace, "rf")
else
	print("SKIP: cargo is not installed, the root of bacon-ls not checked")
end

assert(
	lsp_src:match('clangd = { capabilities = { offsetEncoding = { "utf%-16" } } }'),
	"clangd needs its own encoding key"
)

-- SQLFluff has to know the file: it looks for the project's settings from there.
package.loaded.lint = { linters = { sqlfluff = {} }, _resolve_linter_by_ft = function() return { "sqlfluff" } end }
local linted
package.loaded.lint.try_lint = function() linted = package.loaded.lint.linters.sqlfluff.args end
local is_executable = vim.fn.executable
vim.fn.executable = function(name) return name == "sqlfluff" and 1 or is_executable(name) end
vim.api.nvim_buf_set_name(0, vim.fn.fnamemodify(root, ":p") .. "query.sql")
vim.bo.filetype = "sql"
dofile(root .. "/lua/plugins/lint.lua")[1].config()
assert(vim.wait(1000, function() return linted ~= nil end), "SQLFluff did not run")
assert(
	table.concat(linted, " "):find("--stdin-filename " .. vim.api.nvim_buf_get_name(0) .. " -", 1, true),
	vim.inspect(linted)
)
-- ... except in a folder that does not exist yet, where it would fail.
linted = nil
vim.api.nvim_buf_set_name(0, vim.fn.tempname() .. "/new/query.sql")
vim.api.nvim_exec_autocmds("InsertLeave", { group = "chiki_lint", buf = 0 })
assert(vim.wait(1000, function() return linted ~= nil end), "SQLFluff did not run for a new folder")
assert(not vim.tbl_contains(linted, "--stdin-filename"), "SQLFluff was sent to a folder that is not there")
vim.fn.executable = is_executable
vim.api.nvim_del_augroup_by_name("chiki_lint")
package.loaded.lint = nil
vim.cmd("bwipeout!")

-- 8. Theme contract: whatever palette the wallpaper gives, every syntax role is
-- readable (4.5:1, comments 3:1) on the background and on raised surfaces, the
-- roles keep distinct colors, and it repaints on SIGUSR1 and ColorScheme.
local theme = require("config.theme")
local roles = { "keyword", "func", "type", "string", "constant", "parameter", "special" }
for _, anchors in ipairs({
	{ "#121414", "#e3e2e3", "#aaccd7" },
	{ "#1a1110", "#f1dfdc", "#ffb4a8" },
	{ "#10140f", "#e0e4da", "#a1d494" },
	{ "#faf9fd", "#1a1c1e", "#2b638b" },
	{ "#fff8f6", "#231917", "#8f4c38" },
	{ "#000000", "#ffffff", "#ff0000" },
	{ "#ffffff", "#000000", "#ffee00" },
}) do
	local bg = anchors[1]
	local c = theme.palette(unpack(anchors))
	local seen = {}
	for _, role in ipairs(vim.list_extend({ "fg", "property", "muted", "accent" }, roles)) do
		for _, under in ipairs({ bg, c.surface }) do
			assert(theme.contrast(c[role], under) >= 4.5, ("%s unreadable on %s: %s"):format(role, under, c[role]))
		end
	end
	assert(theme.contrast(c.faint, bg) >= 3, "comment color unreadable on " .. bg)
	for _, role in ipairs(roles) do
		assert(not seen[c[role]] and c[role] ~= c.fg, ("%s repeats a color on %s"):format(role, bg))
		seen[c[role]] = true
	end
end
local theme_src = read("lua/config/theme.lua")
assert(theme_src:match('"ColorScheme"'), "theme.lua must repaint on ColorScheme")
assert(theme_src:match('pattern = "SIGUSR1"'), "theme.lua must repaint on SIGUSR1")
assert(read("init.lua"):match('require%("config%.theme"%)%.setup%(%)'), "init.lua must set the theme up")

-- 9. Clipboard routing contract: inside TMUX -> "tmux" + unnamedplus; bare SSH -> "osc52" + "".
local function test_clipboard(env_tmux, env_ssh)
	local orig_tmux, orig_ssh, orig_tty = vim.env.TMUX, vim.env.SSH_CONNECTION, vim.env.SSH_TTY
	vim.env.TMUX = env_tmux
	vim.env.SSH_CONNECTION = env_ssh
	vim.env.SSH_TTY = nil
	vim.g.clipboard = nil
	vim.o.clipboard = ""
	dofile(root .. "/lua/config/options.lua")
	vim.wait(50, function() return false end)
	local clip_provider, clip_opt = vim.g.clipboard, vim.o.clipboard
	vim.env.TMUX, vim.env.SSH_CONNECTION, vim.env.SSH_TTY = orig_tmux, orig_ssh, orig_tty
	return clip_provider, clip_opt
end

local p1, o1 = test_clipboard("/tmp/tmux-1000/default,1,0", "1.2.3.4 1 2.3.4.5 22")
assert(
	p1 == "tmux" and o1 == "unnamedplus",
	("expected tmux+unnamedplus, got %s + %s"):format(tostring(p1), tostring(o1))
)

local p2, o2 = test_clipboard(nil, "1.2.3.4 1 2.3.4.5 22")
assert(p2 == "osc52" and o2 == "", ("expected osc52+'', got %s + %s"):format(tostring(p2), tostring(o2)))

-- 10. Saving must not let a language server reformat a file of these types; an
-- explicit project formatter still runs, and <leader>cf still asks the server.
local conform_spec = dofile(root .. "/lua/plugins/conform.lua")[1]
local function on_save(ft)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].filetype = ft
	local got = conform_spec.opts.format_on_save(buf)
	vim.api.nvim_buf_delete(buf, { force = true })
	return got
end
for _, ft in ipairs({
	"javascript",
	"javascriptreact",
	"typescript",
	"typescriptreact",
	"json",
	"jsonc",
	"css",
	"scss",
	"less",
	"html",
	"htmlangular",
	"vue",
	"svelte",
	"astro",
	"yaml",
	"yaml.docker-compose",
	"toml",
}) do
	assert(on_save(ft).lsp_format == "never", ft .. " must not be formatted by a language server on save")
end
for _, ft in ipairs({ "lua", "python", "rust", "sql", "go" }) do
	assert(on_save(ft).lsp_format == "fallback", ft .. " lost its format on save")
end
assert(read("lua/plugins/conform.lua"):match('async = true, lsp_format = "fallback"'), "<leader>cf must keep the LSP")

-- 11. Turkish layout: the keys on the US punctuation positions act as commands,
-- also from a macro, while typed text and f/r arguments stay Turkish.
local function turkish(keys, line)
	vim.cmd("enew!")
	vim.api.nvim_buf_set_lines(0, 0, -1, false, { line or "alpha beta" })
	vim.fn.setreg("q", vim.keycode(keys))
	vim.api.nvim_feedkeys("@q", "xt", false)
	return vim.api.nvim_get_current_line(), vim.api.nvim_win_get_cursor(0)
end
assert(turkish("ışeker <Esc>") == "şeker alpha beta", "ı must insert, and insert mode must type ş")
assert(turkish("cwışık<Esc>") == "ışık beta", "typed Turkish text must stay as it is")
assert(turkish("rü") == "ülpha beta", "r must take the Turkish letter itself")
assert(select(2, turkish("fş", "ab şu"))[2] == 3, "f must search for the Turkish letter itself")
local jumped = false
vim.keymap.set("n", "]d", function() jumped = true end, { buf = 0 })
vim.api.nvim_feedkeys("üd", "xt", false)
assert(jumped, "ü d must reach the ]d mapping")
vim.cmd("enew!")

-- Plugins that read their own keys need the same letters declared to them.
local flash_actions = dofile(root .. "/lua/plugins/flash.lua")[1].opts.modes.char.char_actions("f")
assert(flash_actions["ş"] == "next" and flash_actions["ö"] == "prev", "flash must repeat f/t on ş and ö")
assert(flash_actions.f == "next" and flash_actions.F == "prev", "flash's own f/F repeat must stay")
local surround = dofile(root .. "/lua/plugins/nvim-surround.lua")[1].opts.aliases
for tr, us in vim.o.langmap:gsub("\\", ""):gmatch("([\194-\244][\128-\191]+)([%[%]{};:,.])") do
	assert(surround[tr] == us, "nvim-surround alias missing for " .. tr)
	assert(read("lua/plugins/mini.lua"):find('["' .. tr .. '"] = ', 1, true), "mini.ai textobject missing for " .. tr)
end

-- 12. Terminal Ctrl keys move between splits only; a floating terminal keeps them.
local moved = {}
package.loaded["smart-splits"] = setmetatable({}, {
	__index = function(_, name)
		return function() moved[#moved + 1] = name end
	end,
})
local ctrl_j = vim.fn.maparg("<C-j>", "t", false, true).callback
vim.cmd("enew!")
ctrl_j()
assert(moved[1] == "move_cursor_down", "Ctrl+j in a split terminal must move")
local float = vim.api.nvim_open_win(0, true, { relative = "editor", row = 1, col = 1, width = 20, height = 5 })
ctrl_j()
assert(#moved == 1, "Ctrl+j in a floating terminal belongs to the program")
vim.api.nvim_win_close(float, true)
package.loaded["smart-splits"] = nil

-- 13. ]c is Vim's next change in a diff window and mini.bracketed's comment elsewhere.
local bracketed
for _, spec in ipairs(dofile(root .. "/lua/plugins/mini.lua")) do
	bracketed = spec[1] == "nvim-mini/mini.bracketed" and spec or bracketed
end
package.loaded["mini.bracketed"] = { setup = function() end }
bracketed.config()
package.loaded["mini.bracketed"] = nil
local next_change = vim.fn.maparg("]c", "n", false, true).callback
assert(next_change():match("comment%('forward'%)"), "]c must jump to a comment outside a diff")
vim.wo.diff = true
assert(next_change() == "]c", "]c must stay Vim's own in a diff window")
vim.wo.diff = false

-- 14. <leader>gO puts the file as on disk beside the buffer and takes it away again.
local file = vim.fn.tempname()
local disk = {}
for i = 1, 200 do
	disk[i] = "line " .. i
end
vim.fn.writefile(disk, file)
vim.cmd.edit(file)
vim.api.nvim_buf_set_lines(0, 99, 100, false, { "in the buffer" })
local compare = vim.fn.maparg("<leader>gO", "n", false, true).callback
compare()
local copy = vim.fn.win_findbuf(vim.b.disk_copy)[1]
assert(copy and vim.wo.diff and vim.wo[copy].diff, "the two windows must be in diff mode")
assert(vim.api.nvim_buf_get_lines(vim.b.disk_copy, 99, 100, false)[1] == "line 100", "the copy must hold the disk text")
-- A session written meanwhile must leave the open comparison as it is, and must not keep
-- the diff: the copy is not restored with it.
dofile(root .. "/lua/plugins/persisted.lua")[1].init()
local session = vim.fn.tempname()
local function look()
	return {
		level = vim.wo.foldlevel,
		closed = vim.fn.foldclosed(20),
		view = vim.fn.winsaveview(),
		highlight = vim.wo.winhighlight,
	}
end
vim.cmd("normal! 20Gzo")
assert(vim.wo.foldlevel == 0 and vim.fn.foldclosed(20) == -1, "one fold must be open for this check")
local before = look()
vim.api.nvim_exec_autocmds("User", { pattern = "PersistedSavePre" })
vim.cmd("mksession! " .. vim.fn.fnameescape(session))
vim.api.nvim_exec_autocmds("User", { pattern = "PersistedSavePost" })
assert(vim.deep_equal(look(), before), "the save moved the comparison: " .. vim.inspect(look()))
for _, line in ipairs(vim.fn.readfile(session)) do
	assert(
		not line:find("ChikiCompared")
			and not line:find("^setlocal diff$")
			and not line:find("^setlocal scrollbind")
			and not line:find("^setlocal cursorbind")
			and not line:find("fdm=diff")
			and not line:find("foldmethod=diff"),
		"saved: " .. line
	)
end
vim.fn.delete(session)
assert(vim.wo.diff and vim.wo[copy].diff, "the comparison must survive the save")
compare()
vim.wait(100, function() return false end)
assert(#vim.api.nvim_list_wins() == 1 and not vim.wo.diff and not vim.b.disk_copy, "the comparison must close cleanly")
-- Gone from the list first: Neovim watches open files and would report the removal.
vim.cmd("bwipeout!")
vim.fn.delete(file)

local keys = {}
for _, key in ipairs(dofile(root .. "/lua/plugins/persisted.lua")[1].keys) do
	keys[key[1]] = true
end
assert(keys["<leader>qs"] and keys["<leader>qS"], "session keys missing")

-- 15. The static LSP capabilities are exactly blink.cmp's, and opening a file must not
-- pull blink or lazydev in again.
local lsp_spec, blink_spec = nil, dofile(root .. "/lua/plugins/blink.lua")[1]
for _, spec in ipairs(dofile(root .. "/lua/plugins/lsp.lua")) do
	lsp_spec = spec[1] == "neovim/nvim-lspconfig" and spec or lsp_spec
end
assert(not vim.inspect(lsp_spec.dependencies):find("blink"), "lspconfig must not depend on blink.cmp")
assert(not vim.inspect(blink_spec.dependencies):find("lazydev"), "blink.cmp must not depend on lazydev")
local blink_dir = vim.fn.stdpath("data") .. "/lazy/blink.cmp/lua/"
if vim.fn.isdirectory(blink_dir) == 1 then
	package.path = blink_dir .. "?.lua;" .. blink_dir .. "?/init.lua;" .. package.path
	local theirs = require("blink.cmp.sources.lib").get_lsp_capabilities()
	assert(
		vim.deep_equal(lsp_spec.opts.capabilities, theirs),
		"lsp.lua's capabilities differ from blink.cmp's; update them to:\n" .. vim.inspect(theirs)
	)
else
	print("SKIP: blink.cmp is not installed, capabilities not compared")
end

-- 16. <leader>a: each agent's way of naming lines, and nothing that could press a key or
-- answer a permission prompt.
local send = require("config.agent-send")
assert(send.reference("claude", "a.lua", 10, 24) == "@a.lua#L10-24 ", "claude reference")
assert(send.reference("claude", "a.lua", 7, 7) == "@a.lua#L7 ", "claude single line")
assert(send.reference("codex", "a.lua", 10, 24) == "a.lua:10-24 ", "codex reference")
assert(send.reference("agy", "a.lua", 7, 7) == "a.lua:7 ", "agy single line")
assert(send.reference("claude", "my dir/a.lua", 1, 2) == '@"my dir/a.lua#L1-2" ', "claude path with spaces")
assert(send.reference("codex", "my dir/a.lua", 1, 2) == '"my dir/a.lua:1-2" ', "codex path with spaces")
-- Run it against a pretend tmux to see when it pastes.
local function sent(pane, before_paste, files)
	local calls = {}
	local system, tmux_env, pane_env = vim.system, vim.env.TMUX, vim.env.TMUX_PANE
	vim.env.TMUX, vim.env.TMUX_PANE = "socket,1,0", "%0"
	vim.system = function(cmd)
		calls[#calls + 1] = cmd[3]
		if cmd[3] == "list-panes" and before_paste then
			before_paste()
		end
		if cmd[3] == "set-buffer" then
			pane.text = cmd[#cmd]
		end
		if cmd[3] == "paste-buffer" then
			assert(vim.tbl_contains(cmd, "-p"), "the paste must be bracketed")
			assert(cmd[#cmd - 1] == "-t" and cmd[#cmd] == "%1", "the paste must go to the agent's pane")
		end
		local out = ({
			["list-panes"] = pane.list or "%1|1|agy|0|/",
			display = table.concat({ pane.agent or "agy", pane.bracketed or "1", pane.kind or "", pane.by or "", "/" }, "|"),
			["capture-pane"] = pane.screen or "> ",
		})[cmd[3]] or ""
		return { wait = function() return { code = 0, stdout = out } end }
	end
	if files then
		send.files(files)
	else
		send.send()
	end
	vim.system, vim.env.TMUX, vim.env.TMUX_PANE = system, tmux_env, pane_env
	assert(not vim.tbl_contains(calls, "send-keys"), "agent-send must paste, never send keys")
	return vim.tbl_contains(calls, "paste-buffer")
end
local sent_file = vim.fn.tempname()
vim.fn.writefile({ "x" }, sent_file)
vim.cmd.edit(sent_file)
assert(sent({}), "an idle agent must get the reference")
assert(sent({ by = "Agy" }), "a finished turn is not a question")
for why, pane in pairs({
	["an ask mark"] = { kind = "ask 1" },
	["a bell mark"] = { by = "bell" },
	["a confirm footer"] = { screen = "Run this?\n  enter confirm  esc dismiss" },
	["a pointed menu"] = { screen = "❯ 1. Yes\n  2. No" },
	["a menu pointed at its last answer"] = { screen = "  1. Yes\n❯ 2. No" },
	["a menu under the agent's own text"] = { screen = "● I can do either.\n❯ 1. Yes\n  2. No" },
	["a menu with a wrapped answer"] = { screen = "❯ 1. Yes, and do not\n     ask again\n  2. No" },
	["no bracketed paste"] = { bracketed = "0" },
}) do
	assert(not sent(pane), "agent-send must refuse on " .. why)
end
-- Whole files, from Yazi: the agent used last gets them, by the same rules.
local spaced = vim.fn.tempname() .. " x"
vim.fn.writefile({}, spaced)
local two = { agent = "claude", list = "%0|0|codex|0|/\n%1|1|claude|1|/\n%2|2|agy|0|/" }
assert(sent(two, nil, { sent_file, spaced }), "files must reach the agent used last")
assert(two.text == ("@%s @\"%s\" "):format(sent_file:sub(2), spaced:sub(2)), "files are named as claude reads them: " .. two.text)
assert(not sent({ kind = "ask 1" }, nil, { sent_file }), "no files while it asks")
local unclear = { list = "%1|1|agy|0|/\n%2|2|claude|0|/" }
assert(not sent(unclear, nil, { sent_file }), "two agents, neither used last: no guess")
assert(not sent({}, nil, { sent_file, "/gone" }), "a file that is gone stops it")
assert(not sent({ list = "%3|0|fish|0|/" }, nil, { sent_file }), "no agent, no paste")
vim.fn.delete(spaced)
-- A numbered message of yours is no menu once the agent has written below it.
for _, below in ipairs({
	"● Done, both.",
	"⏺ Done",
	"• Ran tests",
	"✻ Working…",
	"  Thinking (esc to interrupt)",
}) do
	assert(sent({ screen = "❯ 1. fix x\n  2. run tests\n" .. below .. "\n❯ " }), "no question above " .. below)
end
-- Another program rewrites the file under an unmodified buffer: the selected numbers no
-- longer name those lines, both when asked and after a slow choice of pane.
local function rewrite(lines)
	vim.fn.writefile(lines, sent_file)
	-- A time of its own, whatever the file system's clock resolution.
	vim.uv.fs_utime(sent_file, os.time() + #lines * 10, os.time() + #lines * 10)
end
rewrite({ "new", "x" })
assert(not sent({}), "a stale buffer must not be sent")
assert(vim.api.nvim_buf_get_lines(0, 0, -1, false)[1] == "new", "the stale buffer must be reloaded")
assert(sent({}), "the reloaded buffer must be sent")
assert(not sent({}, function() rewrite({ "newer", "new", "x" }) end), "a change before the paste must stop it")
vim.uv.fs_utime(sent_file, 1000, 1000)
assert(sent({}), "a touched file has the same lines")
vim.cmd("bwipeout!")
vim.fn.delete(sent_file)
assert(vim.fn.maparg("<leader>a", "n") ~= "" and vim.fn.maparg("<leader>a", "x") ~= "", "<leader>a missing")

-- 17. Undo history lives under state; what the old cache folder holds moves there once,
-- newer copies winning, except env files.
local dirs = { state = vim.fn.tempname(), cache = vim.fn.tempname() }
local old_dir, new_dir = dirs.cache .. "/undo/", dirs.state .. "/undo/"
vim.fn.mkdir(old_dir, "p")
vim.fn.mkdir(new_dir, "p")
for _, name in ipairs({ "%p%a.lua", "%p%b.lua", "%p%.env", "%p%.env.local", "%p%prod.env" }) do
	vim.fn.writefile({ "old" }, old_dir .. name)
end
vim.fn.writefile({ "stale" }, new_dir .. "%p%b.lua")
vim.uv.fs_utime(new_dir .. "%p%b.lua", 1000, 1000)
local scratch_stdpath = vim.fn.stdpath
vim.fn.stdpath = function(what) return dirs[what] or stdpath(what) end
dofile(root .. "/lua/config/options.lua")
dofile(root .. "/lua/config/options.lua")
assert(vim.o.undodir == new_dir, "undo history must live under stdpath('state')")
vim.fn.stdpath = scratch_stdpath
for _, name in ipairs({ "%p%a.lua", "%p%b.lua" }) do
	assert(vim.fn.readfile(new_dir .. name)[1] == "old", name .. " history was not moved")
	assert(not vim.uv.fs_stat(old_dir .. name), name .. " is still under the cache")
end
for _, name in ipairs({ "%p%.env", "%p%.env.local", "%p%prod.env" }) do
	assert(not vim.uv.fs_stat(new_dir .. name), name .. " must not be carried over")
end
vim.fn.delete(dirs.state, "rf")
vim.fn.delete(dirs.cache, "rf")

-- 18. Templates get the syntax of what they produce and keep their filetype.
vim.cmd("filetype on")
for name, syntax in pairs({
	["x.kdl.tmpl"] = "kdl",
	["x.sh.tmpl"] = "sh",
	["y.toml.tmpl"] = "toml",
	[".profile.tmpl"] = "sh",
}) do
	local dir = vim.fn.tempname()
	vim.fn.mkdir(dir, "p")
	vim.cmd.edit(dir .. "/" .. name)
	assert(vim.wait(500, function() return vim.bo.syntax == syntax end), name .. " syntax: " .. vim.bo.syntax)
	assert(vim.bo.filetype == "template", name .. " filetype: " .. vim.bo.filetype)
end
-- A template over Snacks' limits is a big file like any other.
local snacks_dir = vim.fn.stdpath("data") .. "/lazy/snacks.nvim"
if vim.fn.isdirectory(snacks_dir) == 1 then
	vim.opt.runtimepath:append(snacks_dir)
	require("snacks")
	require("snacks.bigfile").setup()
	for name, lines in pairs({
		["big.sh.tmpl"] = vim.split(("echo some words here\n"):rep(100000), "\n", { trimempty = true }),
		["min.json.tmpl"] = { "[" .. ("1,"):rep(20000) .. "1]" },
	}) do
		local dir = vim.fn.tempname()
		vim.fn.mkdir(dir, "p")
		vim.fn.writefile(lines, dir .. "/" .. name)
		vim.cmd.edit(dir .. "/" .. name)
		assert(vim.bo.filetype == "bigfile", name .. " filetype: " .. vim.bo.filetype)
		vim.wait(100, function() return false end)
		local syntax = vim.bo.syntax
		assert(syntax ~= "sh" and syntax ~= "json", name .. " got the colours of " .. syntax)
		vim.cmd("bwipeout!")
		vim.fn.delete(dir, "rf")
	end
else
	print("SKIP: snacks.nvim is not installed, big templates not checked")
end
local treesitter_src = read("lua/plugins/treesitter.lua")
for _, parser in ipairs({ "fish", "kdl", "luau", "scss" }) do
	assert(treesitter_src:match('"' .. parser .. '",'), parser .. " parser missing")
end

print("PASS: all chiki_nvim config contracts verified")
vim.cmd("qa!")
